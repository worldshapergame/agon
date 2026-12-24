// native/mod/shaders.cpp (WS2): the shader hooks of mods, for `agonc shader`. docs/MODDING.md §6, §23.
// The engine's shaders lie inside agonc as text. A shader that has a hook includes the file mod/<hook>.glsl, which is empty in the engine.
// Here the functions of the mods take its place, and the shader is compiled again with glslang, the front end that glslc uses for the
// engine itself. Shaders that change the world go through the exact pass afterwards (docs/ARCHITECTURE.md §11).
#include <algorithm>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <vector>
#include <glslang/Public/ResourceLimits.h>
#include <glslang/Public/ShaderLang.h>
#include <SPIRV/GlslangToSpv.h>
#include "../abi.h"
extern "C" {
#include "../exact/exact.h"
#include "../vk/spirv.h"
}
#include "inside.h"
#include "engine_shaders.inc"                                      // ENGINE_SHADERS: {name, text}, written by build.py

using namespace std;

namespace {
    struct Hook { const char *name, *head, *call; };               // the head is what the engine calls; mod_ stands there for hook_ in a mod
    const Hook HOOKS[] = {
        { "matter", "void hook_matter(inout Cell c, const Place p)", "hook_matter(c, p)" },
        { "surface", "void hook_surface(inout Surface s, const Place p)", "hook_surface(s, p)" },
        { "volume", "void hook_volume(inout Volume v, const Place p)", "hook_volume(v, p)" },
        { "sky", "void hook_sky(inout Bands b, vec3 dir)", "hook_sky(b, dir)" },
        { "finish", "vec3 hook_finish(vec3 color, vec2 uv)", "color = hook_finish(color, uv)" },
        { "ui", "vec4 hook_ui(vec4 color, vec2 uv)", "color = hook_ui(color, uv)" },
    };
    const char *ROUNDS = "1000";                                   // most rounds of all loops of one mod in one call: a graphics chip that does not answer ends the game
    const set<string> DIRECTIVES = { "define", "undef", "if", "ifdef", "ifndef", "else", "elif", "endif" };
    const set<string> REFUSED = { "layout", "buffer", "uniform", "shared", "main", "barrier", "groupMemoryBarrier", "imageStore", "discard" };
    constexpr int DEEPEST = 200;                                   // brackets in brackets

    struct Mod { string id; bool bad = false; };
    struct Source { int mod = 0; const Hook *hook = nullptr; string name, text, ready; int line = 1; };       // ready: as it goes into a shader; line: where its hook function stands
    struct Job {
        vector<Mod> mods;
        vector<Source> sources;
        map<string, string> engine;                                // name -> text
        string numbers, said;
        bool every = false;                                        // for tests: all shaders of the engine, also those without a hook
    };
    struct Token { enum Kind { Word, Number, Mark } kind; size_t at, end; int line; bool directive; };

    string swap_all(string s, const char *from, const string &to) {    // every `from` becomes `to`
        for (size_t at = 0; (at = s.find(from, at)) != string::npos; at += to.size()) s.replace(at, strlen(from), to);
        return s;
    }

    bool starts(const string &s, const char *with) { return s.rfind(with, 0) == 0; }

    void tell(Job &j, const char *kind, int mod, const string &file, int line, string sentence) {
        for (auto &c : sentence) if (c == '\n' || c == '\t') c = ' ';
        if (mod >= 0 && !strcmp(kind, "error")) j.mods[mod].bad = true;
        auto whole = string(kind) + "\t" + to_string(mod) + "\t" + file + "\t" + to_string(line) + "\t" + sentence + "\n";
        if (j.said.find(whole) == string::npos) j.said += whole;
    }

    // ── one file of a mod ───────────────────────────────────────────────────────────────

    bool letter(char c) { return isalpha((unsigned char)c) || c == '_'; }
    bool digit(char c) { return isdigit((unsigned char)c); }

