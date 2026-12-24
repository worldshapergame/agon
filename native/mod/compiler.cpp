// native/mod/compiler.cpp (WS2): the pinned Goose compiler as three functions, for agonc.goose.
// Of its source only what turns Goose into C is included, in the order of its main.cpp and unchanged: no projects, packages, editors or
// running of programs. All texts come from memory, nothing is written.
#include "includes.h"
#include "utils.h"
#include "small_vector.h"
#include "flat_map.h"
#include "lexer.h"
#include "ast.h"
#include "dump.h"
#include "clone.h"
#include "parser.h"
#include "resolve.h"
#include "builtins.h"
#include "gfx.h"
#include "typecheck.h"
#include "typecheck_types.h"
#include "typecheck_exprs.h"
#include "typecheck_expansion.h"
#include "typecheck_flow.h"
#include "typecheck_linear.h"
#include "typecheck_coro.h"
#include "typecheck_calls.h"
#include "typecheck_builtins.h"
#include "typecheck_nodes.h"
#include "optimize.h"
#include "optimize_basecase.h"
#include "optimize_tre.h"
#include "optimize_loops.h"
#include "optimize_reassoc.h"
#include "bce.h"
#include "codegen.h"
#include "codegen_types.h"
#include "codegen_frames.h"
#include "codegen_values.h"
#include "codegen_construct.h"
#include "codegen_stmts.h"
#include "codegen_calls.h"
#include "codegen_builtins.h"
#include "codegen_render.h"
#include "codegen_emit.h"
#include "codegen_stacks.h"
#include "codegen_merge.h"
#include "codegen_coro.h"
#include "codegen_nodes.h"
#include "json.h"
#include "codegen_debugmap.h"
#include "runtime_inline.h"
#include "../abi.h"
#include "agonc.h"
#include "inside.h"
#include <new>

using namespace goose;

// embed_shader belongs to graphics libraries of Goose. The loader refuses it in mods, so this is never asked.
extern "C" gs_shaderc_result gs_shaderc_compile(const char *, const char *, int) { return {}; }
extern "C" void gs_shaderc_free(gs_shaderc_result *) {}

namespace {
    map<string, string> texts;                                     // path -> text: the program, the library, what mods see
    struct Token { uint8_t kind; int32_t at, end, line; };         // as in loader.goose, but not packed
    enum { IS_WORD, IS_NUMBER, IS_TEXT, IS_MARK };
    constexpr int64_t MOST_LISTS = 1024;                           // GS_MAX_STACKS of the runtime

    void add(Out out, const string &s) { out_bytes(out, s.data(), (int64_t)s.size()); }

    // One line per problem: file, line, message, then the places it was reached through. Tabs between, no line breaks inside.
    void tell(Out out, const Ast &ast, const Diagnostic &d) {
        auto place = [&](const DiagLoc &w) {
            auto known = w.fileidx >= 0 && w.fileidx < (int)ast.sources.size();
            return cat(known ? ast.sources[w.fileidx].first : string(), "\t", w.line);
        };
        auto flat = [](string s) { for (auto &c : s) if (c == '\n' || c == '\t') c = ' '; return s; };
        auto line = cat(d.warning ? "note\t" : "error\t", place(d.where), "\t", flat(d.message));
        for (auto &r : d.related) Append(line, "\t", place(r.where), "\t", flat(r.message));
        add(out, line + "\n");
    }

    string runtime(const char *name) {                             // one file of Goose's own runtime
        for (auto &file : runtime_files) if (string_view(file.name) == name) return string(file.text);
        return "";
    }

    // Reads the root and everything it imports, each file once. main.cpp has it as ParseProgram, together with packages from the internet
    // and files of the disk; here only `texts` exist. `import .a.b;` counts from the folder of the file, `import a.b;` from the root folder
    // of the program and then from lib/, the standard library.
    void parse(Ast &ast, const string &root) {
        ast.packages.push_back(Package { "mods", "", false });
        ast.packages.push_back(Package { "stdlib", "lib/", true });
        vector<string> paths = { root };
        map<string, int> number = { { root, 0 } };
        vector<vector<int>> imports;
        for (size_t i = 0; i < paths.size(); i++) {
            auto path = paths[i];
            bool library = path.rfind("lib/", 0) == 0;
            ast.sources.emplace_back(path, make_unique<string>(texts[path]));
            ast.filepkg.push_back(library);
            imports.emplace_back();
            Parser parser(ast, ast.sources[i].first, *ast.sources[i].second, (int)i);
            parser.ParseTop();
            for (auto &want : parser.imports) {
                auto from = want.relative ? path.substr(0, path.find_last_of('/') + 1) : string();
                auto file = from + want.path + ".goose";
                if (!want.relative && !texts.count(file)) file = "lib/" + want.path + ".goose";
                if (!want.source.empty() || !texts.count(file)) {
                    Diagnostic d;
                    d.where = LocOf(want.line);
                    d.message = "there is no module " + want.path;
                    ast.Report(d);
                    continue;
                }
                ast.imports.push_back({ want.line, want.end, file });
                auto [at, fresh] = number.emplace(file, (int)paths.size());
                if (fresh) paths.push_back(file);
                imports[i].push_back(at->second);
            }
        }
        for (auto &a : ast.nsaliases) {
            if (!ast.errors.empty() || ast.FindNS(a.target)) continue;
            Diagnostic d;
            d.where = LocOf(a.targetline);
            d.message = cat("unknown namespace ", a.target);
            ast.Report(d);
        }
        // Start values are calculated in the order of the imports: first those of a file that is imported, then those of the file itself.
        vector<int> order(paths.size(), -1);
        int next = 0;
        function<void(int)> visit = [&](int f) {
            if (order[f] != -1) return;
            order[f] = -2;
            for (int g : imports[f]) visit(g);
            order[f] = next++;
        };
        for (size_t i = 0; i < paths.size(); i++) visit((int)i);
        std::stable_sort(ast.globals.begin(), ast.globals.end(), [&](VarDecl *a, VarDecl *b) { return order[a->line.fileidx] < order[b->line.fileidx]; });
    }

