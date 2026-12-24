// tests/data/parse_test.goose (WS2): JSON as people write it, the sentence for each kind of mistake, and files that are cut off or damaged
// at any place: Agon may refuse them, but never stop.
import vec;
import core from "../../src/core";       import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";       import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter";
import .kinds;
import std;

fn good() {
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    let text = "\xef\xbb\xbf// first line\r\n{ \"a\": [1, 2.5e3, -7,], /* two\n lines */ \"b\": { \"c\": \"h\\u00e4\\n\\ud83d\\ude00\\\\\" },\n \"yes\": true, \"none\": null, \"yes\": false, }\n";
    let root, line, wrong = data::parse(text, nodes, pool);
    assert(root > 0 && line == 0 && wrong == "");
    let d = data::Doc { nodes: nodes, pool: pool };
    let a = data::member(d, root, "a");
    assert(d.nodes[root].is == data::Is.Object && d.nodes[root].count == 5 && d.nodes[a].count == 3 && d.nodes[a].line == 2);
    var sum = 0.0;
    data::each(d, a) { n => sum += d.nodes[n].number; };
    assert(sum == 2494.0);
    let c = data::member(d, data::member(d, root, "b"), "c");
    assert(data::text_of(d, c) == "hä\n😀\\" && d.nodes[c].line == 3);
    let yes = data::member(d, root, "yes");
    assert(d.nodes[yes].is == data::Is.No && d.nodes[yes].line == 4 && data::member(d, root, "nothing") == 0 && data::member(d, a, "x") == 0);      // the later one counts
}

struct Bad { text: const u8[:], line: i32, says: const u8[:] }
fn sentences() {
    let all: Bad[] = [
        Bad { text: "", line: 1, says: "the file is empty" }, Bad { text: "// only this\n", line: 2, says: "the file is empty" },
        Bad { text: "{", line: 1, says: "the file ends too early: } is missing" }, Bad { text: "[1,", line: 1, says: "the file ends too early: a closing bracket is missing" },
        Bad { text: "{\"a\" 1}", line: 1, says: "after 'a' a : is missing" }, Bad { text: "{\"a\": }", line: 1, says: "a value is missing here" },
        Bad { text: "{\"a\": 1\n \"b\": 2}", line: 2, says: "a comma is missing before this" }, Bad { text: "[1,2}", line: 1, says: "this bracket does not fit the one that was opened" },
        Bad { text: "{\"a\": hello}", line: 1, says: "'hello' is no value; texts need double quotes" }, Bad { text: "{a: 1}", line: 1, says: "a name in double quotes is needed here" },
        Bad { text: "{\"a\": 1} x", line: 1, says: "something follows after the end; is a bracket closed too early?" },
        Bad { text: "{\n\n\"a: 1}", line: 3, says: "a text has no closing quote" }, Bad { text: "{\n\"a: 1,\n\"b\": 2}", line: 2, says: "a text has no closing quote on its line" },
        Bad { text: "[1,,2]", line: 1, says: "a value is missing here" }, Bad { text: "[1e999]", line: 1, says: "this number is too large" },
        Bad { text: "{\"x\": \"\\q\"}", line: 1, says: "after \\ only ' \\ / n t r b f and u may follow; write \\\\ for a single one" },
        Bad { text: "{\"x\": \"\\ud83d\"}", line: 1, says: "\\u needs four hexadecimal digits of a letter" },
        Bad { text: "[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]", line: 1, says: "too many brackets inside each other" },
    ];
    for &x in all {
        var nodes: data::Node[>..] = [];
        var pool: u8[>..] = [];
        let root, line, wrong = data::parse(x.text, nodes, pool);
        if root != 0 || line != x.line || wrong != x.says { print("parse ", x.text, " → ", root, " line ", line, ": ", wrong); assert(false); }
    }
}

// The real file of an example, cut off after every byte and with random damage.
fn damage() {
    var text: u8[>..] = [];
    assert(host::storage_read("assets/examples/philipi.honey/parts/pump.json", text));
    var whole = 0;
    for n in text.len + 1 {
        var nodes: data::Node[>..] = [];
        var pool: u8[>..] = [];
        let root, line, _ = data::parse(text[..n], nodes, pool);
        if root > 0 { whole += 1; } else { assert(line >= 1); }
    }
    assert(whole >= 1 && whole < 4);                              // the end of the file, with and without its last line break
    var r = rng { 7 };
    var read = 0;
    for round in 20000 {
        var t: u8[>..] = [];
        t.append(text);
        for _ in 1 + r.rand_range(6) {
            let at = r.rand_range(t.len);
            t[at] = if r.rand_range(2) == 0 { r.rand_range(256) as! u8 } else { text[r.rand_range(text.len)] };
        }
        var p = kinds::Part { .. };
        if data::from_json(t, "x.json", p) { read += 1; }
        if round % 100 == 0 { data::drop_notes() { n => true }; }
    }
    print("20000 damaged files: ", read, " still readable");
    assert(read > 100 && read < 19900);
}

fn ::main() {
    assert(host::init());
    good();
    sentences();
    damage();
    print("parse: all right");
}