    // The words, numbers and marks of a GLSL text without its comments. 0, or the line of a comment that never ends.
    int read(const string &s, vector<Token> &all) {
        int line = 1;
        bool first = true, directive = false;                      // first: nothing stood on this line yet
        for (size_t i = 0; i < s.size();) {
            char c = s[i], next = i + 1 < s.size() ? s[i + 1] : 0;
            if (c == '\\' && next == '\n') { line++; i += 2; }
            else if (c == '\\' && next == '\r' && i + 2 < s.size() && s[i + 2] == '\n') { line++; i += 3; }
            else if (c == '\n') { line++; i++; first = true; directive = false; }
            else if (isspace((unsigned char)c)) i++;
            else if (c == '/' && next == '/') { while (i < s.size() && s[i] != '\n') { if (s[i] == '\\' && i + 1 < s.size() && s[i + 1] == '\n') { line++; i++; } i++; } }
            else if (c == '/' && next == '*') {
                auto end = s.find("*/", i + 2);
                if (end == string::npos) return line;
                line += (int)count(s.begin() + (long)i, s.begin() + (long)end, '\n');
                i = end + 2;
            } else {
                size_t at = i++;
                auto kind = letter(c) ? Token::Word : digit(c) || (c == '.' && digit(next)) ? Token::Number : Token::Mark;
                if (kind == Token::Word) while (i < s.size() && (letter(s[i]) || digit(s[i]))) i++;
                if (kind == Token::Number) while (i < s.size() && (letter(s[i]) || digit(s[i]) || s[i] == '.' || ((s[i] == '+' || s[i] == '-') && (s[i - 1] == 'e' || s[i - 1] == 'E')))) i++;
                if (first && c == '#') directive = true;
                first = false;
                all.push_back({ kind, at, i, line, directive });
            }
        }
        return 0;
    }

