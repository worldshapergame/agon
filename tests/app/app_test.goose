// tests/app/app_test.goose (WS1): the files of the shell without a window: names, seeds, trash, device.txt, texts to read.
import core from "../../src/core";       import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";       import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter";   import logic from "../../src/logic";     import ui from "../../src/ui";
import session from "../../src/session"; import player from "../../src/player";   import net from "../../src/net";
import render from "../../src/render";   import app from "../../src/app";
import std;

var a = app::App { .. };
fn named(text: const u8[:], want: const u8[:]) {
    var got: u8[..120] = "";
    app::file_name(text, got);
    if got != want { host::log(3, text); host::log(3, got); }
    assert(got == want);
    var path: u8[>..] = [];                                      // whatever comes out must be a name that can be written
    app::world_path(got, path);
    assert(host::storage_write(path, "x") && host::storage_remove(path));
}
fn names() {
    named("Dunes", "Dunes");
    named("  Red dunes. ", "Red dunes");
    named("a/b\\c:d*e?f\"g<h>i|j", "a-b-c-d-e-f-g-h-i-j");
    named("..", "World");
    named("", "World");
    named("../../secret", "-.-..-secret");
    named("CON", "CON-");
    named("nul", "nul-");
    named("Düne", "Düne");
    named("tab\there", "tab-here");
    var long: u8[>..] = [];
    for i in 0..50 { format(long, "ü"); }                        // cut, but never in the middle of a letter
    var got: u8[..120] = "";
    app::file_name(long, got);
    assert(got.len >= 70 && got.len <= 80 && got.len % 2 == 0);
}
fn first_start() {                                               // the first world is written after the start screen has opened
    assert(app::open(a) == app::Wish.NewWorld && a.name == "World 1" && app::shown(a) == app::Page.Start);
    assert(host::storage_write("worlds/World 1.agon", "1"));
    app::opened(a, true);
    app::show(a, app::Page.NewWorld);
    assert(a.field == "World 2");                                // not again the name of the one that runs behind the page
    app::back(a);
    assert(host::storage_remove("worlds/World 1.agon") && host::storage_remove("device.txt"));
}
fn worlds() {
    assert(host::storage_write("worlds/Dunes.agon", "1") && host::storage_write("worlds/dunes 2.agon", "2") && host::storage_write("worlds/note.txt", "3"));
    app::look(a);
    assert(a.worlds.len == 2);
    var name: u8[..120] = "";
    app::unique(a, "Dunes", name);     assert(name == "Dunes 3");
    app::unique(a, "Islands", name);   assert(name == "Islands");
    // Another name, never over a world that is there.
    assert(app::rename(a, "Dunes", "dunes 2") && host::storage_time("worlds/dunes 2 2.agon") != 0 && host::storage_time("worlds/Dunes.agon") == 0);
    assert(app::rename(a, "dunes 2 2", "Dunes") && !app::rename(a, "nothing", "something"));
    // Into the trash and back; two of the same name; gone after a week.
    assert(app::throw_away(a, "Dunes") && a.worlds.len == 1 && a.trash.len == 1);
    assert(host::storage_write("worlds/Dunes.agon", "again") && app::throw_away(a, "Dunes") && a.trash.len == 2);
    assert(host::storage_write("worlds/Dunes.agon", "third"));
    app::look(a);
    assert(app::bring_back(a, a.trash[0].name) && a.trash.len == 1 && a.worlds.len == 3);
    var old: u8[>..] = [];
    format(old, "worlds/trash/", host::clock() / app::DAY - 8, " Old.agon");
    var young: u8[>..] = [];
    format(young, "worlds/trash/", host::clock() / app::DAY - 7, " Young.agon");
    assert(host::storage_write(old, "x") && host::storage_write(young, "x") && host::storage_write("worlds/trash/what is this.agon", "x"));
    app::look(a);
    app::empty_trash(a);
    assert(host::storage_time(old) == 0 && host::storage_time(young) != 0 && host::storage_time("worlds/trash/what is this.agon") != 0);
    assert(a.trash.len == 3);
}
fn seeds() {
    assert(app::seed_of("123") == 123 && app::seed_of(" 7 ") == 7 && app::seed_of("dunes") == app::seed_of("dunes "));
    assert(app::seed_of("dunes") != app::seed_of("Dunes") && app::seed_of("-1") != app::seed_of("1") && app::any_seed() < 1000000);
}
fn device() {
    app::chip(a, "Chip 1; driver 2");
    app::read_device(a);
    assert(app::untested(a) && !a.device.checked);
    app::tested(a, true);
    a.device.world = "Dunes";
    a.device.width = 1000;
    a.device.height = 700;
    a.device.checked = true;
    app::keep_device(a);
    a.device.checked = false;
    app::read_device(a);
    assert(!app::untested(a) && a.device.exact && a.device.checked && a.device.world == "Dunes" && a.device.width == 1000 && a.device.height == 700);
    for by in ["yes", "0.0.1", ""] {                             // checked by another version of Agon: the start page offers it again, the rest stays
        var text: u8[>..] = [];
        format(text, "driver Chip 1; driver 2\nexact yes\nchecked ", by, "\nworld Dunes\nwindow 1000 700\n");
        assert(host::storage_write("device.txt", text));
        app::read_device(a);
        assert(!app::untested(a) && !a.device.checked && a.device.world == "Dunes");
    }
    app::chip(a, "Chip 1; driver 3");                            // another driver: what was measured does not count any more
    app::read_device(a);
    assert(app::untested(a) && a.device.world == "Dunes" && a.device.width == 1000);
    for text in ["", "\n\n\n", "window\nwindow x y\nwindow -5 99999999999999\nworld\nexact\n", "driver", "world ", "\0\0\0", "window 5"] {
        assert(host::storage_write("device.txt", text));         // damaged: the values of a first start
        app::read_device(a);
        assert(a.device.width == 0 && a.device.world.len == 0 && app::untested(a));
    }
}
fn reading() {
    var text: u8[>..] = "# Title\nOne line\nand the next.\n\n- a\n- b\n  goes on\n\n```\ncode\nstays\n```\n| a | b |\n| c | d |\nend";
    app::join_lines(text);
    assert(text[..] == "# Title\nOne line and the next.\n\n- a\n- b   goes on\n\n```\ncode\nstays\n```\n| a | b |\n| c | d |\nend");
    var lines: app::Line[>..] = [];
    for wide in 1..60 {                                          // nothing is lost except the spaces at the breaks, and no line is too long
        app::break_lines(text, wide, lines);
        var at = 0;
        for l in lines {
            assert(l.from >= at && l.from - at <= 1 && l.to >= l.from && l.to - l.from <= wide + 1);
            at = l.to;
        }
        assert(at == text.len);
    }
    app::break_lines("", 10, lines);
    assert(lines.len == 0);
    app::break_lines("ääääää", 4, lines);
    assert(lines.len == 2 && lines[0].to == 8);
}
fn ::main() {
    names();
    first_start();
    worlds();
    seeds();
    device();
    reading();
}
