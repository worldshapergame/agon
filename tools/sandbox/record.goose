// tools/sandbox/record.goose (sandbox): calculates the first seconds of the sandbox with the real solver and writes them down: mods/agon.base/sandbox/beginning.bin.
// tools/sandbox/record.py compiles and starts it. What is in the file and why: src/sandbox/record.goose. It has to be made anew whenever the scene, a material or the solver changes;
// tests/sandbox/record_test.py says when that was forgotten.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import std;
extern fn c_close() = "gfx_close";

let PICTURES: i64 = 150;   let EVERY: i64 = 2;   let STATES: i64 = 5;    let APART: i64 = 60;          // five seconds
var s = sandbox::Sandbox { .. };
var bits: matter::Bit[>..] = [];   var words: i32[>..] = [];
fn main() {
    assert(gfx::init(true));
    assert(sandbox::open(s));
    let m .= sandbox::stuff;
    s.small = 0;  sandbox::wake(s);
    loop { let made, many = matter::solver_made(m);  if made == many { break; } }
    var pictures: u32[>..] = [];  var states: u32[>..] = [];  var grains: u32[>..] = [];  var rows: u32[>..] = [];
    for t in 0..PICTURES * EVERY {
        let work = matter::tick_whole(m, t, false);
        assert(work.faults == 0);
        if (t + 1) % EVERY != 0 && (t + 1) % APART != 0 { continue; }
        matter::look(m, bits, words);
        if (t + 1) % EVERY == 0 {
            pictures.push(grains.len as! u32 / 2);
            var many: u32 = 0;
            for &b in bits {
                var at: u32[3] = [0; 3];
                for a in 0..3 { at[a] = clamp((b.at[a] * 16.0 - sandbox::TRAY[a] + sandbox::RECORD_BASE[a]) * 512.0, 0.0, 65535.0) as! u32; }
                grains.push(at[0] | at[1] << 16);
                grains.push(at[2] | (b.recipe & 63) << 16 | (clamp(b.kelvin / 4.0, 0.0, 1023.0) as! u32) << 22);
                many += 1;
            }
            pictures.push(many);
        }
        if (t + 1) % APART == 0 {
            states.push(t as! u32 + 1);  states.push(rows.len as! u32);
            var many: u32 = 0;
            for i in 0..words.len / matter::WORDS {
                let at = i * matter::WORDS;
                if words[at + 24] <= 0 { continue; }
                for k in 0..matter::WORDS { rows.push(words[at + k] as! u32); }
                many += 1;
            }
            states.push(many);
        }
    }
    let head = sandbox::RECORD_HEAD + pictures.len + states.len;
    var out: u8[>..] = "AGONREC1";
    let start: u32[4] = [PICTURES as! u32, EVERY as! u32, STATES as! u32, APART as! u32];
    out.append(bytes_of(start));
    out.append(bytes_of(pictures));
    let first = head + grains.len;
    for i in 0..STATES { states[i * 3 + 1] += first as! u32; }
    out.append(bytes_of(states));  out.append(bytes_of(grains));  out.append(bytes_of(rows));
    assert(host::storage_write("beginning.bin", out));
    print("beginning.bin: ", out.len, " bytes, ", grains.len / 2, " particles in ", PICTURES, " pictures, ", STATES, " states");
    c_close();
}