    // Checks one file and makes it ready to stand in one shader with those of other mods: its own names get a number in front, its loops an end.
    void prepare(Job &j, Source &f) {
        const string &s = f.text;
        vector<Token> t;
        auto wrong = [&](int line, const string &sentence) { tell(j, "error", f.mod, f.name, line, sentence); };
        if (int line = read(s, t)) return wrong(line, "this /* has no */");
        auto word = [&](size_t i) { return i < t.size() ? s.substr(t[i].at, t[i].end - t[i].at) : string(); };
        auto is = [&](size_t i, Token::Kind kind) { return i < t.size() && t[i].kind == kind; };

        set<string> own;                                           // what this file declares outside of functions
        set<size_t> fields;                                        // names inside a struct: they stay
        vector<size_t> open, ifs;
        size_t body = 0;                                           // the depth inside of the struct that is being read
        bool heading = false;                                      // between `struct` and its {
        for (size_t i = 0; i < t.size(); i++) {
            auto w = word(i);
            if (t[i].directive && w == "#" && (!i || !t[i - 1].directive || t[i - 1].line != t[i].line)) {
                auto what = word(i + 1);
                if (!DIRECTIVES.count(what)) return wrong(t[i].line, "#" + what + " cannot stand in a hook");
                if (what == "define") own.insert(word(i + 2));
                if (what[0] == 'i') ifs.push_back(i);
                if (what == "endif") { if (ifs.empty()) return wrong(t[i].line, "this #endif has no #if"); ifs.pop_back(); }
                continue;
            }
            if (w == "#") return wrong(t[i].line, "# can only stand at the start of a line");
            if (is(i, Token::Word) && (REFUSED.count(w) || starts(w, "hook_") || starts(w, "atomic") || starts(w, "imageAtomic") || starts(w, "memoryBarrier")) && word(i - 1) != ".")
                return wrong(t[i].line, w + " belongs to the engine, a hook cannot use it");
            if (t[i].directive) continue;
            if (w == "(" || w == "{" || w == "[") { open.push_back(i); if (w == "{" && heading) { body = open.size(); heading = false; } }
            if (open.size() > DEEPEST) return wrong(t[i].line, "too many brackets inside each other");
            if (w == ")" || w == "}" || w == "]") {
                auto pair = open.empty() ? "" : word(open.back()) + w;
                if (pair != "()" && pair != "{}" && pair != "[]") return wrong(t[i].line, "this " + w + " closes nothing");
                if (body == open.size()) body = 0;
                open.pop_back();
            }
            if (!is(i, Token::Word) || !i) continue;
            auto before = word(i - 1), after = word(i + 1);
            if (before == "struct") { own.insert(w); heading = true; continue; }
            bool declared = (is(i - 1, Token::Word) && before != "return" && before != "else" && !t[i - 1].directive) || before == "]" || before == ",";
            if (body && open.size() == body && declared && (after == ";" || after == "," || after == "[")) fields.insert(i);
            if (open.empty() && declared && (after == "(" || after == "=" || after == ";" || after == "," || after == "[")) {
                own.insert(w);
                if (w == string("mod_") + f.hook->name) f.line = t[i].line;
            }
        }
        if (!open.empty()) return wrong(t[open.back()].line, "this " + word(open.back()) + " is never closed");
        if (!ifs.empty()) return wrong(t[ifs.back()].line, "this #if has no #endif");
        auto name = string("mod_") + f.hook->name;
        if (!own.count(name)) return wrong(1, "there is no function " + swap_all(f.hook->head, "hook_", "mod_") + " in this file");

        map<size_t, string> before, instead;                       // place in the text -> what is put there
        for (size_t i = 0; i < t.size(); i++) {
            auto w = word(i);
            if (!is(i, Token::Word)) continue;
            if (own.count(w) && !fields.count(i) && word(i - 1) != ".") instead[t[i].at] = "m" + to_string(f.mod) + "_" + w;
            if (w != "for" && w != "while") continue;
            // for (a; b; c) becomes for (a; mod_round() && (b); c), and while (b) becomes while (mod_round() && (b)).
            size_t end = i + 1, depth = 0;
            vector<size_t> parts = { i + 1 };
            for (; end < t.size() && t[end].directive == t[i].directive; end++) {
                auto e = word(end);
                if (e == "(" || e == "{" || e == "[") depth++;
                if (e == ")" || e == "}" || e == "]") if (depth-- == 1) break;
                if (e == ";" && depth == 1) parts.push_back(end);
                if (!depth) break;
            }
            parts.push_back(end);
            if (word(i + 1) != "(" || word(end) != ")" || parts.size() != (w == "for" ? 4u : 2u))
                return wrong(t[i].line, w == "for" ? "a for loop is written for (int i = 0; i < 8; ++i)" : "a while loop is written while (condition)");
            size_t from = parts[parts.size() - (w == "for" ? 3 : 2)], to = parts[parts.size() - (w == "for" ? 2 : 1)];
            if (is(from + 1, Token::Word) && is(from + 2, Token::Word) && to > from + 2) return wrong(t[i].line, "declare " + word(from + 2) + " before the loop");
            instead[t[from].at] = word(from) + (to > from + 1 ? "mod_round() && (" : "mod_round()");
            if (to > from + 1) before[t[to].at] = ")";
        }
        for (size_t i = 0; i < s.size(); i++) {
            if (auto b = before.find(i); b != before.end()) f.ready += b->second;
            if (auto w = instead.find(i); w != instead.end()) {
                f.ready += w->second;
                while (i + 1 < s.size() && (letter(s[i]) || digit(s[i])) && (letter(s[i + 1]) || digit(s[i + 1]))) i++;
            } else f.ready += s[i];
        }
        f.ready += "\n";
    }

    // ── one shader of the engine ────────────────────────────────────────────────────────

    string line_mark(int line, const string &file) { return "#line " + to_string(line) + " \"" + file + "\"\n"; }
    string place(const Source &f) { return to_string(f.mod) + "/" + f.name; }

    // What stands in a shader instead of mod/<hook>.glsl. only: just this mod; -1: all that have no mistake.
    string hook_text(const Job &j, const Hook &hook, int only, bool &first) {
        string s, calls, head = hook.head;
        if (first) s += line_mark(1, "engine/hooks") + "int mod_rounds;\nbool mod_round() { return --mod_rounds >= 0; }\n" + j.numbers;
        first = false;
        for (auto &f : j.sources) {
            if (f.hook != &hook || j.mods[f.mod].bad || (only >= 0 && f.mod != only)) continue;
            s += line_mark(1, place(f)) + f.ready;
            calls += line_mark(f.line, place(f) + "#") + "mod_rounds = " + ROUNDS + "; " + swap_all(hook.call, "hook_", "m" + to_string(f.mod) + "_mod_") + ";\n";
        }
        return s + line_mark(1, "engine/hooks") + head + " {\n" + calls + line_mark(1, "engine/hooks") + (head[0] == 'v' && head[1] == 'e' ? "return color;\n}\n" : "}\n");
    }