    // The compiler calls itself as deep as the code is nested, and stops with a message before its stack ends. The thread of a job has a
    // stack of known size (agonc.h); main.cpp does the same with its RunOnCompilerStack.
    constexpr size_t SPARE = (size_t)4 << 20;
    bool deep(const function<bool()> &work) { stackfloor = StackPointer() - (AGONC_STACK - SPARE); return work(); }
}

// The heap of the compiler, shaders.cpp and glslang included. It says when it is at work, because then nobody may leave the job: a lock would stay closed.
static void *heap(size_t size) {
    if (agonc_stopping && !agonc_held) agonc_leave();
    agonc_busy = true;
    void *p = malloc(size ? size : 1);
    agonc_busy = false;
    if (!p) agonc_leave();                                        // no memory: the job ends, the game goes on
    return p;
}
static void heap_free(void *p) { agonc_busy = true; free(p); agonc_busy = false; }
void *operator new(size_t size) { return heap(size); }
void *operator new[](size_t size) { return heap(size); }
void *operator new(size_t size, const std::nothrow_t &) noexcept { return heap(size); }
void *operator new[](size_t size, const std::nothrow_t &) noexcept { return heap(size); }
void operator delete(void *p) noexcept { heap_free(p); }
void operator delete[](void *p) noexcept { heap_free(p); }
void operator delete(void *p, size_t) noexcept { heap_free(p); }
void operator delete[](void *p, size_t) noexcept { heap_free(p); }

extern "C" void agonc_text(Bytes path, Bytes text) {
    texts[string((const char *)path.data, (size_t)path.len)] = string((const char *)text.data, (size_t)text.len);
}

// The words, numbers, texts and marks of a Goose text, exactly as the compiler reads them. 0, or the line with a mistake.
extern "C" int32_t agonc_tokens(Bytes text, Out tokens, Out problem) {
    string s((const char *)text.data, (size_t)text.len);
    try {
        for (Lexer lex("", s.c_str(), 0, s.c_str() + s.size()); lex.tok != T_EOF; lex.Next()) {
            auto c = lex.attr[0];
            uint8_t kind = lex.tok == T_STRLIT ? IS_TEXT : lex.tok == T_INTLIT || lex.tok == T_FLTLIT ? IS_NUMBER : IsIdentStart(c) ? IS_WORD : IS_MARK;
            int32_t at = (int32_t)(lex.attr.data() - s.c_str()), end = at + (int32_t)lex.attr.size(), line = lex.tokline;
            uint8_t raw[13] = { kind };
            memcpy(raw + 1, &at, 4); memcpy(raw + 5, &end, 4); memcpy(raw + 9, &line, 4);
            out_add(tokens, raw, 1, sizeof raw);
        }
    } catch (CompileError &e) {
        add(problem, e.diags.empty() ? e.msg : e.diags[0].message);
        return e.diags.empty() ? 1 : max(1, e.diags[0].where.line);
    }
    return 0;
}

// The whole program, from its root text, to C for libagonmod. `loops` is put in front of the program's own functions, so
// that it counts their loops and not those of the runtime.
extern "C" bool agonc_compile(Bytes root, int64_t reserve, Bytes loops, Out c, Out problems) {
    Ast ast;
    ast.sink = [&](const Diagnostic &d) { tell(problems, ast, d); };
    auto compile = [&]() -> bool {
        parse(ast, string((const char *)root.data, (size_t)root.len));
        if (!ast.errors.empty()) return false;
        ResolveTypeNames(ast);
        if (!ast.errors.empty()) return false;
        TypeCheckProgram(ast, true, false);
        if (!ast.errors.empty()) return false;
        Optimizer opt(ast, DEFAULTOPTLEVEL);
        BCE bce(ast);
        bce.RunAll();
        if (!bce.checkfreefails.empty()) throw bce.CheckfreeError();
        string ext = runtime("runtime_ext.h");
        CodeGen cg(ast, ext, {}, false, true, false, MOST_LISTS, false, false);
        if (cg.usesthreads) throw CompileError { "mods cannot start threads" };
        add(c, cat("#define GS_SEPARATE_RUNTIME 1\n", cg.predefs, "#define GS_STACK_RESERVE ", reserve, "ull\n#define GS_EMBEDDED_JIT 1\n",
                   runtime("jit_c.h"), "\n", runtime("runtime.h"), "\n", cg.head, ext, "\n", string((const char *)loops.data, (size_t)loops.len), cg.result));
        return true;
    };
    return deep([&]() -> bool {
        try {
            return compile();
        } catch (CompileError &e) {
            if (e.diags.empty()) { Diagnostic d; d.message = e.msg; tell(problems, ast, d); }
            for (auto &d : e.diags) tell(problems, ast, d);
        } catch (Abandoned &) {
        } catch (std::exception &e) {
            Diagnostic d; d.message = e.what(); tell(problems, ast, d);
        }
        return false;
    });
}
