// src/app/app.goose (WS1): everything around the world: start screen, world list, settings, About, Check this phone.
// Contract: docs/ARCHITECTURE.md §10.6. Content of the pages: docs/UI_SPEC.md §11.
import core;
import host;
import data;
import net;
import ui;
import render;
namespace app;

root struct App {                                                // private
    page: i32 = 0,
    checking: bool = true,                                       // until there is a start screen, Agon begins with Check this phone
}
enum Wish { Stay, OpenWorld, NewWorld, CloseWorld, Quit }

fn open(a: App&) -> Wish { return Wish.Stay; }                   // start screen or last world
fn events(a: App&, events: const host::Event[:]) -> Wish { return Wish.Stay; }        // back, focus, links and files
fn frame(a: App&, u: ui::Ui&, d: data::Store&, picture: const render::Stats&, link: const net::Status&) -> Wish { return Wish.Stay; }
fn wants_check(a: const App&) -> bool { return a.checking; }     // the page Check this phone: src/main/check.goose shows it
fn leave_check(a: App&) -> Wish { a.checking = false; return Wish.Quit; }             // later: back to About
fn world_file(a: const App&, out: u8[>..]&) { }                  // the file to open for OpenWorld
fn tell(a: App&, text: const u8[:]) { }                          // a short line at the top: messages, refused actions