    struct Whole { string text; bool hooked = false, first = true; };         // a shader with everything it includes
    bool flatten(const Job &j, const string &name, int only, Whole &w, int deep = 0) {
        auto file = j.engine.find(name);
        if (file == j.engine.end() || deep > 20) return false;
        const string &s = file->second;
        w.text += deep ? line_mark(1, "engine/" + name) : "";
        int line = 1;
        for (size_t at = 0; at < s.size(); line++) {
            auto end = min(s.find('\n', at), s.size());
            auto row = s.substr(at, end - at);
            at = end + 1;
            auto mark = row.find_first_not_of(" \t"), q = row.find('"'), q2 = q == string::npos ? q : row.find('"', q + 1);
            if (mark == string::npos || row[mark] != '#' || row.find("include") != row.find_first_not_of(" \t", mark + 1) || q2 == string::npos) {
                w.text += row + "\n";
                if (!deep && line == 1) w.text += "#extension GL_GOOGLE_cpp_style_line_directive : enable\n" + line_mark(2, "engine/" + name);
                continue;
            }
            auto want = row.substr(q + 1, q2 - q - 1);
            const Hook *hook = nullptr;
            for (auto &h : HOOKS) if (want == string("../mod/") + h.name + ".glsl" || want == string("mod/") + h.name + ".glsl") hook = &h;
            if (hook) { w.text += hook_text(j, *hook, only, w.first); w.hooked = true; }
            else {
                auto near = name.substr(0, name.rfind('/') + 1) + want;            // render/../common/screen.glsl is common/screen.glsl
                for (size_t up; (up = near.find("/../")) != string::npos;) { auto from = up ? near.rfind('/', up - 1) : string::npos; near.erase(from == string::npos ? 0 : from + 1, up + 4 - (from == string::npos ? 0 : from + 1)); }
                if (!flatten(j, j.engine.count(near) ? near : want, only, w, deep + 1)) return false;
            }
            w.text += line_mark(line + 1, "engine/" + name);
        }
        return true;
    }

    // Exactly as scripts/build_shaders.py: glslc --target-env=vulkan1.1 -g -O0.
    bool compile(const string &text, const string &name, const string &switches, vector<unsigned> &code, string &log) {
        auto kind = name.substr(name.rfind('.') + 1);
        auto stage = kind == "comp" ? EShLangCompute : kind == "vert" ? EShLangVertex : EShLangFragment;
        auto rules = (EShMessages)(EShMsgSpvRules | EShMsgVulkanRules);
        glslang::TShader shader(stage);
        const char *s = text.c_str();
        shader.setStrings(&s, 1);
        shader.setPreamble(switches.c_str());
        shader.setEnvInput(glslang::EShSourceGlsl, stage, glslang::EShClientVulkan, 100);
        shader.setEnvClient(glslang::EShClientVulkan, glslang::EShTargetVulkan_1_1);
        shader.setEnvTarget(glslang::EShTargetSpv, glslang::EShTargetSpv_1_3);
        if (!shader.parse(GetDefaultResources(), 450, false, rules)) { log = shader.getInfoLog(); return false; }
        glslang::TProgram program;
        program.addShader(&shader);
        if (!program.link(rules)) { log = program.getInfoLog(); return false; }
        glslang::SpvOptions options;
        options.generateDebugInfo = true;
        options.disableOptimizer = true;
        glslang::GlslangToSpv(*program.getIntermediate(stage), code, &options);
        return !code.empty();
    }

