// src/mods/hooks.goose (WS2): the life of the shader hooks of mods: one job for agonc with the hooks of all running mods, its result from the
// cache or fresh, and new pipelines for the picture. docs/MODDING.md §6, §23. The other side: native/mod/shaders.cpp.
// The picture goes on with what it has until all new pipelines are ready; then all of them change between two pictures.
import std;
import core;
import data;
import gfx;
import host;
import render;
import .library;
import .order;
import .code;
namespace mods;

let HOOK_FORM: i64 = 2;                                           // grows when job.txt or shaders.bin get another form
enum HookWork { Nothing, Writing, Compiling, Made, Building }
var hook_work = HookWork.Nothing; var hook_id: i32 = 0;           var hook_since: f64 = 0.0;    var hook_began: f64 = 0.0;
var hook_job: u8[>..] = [];                                       // the hooks of the set that should run
var hook_wanted: u8[..64] = "";   var hook_answered: u8[..64] = "";       // hashes of the job; "": no mod has a hook
var hook_key: u8[..64] = "";                                      // the job that is being worked on
var hook_heard: u8[>..] = [];                                     // what agonc said about the job that was answered last, with ids of mods

struct Pipe { shader: u8[..64] = "", push: u32 = 0, pipeline: gfx::Handle = gfx::Handle { .. } }
var pipes: Pipe[>..] = [];                                        // in the picture now
var next_pipes: Pipe[>..] = [];                                   // being built
var chip_refused = false;                                         // the graphics chip did not take one of them

fn hook_file(key: const u8[:], name: const u8[:]) -> u8[..120] { var t: u8[..120] = []; data::say(t, "cache/shaders/", key, "/", name); return t; }

fn want_hooks() {                                                 // called together with want_code()
    hook_job.clear();
    for &r in running {
        let m .= installed[r.at];
        if !m.shaders { continue; }
        var all: Path[>..] = [];
        files_of(m.dir, all);
        format(hook_job, "mod ", m.id, "\n");
        for &f in all {
            if !f.name.starts_with("shaders/") { continue; }
            var text: u8[>..] = [];
            host::storage_read(str(m.dir, "/", f.name), text);
            format(hook_job, "file ", f.name, " ", text.len, "\n");
            hook_job.append(text);
            hook_job.push('\n');
        }
    }
    hook_wanted.clear();
    if hook_job.len > 0 { let form = str(HOOK_FORM, " ", hook_job); hook_wanted = key_of(form); }
}

fn hooks_poll(r: render::Renderer&) {
    match hook_work {
        Nothing => {
            if hook_wanted == hook_answered { return; }
            hook_key = hook_wanted;
            hook_began = host::now_ms();
            next_pipes.clear();
            hook_heard.clear();
            if hook_key.len == 0 { hook_work = HookWork.Building; return; }                              // no hooks any more: the engine's own shaders come back
            if host::storage_read(hook_file(hook_key, "said.txt"), hook_heard) { hook_work = HookWork.Made; return; }      // made before
            host::storage_write_later(hook_file(hook_key, "job.txt"), hook_job);
            hook_since = host::now_ms();
            hook_work = HookWork.Writing;
        },
        Writing => {                                              // as code_poll()
            if host::now_ms() - hook_since < 180.0 || host::storage_time(hook_file(hook_key, "job.txt")) == 0 { return; }
            hook_id = host::compile("shader", str("cache/shaders/", hook_key));
            hook_work = HookWork.Compiling;
        },
        Compiling => {
            var text: u8[>..] = [];
            let done, worked = host::compile_done(hook_id, text);
            if !done { return; }
            var own: u8[>..] = [];
            host::storage_read(hook_file(hook_key, "job.txt"), own);
            if with_ids(text, worked, own, hook_heard) { host::storage_write_later(hook_file(hook_key, "said.txt"), hook_heard); }
            hook_work = HookWork.Made;
        },
        Made => {
            if hook_key != hook_wanted { hook_work = HookWork.Nothing; return; }                         // something changed meanwhile: look again
            var made: u8[>..] = [];
            if host::storage_read(hook_file(hook_key, "shaders.bin"), made) { read_shaders(made); }
            read_said(true);
            hook_work = HookWork.Building;
        },
        Building => {                                             // the driver makes the pipelines in the background
            for &p in next_pipes { let ready, _ = gfx::is_ready(p.pipeline); if !ready { return; } }
            hook_answered = hook_key;
            hook_work = HookWork.Nothing;
            change_picture(r);
        },
    }
}
// Each shader is a line "shader <bytes> <bytes of push constants> <name>", its SPIR-V and a line end.
fn read_shaders(made: const u8[:]) {
    var at = 0;
    while at < made.len {
        var end = at;
        while end < made.len && made[end] != '\n' { end += 1; }
        let _, a, _ = split_once(made[at..end], ' ');
        let bytes, b, _ = split_once(a, ' ');
        let push, name, three = split_once(b, ' ');
        let size, one = parse_int(bytes);
        let pushed, two = parse_int(push);
        if !one || !two || !three || size <= 0 || end + 1 + size > made.len { return; }       // a damaged file
        var p = Pipe { push: pushed as! u32, pipeline: gfx::compute_from_spirv(made[end + 1..end + 1 + size], pushed as! u32) };
        data::say(p.shader, name);
        next_pipes.push(p);
        at = end + 2 + size;
    }
}
fn change_picture(r: render::Renderer&) {
    var fine: i64 = 0;
    chip_refused = false;
    for &p in next_pipes {
        let _, worked = gfx::is_ready(p.pipeline);
        if worked { render::use_pipeline(r, p.shader, p.pipeline); fine += 1; }
        else { chip_refused = true; host::log(2, str("the graphics chip does not take ", p.shader, " with the hooks of the mods")); }
    }
    for &old in pipes {                                           // those without a hook now get the engine's own shader back
        var stays = false;
        for &p in next_pipes { if p.shader == old.shader { stays = true; } }
        if !stays { render::use_pipeline(r, old.shader, gfx::compute(old.shader, old.push)); }
        gfx::destroy(old.pipeline);
    }
    if fine > 0 || pipes.len > 0 { host::log(1, str("graphics code of mods: ", fine, " shaders are in the picture after ", round(host::now_ms() - hook_began), " ms")); }
    pipes.clear();
    pipes.append(next_pipes);
    next_pipes.clear();
}
