// The pinned Goose compiler as a library: its main is renamed, nothing in it is changed.
#define main goose_cli_main
#include "main.cpp"
#undef main
#include "jit_c_text.h"
#include "host.h"
using namespace goose;

static vector<pair<string, const void *>> game_functions;
void mod_function(const char *name, const void *address) { game_functions.emplace_back(name, address); }

static double now() { return chrono::duration<double, milli>(chrono::steady_clock::now().time_since_epoch()).count(); }

// Goose text -> C text -> machine code in this process's memory. nullptr: refused, the reason is on stderr.
void *mod_compile(const char *stdlib, const char *tcclib, const char *mod, const char *work, long long reserve, double *ms) {
    auto t = now(); auto header = cat(work, ".h"); string text;
    const char *args[] = { "goose", "--stdlib", stdlib, "--header", header.c_str(), "-o", work, mod, nullptr };
    if (goose_cli_main(8, (char **)args) || !LoadSource(work, text)) return nullptr;
    remove(work); remove(header.c_str());
    // The C is written for a separate runtime. In memory the runtime is ours, so its version line does not apply.
    if (auto p = text.find("#define GS_RUNTIME_VERSION"); p != string::npos) text.insert(p, "//");
    text = cat("#define GS_EMBEDDED_JIT 1\n#define GS_STACK_RESERVE ", reserve, "ull\n", jit_c_text, "\n", text,
               "\nvoid gs_jit_cleanup(void) { gs_aligned_free(gs_stks); gs_stks = NULL; gs_nstks = 0; }\n");
    TCCState *s = nullptr;
    try { RunOnCompilerStack([&]() -> int { s = CompileJit(text, tcclib, game_functions, false); return 0; }); }
    catch (CompileError &e) { fprintf(stderr, "%s\n", e.msg.c_str()); return nullptr; }
    *ms = now() - t;
    return s;
}
void *mod_symbol(void *code, const char *name) { return tcc_get_symbol((TCCState *)code, name); }
void mod_free_code(void *code) { tcc_delete((TCCState *)code); }