    // What glslang says, in plain words. It writes: 'name' : what is wrong  more
    string type_name(string s) {                                   // in 3-component vector of float is vec3
        for (auto word : { "global ", "temp ", "const ", "inout ", "in ", "out ", "highp ", "uniform ", "structure{", "}" }) s = swap_all(s, word, "");
        auto of = s.find("-component vector of ");
        if (of != string::npos && of) s = map<string, string>{ { "float", "vec" }, { "int", "ivec" }, { "uint", "uvec" }, { "bool", "bvec" } }[s.substr(of + 21)] + s[of - 1];
        while (!s.empty() && s[0] == ' ') s = s.substr(1);
        return s;
    }
    string token_name(const string &s) {                           // SEMICOLON is ;
        static const map<string, string> marks = { { "COMMA", "," }, { "SEMICOLON", ";" }, { "LEFT_PAREN", "(" }, { "RIGHT_PAREN", ")" }, { "LEFT_BRACE", "{" }, { "RIGHT_BRACE", "}" },
            { "LEFT_BRACKET", "[" }, { "RIGHT_BRACKET", "]" }, { "EQUAL", "=" }, { "IDENTIFIER", "a name" }, { "COLON", ":" }, { "DOT", "." }, { "$end", "the end of the file" } };
        if (auto m = marks.find(s); m != marks.end()) return m->second;
        string low = s;
        for (auto &c : low) c = c == '_' ? ' ' : (char)tolower((unsigned char)c);
        return low;
    }
    string plain(const string &said) {
        auto end = said.find("' : ");
        if (said.empty() || said[0] != '\'' || end == string::npos) return said;
        auto name = said.substr(1, end - 1), what = said.substr(end + 4);
        what.erase(0, what.find_first_not_of(' '));
        while (!what.empty() && what.back() == ' ') what.pop_back();
        if (name.size() > 2 && name[0] == 'm' && digit(name[1])) name = name.substr(name.find('_') + 1);
        if (what == "undeclared identifier") return "there is no " + name + " here";
        if (what == "no matching overloaded function found") return "there is no function " + name + " that takes these values";
        if (starts(what, "syntax error, unexpected ")) {           // unexpected RETURN, expecting COMMA or SEMICOLON
            auto rest = what.substr(25), wants = string();
            if (auto comma = rest.find(", expecting "); comma != string::npos) { wants = rest.substr(comma + 12); rest = rest.substr(0, comma); }
            if (wants.empty()) return token_name(rest) + " does not fit here";
            string missing;
            for (size_t at = 0, next; at < wants.size(); at = next + 4) {
                next = min(wants.find(" or ", at), wants.size());
                missing += (at ? " or " : "") + token_name(wants.substr(at, next - at));
            }
            return missing + " is missing before " + token_name(rest);
        }
        auto from = what.find("cannot convert from '"), to = what.find("' to '");
        if (from != string::npos && to != string::npos) return "a " + type_name(what.substr(from + 21, to - from - 21)) + " cannot become a " + type_name(what.substr(to + 6, what.size() - to - 7));
        return name.empty() ? what : name + ": " + what;
    }

    // Reads "<number>/<file>:<line>: <sentence>", as glslang and the exact pass write places. Tells it and gives back true when that is in a mod.
    bool explain(Job &j, const string &row) {
        auto slash = row.find('/'), colon = slash == string::npos ? slash : row.find(':', slash);
        if (colon == string::npos || !slash || !all_of(row.begin(), row.begin() + (long)slash, digit)) return false;
        size_t mod = (size_t)atoi(row.substr(0, slash).c_str()), next = row.find(':', colon + 1);
        if (mod >= j.mods.size() || next == string::npos || !digit(row[colon + 1])) return false;
        auto file = row.substr(slash + 1, colon - slash - 1), sentence = row.substr(min(next + 2, row.size()));
        int line = atoi(row.c_str() + colon + 1);
        if (sentence.find("' : compilation terminated") != string::npos) return true;
        if (!file.empty() && file.back() == '#') {                 // the call that agonc wrote itself
            file.pop_back();
            for (auto &f : j.sources) if (f.mod == (int)mod && f.name == file) sentence = "this function must be written " + swap_all(f.hook->head, "hook_", "mod_");
        }
        tell(j, "error", (int)mod, file, line, plain(sentence));
        return true;
    }

    struct Made { string name; vector<uint32_t> code; uint32_t push = 0; };     // push: bytes of its push constants
    // One shader with the hooks of the mods. 1: made, 0: no hook of a mod is in it, -1: it has mistakes; they stand in `log`, one in each line.
    int make(const Job &j, const string &name, const string &switches, bool exact, int only, vector<uint32_t> &result, string &log) {
        Whole whole;
        if (!flatten(j, name, only, whole)) { log = "a file that " + name + " includes is missing\n"; return -1; }
        if (!whole.hooked && !j.every) return 0;
        vector<unsigned> code;
        if (!compile(whole.text, name, switches, code, log)) return -1;
        string raw((const char *)code.data(), code.size() * 4);
        bool inside = false;                                       // the names are still in it: is a function of a mod among them?
        for (auto &h : HOOKS) if (raw.find(string("_mod_") + h.name + "(") != string::npos) inside = true;
        if (!inside && !j.every) return 0;
        auto done = exact ? exact_pass(code.data(), code.size()) : exact_strip(code.data(), code.size());
        if (!done.code) { log = done.problem; return -1; }
        result.assign(done.code, done.code + done.words);
        free(done.code);
        return 1;
    }

    // The switches of every variant, from the line "// build: PASS=0,1", as in scripts/build_shaders.py.
    struct Variant { string name, switches; };
    vector<Variant> variants(const string &file, const string &text) {
        vector<Variant> all = { { file, "" } };
        auto at = text.find("\n// build: ");
        if (at == string::npos) return all;
        auto row = text.substr(at + 11, text.find('\n', at + 1) - at - 11) + " ";
        for (size_t from = 0, to; (to = row.find(' ', from)) != string::npos; from = to + 1) {
            auto part = row.substr(from, to - from);
            auto is = part.find('=');
            if (is == string::npos) continue;
            vector<Variant> more;
            auto values = part.substr(is + 1) + ",";
            for (auto &v : all) for (size_t a = 0, b; (b = values.find(',', a)) != string::npos; a = b + 1) {
                auto key = part.substr(0, is), value = values.substr(a, b - a);
                more.push_back({ v.name + " " + key + "=" + value, v.switches + "#define " + key + " " + value + "\n" });
            }
            all = more;
        }
        return all;
    }
    bool is_exact(const string &name, const string &text) {
        if (name.size() < 5 || name.substr(name.size() - 5) != ".comp" || text.find("\n// picture only") != string::npos) return false;
        return starts(name, "world/") || starts(name, "matter/") || starts(name, "solid/") || starts(name, "common/check/") || text.find("\n// exact\n") != string::npos;
    }

    // ── the job ─────────────────────────────────────────────────────────────────────────

    // job.txt, one line each, the same shape as for code (loader.goose):
    //   mod philipi.night                  what follows belongs to this mod; the first one is number 0
    //   file shaders/finish.glsl 1234      a file of 1234 bytes; they follow in the next lines
    //   number MAT_honey 17                a number that every hook may use
    //   engine render/tone.comp 1234       this text instead of the engine's own shader
    //   every                              all shaders, also those without a hook
    bool read_job(Job &j, const string &s) {
        for (auto &e : ENGINE_SHADERS) j.engine[e.name] = e.text;
        for (size_t at = 0; at < s.size();) {
            auto end = min(s.find('\n', at), s.size());
            auto row = s.substr(at, end - at);
            at = end + 1;
            auto space = row.find(' '), last = row.rfind(' ');
            auto what = row.substr(0, space), rest = space == string::npos ? "" : row.substr(space + 1);
            if (what == "mod") j.mods.push_back({ rest });
            if (what == "every") j.every = true;
            if (what == "number" && last > space) j.numbers += "const uint " + rest.substr(0, last - space - 1) + " = " + row.substr(last + 1) + "u;\n";
            if (what != "file" && what != "engine") continue;
            auto size = (size_t)strtoull(row.c_str() + last, nullptr, 10);
            if (last <= space || size > s.size() - min(at, s.size())) return false;                          // cut off
            auto name = rest.substr(0, last - space - 1), text = s.substr(at, size);
            at += size + 1;
            if (what == "engine") { j.engine[name] = text; continue; }
            if (j.mods.empty()) return false;
            if (starts(text, "\xEF\xBB\xBF")) text = text.substr(3);
            Source f { (int)j.mods.size() - 1, nullptr, name, text };
            for (auto &h : HOOKS) if (name == string("shaders/") + h.name + ".glsl") f.hook = &h;
            if (f.hook) j.sources.push_back(f);
            else tell(j, "note", f.mod, name, 0, starts(name, "shaders/passes/") ? "this version of Agon cannot build passes of mods yet"
                                                                               : "no hook has this name; the hooks are matter, surface, volume, sky, finish and ui");
        }
        return !j.mods.empty() || j.every;
    }

    bool build(Job &j, vector<Made> &made) {
        for (auto &f : j.sources) prepare(j, f);
        for (auto &f : j.sources) {                                // a hook that no shader of the engine calls does nothing: the player has to know
            auto call = string("mod/") + f.hook->name + ".glsl\"";
            if (none_of(j.engine.begin(), j.engine.end(), [&](const auto &e) { return e.second.find(call) != string::npos; }))
                tell(j, "note", f.mod, f.name, 0, "nothing in this version of Agon calls this hook yet");
        }
        while (true) {                                             // each round takes out at least one mod
            size_t healthy = count_if(j.sources.begin(), j.sources.end(), [&](const Source &f) { return !j.mods[f.mod].bad; });
            made.clear();
            bool again = false;
            if (!healthy && !j.every) return true;
            for (auto &[name, text] : j.engine) {
                if (name.size() < 5 || name.substr(name.size() - 5) == ".glsl") continue;
                for (auto &v : variants(name, text)) {
                    Made one { v.name };
                    string log;
                    int done = make(j, name, v.switches, is_exact(name, text), -1, one.code, log);
                    if (done > 0) {
                        ShaderNeeds needs;
                        if (auto problem = spirv_read(one.code.data(), one.code.size(), &needs)) { done = -1; log = problem; }
                        else { one.push = needs.push_bytes; made.push_back(one); }
                    }
                    if (done >= 0) continue;
                    bool found = false;
                    auto each = [&](const string &from) {
                        for (size_t at = 0, end; at < from.size(); at = end + 1) {
                            end = min(from.find('\n', at), from.size());
                            auto row = from.substr(at, end - at);
                            if (explain(j, starts(row, "ERROR: ") ? row.substr(7) : row)) found = true;
                        }
                    };
                    each(log);
                    // No line of a mod was named. Then each mod is tried alone.
                    for (auto &f : j.sources) {
                        if (found || j.mods[f.mod].bad) continue;
                        string alone;
                        if (make(j, name, v.switches, is_exact(name, text), f.mod, one.code, alone) >= 0) continue;
                        tell(j, "error", f.mod, f.name, f.line, alone.find("Recursion") != string::npos ? "a function of this file calls itself; shaders cannot do that"
                                                              : "with this hook " + v.name + " cannot be built: " + alone.substr(0, alone.find('\n')));
                        found = true;
                    }
                    if (!found) { tell(j, "error", -1, name, 0, v.name + " cannot be built: " + log.substr(0, log.find('\n'))); return false; }
                    again = true;
                }
                if (again) break;
            }
            if (!again) return true;
        }
    }
}

// Reads the text of job.txt. `said`: the messages, as for code. `result`: for each shader a line "shader <bytes> <bytes of push constants> <name>", its SPIR-V and a line end.
extern "C" bool agonc_shaders(Bytes job, Out said, Out result) {
    static bool open;                                             // still true: the job before this one was stopped in the middle
    agonc_held = true;
    if (open) glslang::FinalizeProcess();                         // its tables may be half made
    glslang::InitializeProcess();
    open = true;
    agonc_held = false;
    Job j;
    vector<Made> made;
    bool fine = read_job(j, string((const char *)job.data, (size_t)job.len));
    if (!fine) j.said = "error\t-1\tjob.txt\t0\tthere is nothing to compile in this folder\n";
    fine = fine && build(j, made);
    out_text(said, j.said.c_str());
    if (fine) for (auto &m : made) {
        out_text(result, ("shader " + to_string(m.code.size() * 4) + " " + to_string(m.push) + " " + m.name + "\n").c_str());
        out_bytes(result, m.code.data(), (int64_t)m.code.size() * 4);
        out_text(result, "\n");
    }
    agonc_held = true;
    glslang::FinalizeProcess();
    open = agonc_held = false;
    return fine;
}
