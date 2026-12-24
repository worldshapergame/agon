// src/mods/pages.goose (WS2): what the player sees: the pages Mods, Packs and Make, the page of one mod with its settings, conflicts, load order,
// the bin; and three that come by themselves: a file from others, a question before a change, and the start after a crash.
// For players: docs/MODDING.md §15 to §18. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.8.
//
// A page is a flat list of rows. It is made again only when something changed, and only the rows on the screen are drawn: so an open page costs
// the same with 5 mods and with 500, and every page can be scrolled. What a row does is one line in perform(). Everything it calls lies in the
// other files of this package, so the tests, and later other pages, can do the same without a finger.
import std;
import core;
import data;
import host;
import session;
import ui;
import .library;
import .order;
import .packs;
import .search;
import .code;
import .hooks;
import .live;
import .today;
import .turns;
import .bridge;
import .together;
import .mods;
namespace mods;

let LINE: f32 = 56.0;                                             // points: the height of a row (docs/UI_SPEC.md §11)
let REFRESH: f64 = 1000.0;                                        // milliseconds: costs and the like are looked at again this often
let SLOW: f64 = 1.0;                                              // milliseconds: a mod that costs more gets a mark (docs/MODDING.md §19)

enum View { Mods, Filter, Mod, Share, AddTo, Order, Conflicts, Packs, Pack, Make, Bin }
enum Look { Label, Button, Toggle, Slider, Field }
enum Act {
    Nothing, Go, Back, Typed, NextSort, Word, KeepSearch, UseChip, DropChip, Switch, OpenMod, Select, SelectMany, Import,
    ManyOn, ManyOff, ManyLabel, ManyShare, ManyDelete, ShareMod, ShareNow, CopyMod, AddLabel, DropLabel, PutInto, UseVersion, DeleteMod, Setting, Choose, Restart,
    OpenPack, UsePack, NewPack, PastePack, SharePack, SharePackText, DeletePack, TakeOut, Update, UndoUpdate, Pick, Earlier, Later, SortForMe,
    Prefer, PreferOriginal, PreferLater, BringBack, NewMod, Yes, No, Take, TakeAndUse, AfterStart, VisitYes, VisitNo, VisitOver, Trust, TrustNoMore, KeepMod, WorldPack,
}
struct Widget {
    look: Look = Look.Label, act: Act = Act.Nothing, to: View = View.Mods, text: u8[..240] = "", arg: u8[..160] = "", n: i64 = 0,
    on: bool = false, value: f32 = 0.0, lo: f32 = 0.0, hi: f32 = 1.0,
}
struct Draft { key: u8[..96] = "", text: u8[..120] = "" }         // what stands in a field while the page is open
struct Id { id: u8[..48] = "" }
struct Sentence { text: u8[..240] = "" }
struct Waiting { id: u8[..48] = "", name: u8[..32] = "", value: u8[..120] = "", since: f64 = 0.0 }     // a slider that still moves

struct Step { view: View = View.Mods, id: u8[..48] = "", file: u8[..64] = "" }                            // a page, and which mod or pack it shows
var view = View.Mods;             var way: Step[>..] = [];        // where Back leads
var widgets: Widget[>..] = [];    var foot = 0;                   // the last `foot` of them stand at the bottom, under the thumb
var stale = true;                 var made_at: f64 = 0.0;         var made_for: u32 = 0;          var made_tight = false;
var drafts: Draft[>..] = [];
var words_typed: u8[..120] = "";  var sort_by = Sort.Name;
var open_mod: u8[..48] = "";      var open_file: u8[..64] = "";   var open_pack_now = Pack { .. };
var notice: u8[..240] = "";                                       // what the last tap did, or why it did not
var selecting = false;            var selected: Id[>..] = [];
var picked: i64 = -1;                                             // the entry that is moved on the page of the load order
var question = Act.Nothing;       var asked: Id[>..] = [];        var asked_text: Sentence[>..] = [];   var question_yes: u8[..40] = "";
var waiting = Waiting { .. };
var after_crash = true;                                           // the page after a crash was not answered yet
var picking = false;                                              // the next file that arrives was picked on a page of ours
var given_name: u8[..80] = "";                                    // of the file that is looked at
var page_at = core::Rect { .. };                                  // where our page stands in this frame, nothing when none is open
var closing = false;                                              // the cross of the first page was used: the page Mods closes

// ── words ───────────────────────────────────────────────────────────────────────────────

// Every text of these pages is an item of text/ with this name, so translations and mods can change it; the English one stands here.
// scripts/check_moddable.py collects them.
fn t(all: Reach&, key: const u8[:], english: const u8[:]) -> u8[>..] {
    let full = str("mods.", key);
    let own = ui::tr(all.u, full);
    return if own.len == 0 || own == full { str(english) } else { str(own) };
}
fn with(text: const u8[:], a: const u8[:], b: const u8[:] = "", c: const u8[:] = "") -> u8[>..] {      // {1}, {2}, {3}: other languages put them elsewhere
    var out: u8[>..] = [];
    var i = 0;
    while i < text.len {
        if text[i] == 123 && i + 2 < text.len && text[i + 2] == 125 && text[i + 1] >= '1' && text[i + 1] <= '3' {
            out.append(if text[i + 1] == '1' { a } else if text[i + 1] == '2' { b } else { c });
            i += 3;
        } else { out.push(text[i]); i += 1; }
    }
    return out;
}
fn plain(name: const u8[:]) -> u8[>..] { var out: u8[>..] = []; for c in name { out.push(if c == '_' { ' ' } else { c }); } return out; }           // boil_start → boil start
fn megabytes(bytes: i64) -> u8[>..] {
    if bytes < 100000 { return str(max(bytes / 1000, 1), " KB"); }
    return str(bytes / 1000000, ".", bytes / 100000 % 10, " MB");
}
fn hundredths(v: f64) -> u8[>..] { let n = (max(v, 0.0) * 100.0 + 0.5) as! i64; return str(n / 100, ".", n / 10 % 10, n % 10); }
fn data_text(n: i32) -> const u8[:] { return data::text_of(paper(), n); }

// ── rows ────────────────────────────────────────────────────────────────────────────────

let WIDE = 90;                                                    // letters in one row: it holds three lines, and a narrow phone has room for 34 letters in each
fn say_text(text: const u8[:]) {                                  // long texts take several rows
    var rest = trim(text);
    while rest.len > 0 {
        var end = min(rest.len, WIDE);
        if end < rest.len { while end > 0 && rest[end] != ' ' { end -= 1; } if end == 0 { end = WIDE; } while end > 0 && rest[end] & 0xc0 == 0x80 { end -= 1; } }
        var w = Widget { .. };
        data::say(w.text, rest[..end]);
        widgets.push(w);
        rest = trim(rest[end..]);
    }
}
fn put_button(act: Act, text: const u8[:], arg: const u8[:] = "", n: i64 = 0) {
    var w = Widget { look: Look.Button, act: act, n: n };
    data::say(w.text, text);
    data::say(w.arg, arg);
    widgets.push(w);
}
fn put_way(to: View, text: const u8[:]) { var w = Widget { look: Look.Button, act: Act.Go, to: to }; data::say(w.text, text); widgets.push(w); }
fn put_toggle(act: Act, text: const u8[:], on: bool, arg: const u8[:] = "") {
    var w = Widget { look: Look.Toggle, act: act, on: on };
    data::say(w.text, text);
    data::say(w.arg, arg);
    widgets.push(w);
}
fn put_field(act: Act, text: const u8[:], key: const u8[:], start: const u8[:] = "") {
    var w = Widget { look: Look.Field, act: act };
    data::say(w.text, text);
    data::say(w.arg, key);
    widgets.push(w);
    for &d in drafts { if d.key == key { return; } }
    var d = Draft { .. };
    data::say(d.key, key);
    data::say(d.text, start);
    drafts.push(d);
}
fn typed(key: const u8[:]) -> const u8[:] { for &d in drafts { if d.key == key { return trim(d.text); } } return ""; }
fn forget_typed() { drafts.clear(); }
fn end_of_list(at: i64) { foot = widgets.len - at; }              // what was put since then stands at the bottom

let BESIDE: f32 = 236.0;                                          // width of the lower buttons, where they stand at the side
fn is_low() -> bool { let s = host::screen(); return s.w > s.h && s.h < 600.0; }      // a phone held sideways: few rows, but much room beside them
fn is_tight() -> bool { return is_low() && host::safe_insets().w > host::screen().h * 0.3; }      // and with Android's keyboard over the lower half: only what is searched and found
fn sheet() -> core::Rect {                                        // like the pages of `app`: at the bottom, in a wide window at the right edge
    let s = host::screen();
    let i = host::safe_insets();
    let wide = s.w > s.h;
    let room_w = s.w - i.x - i.z - 24.0;
    let room_h = s.h - i.w - (if is_tight() { 16.0 } else { i.y + 24.0 });      // tight: up to the edge, no camera is there when it is held sideways
    let w = min(room_w, if is_low() { room_w } else if wide { 420.0 } else { 560.0 });
    let h = min(room_h, if wide { room_h } else { max(s.h * 0.8, 360.0) });
    return core::Rect { x: i.x + 12.0 + (room_w - w) * (if wide { 1.0 } else { 0.5 }), y: s.h - i.w - 12.0 - h, w: w, h: h };
}
fn draw(all: Reach&, title: const u8[:]) {
    let r = sheet();
    page_at = r;
    // The lower buttons stand under the list, or beside it on a phone held sideways, so that the list has the whole height. Those that do not fit
    // (Android's keyboard is open, for example) are the last rows of the list.
    let side = is_low() && foot > 0 && r.w > 2.0 * BESIDE;
    let fit = clamp(((if side { r.h + 8.0 } else { r.h - 220.0 }) / LINE) as! i64, min(foot as i64, 1), foot as i64);
    let low: f32 = if side { fit * LINE - 8.0 } else if fit > 0 { fit * LINE + 12.0 } else { 0.0 };
    let above = widgets.len - foot;                               // the rows before them
    let rows = widgets.len - fit;
    var hit: i64 = -1;
    if ui::card(all.u, core::Rect { x: r.x, y: r.y, w: if side { r.w - BESIDE - 8.0 } else { r.w }, h: if side || fit == 0 { r.h } else { r.h - low - 8.0 } }, title) {
        if rows > 0 {
            let first, last = ui::list(all.u, title, rows as! i32, LINE);
            for i in max(first as i64, 0)..min(last as i64 + 1, rows) { let at = if i < above { i } else { i + fit };  if draw_row(all, widgets[at]) { hit = at; } }
        }
        ui::card_end(all.u);
    } else {                                                      // once, when its cross was used
        closing = !one_back(all);
        return;
    }
    if fit > 0 && ui::card(all.u, core::Rect { x: if side { r.x + r.w - BESIDE } else { r.x }, y: r.y + r.h - low, w: if side { BESIDE } else { r.w }, h: low }, "") {
        for i in above..above + fit { if draw_row(all, widgets[i]) { hit = i; } }
        ui::card_end(all.u);
    }
    if hit < 0 { return; }
    let w = widgets[hit];
    if w.act != Act.Typed && w.act != Act.Setting { notice.clear(); }
    stale = true;
    perform(all, w);
}
// The cross, Back and Esc: they do what the page offers for it, or go one page back. false: this was the first page, there is nothing behind it.
fn one_back(all: Reach&) -> bool {
    var at: i64 = -1;
    for i in widgets.len {
        let w .= widgets[i];
        if match w.act { Back => true, No => true, VisitNo => true, VisitOver => true, WorldPack => w.n == 0, _ => false } { at = i; }
    }
    stale = true;
    if at >= 0 { let w = widgets[at]; notice.clear(); perform(all, w); return true; }
    if somebody_asks() { return true; }                           // after a crash only an answer helps
    if view == View.Mods { return false; }
    go_back_one();
    return true;
}
fn draw_row(all: Reach&, w: Widget&) -> bool {                    // true: the player used it
    match w.look {
        Label => { ui::label(all.u, w.text); return false; },
        Button => { return ui::button(all.u, w.text); },
        Toggle => { return ui::toggle(all.u, w.text, w.on); },
        Slider => { return ui::slider(all.u, w.text, w.value, w.lo, w.hi); },
        Field => { for &d in drafts { if d.key == w.arg { return ui::field(all.u, w.text, d.text); } } return false; },
    }
}

// ── every frame ─────────────────────────────────────────────────────────────────────────

fn pages_frame(all: Reach&) {                                     // while the page Mods of the quick menu is open
    if somebody_asks() { return; }                                // that page comes first, see come_by_themselves()
    make_rows(all);
    draw(all, title_of(all));
}
fn make_rows(all: Reach&) {
    let now = host::now_ms();
    if !stale && made_for == changes && made_tight == is_tight() && now - made_at < REFRESH { return; }
    stale = false;
    made_tight = is_tight();
    made_at = now;
    made_for = changes;
    widgets.clear();
    foot = 0;
    say_text(notice);
    if question != Act.Nothing { rows_question(all); return; }
    match view {
        Mods => rows_mods(all), Filter => rows_filter(all), Mod => rows_mod(all), Share => rows_share(all), AddTo => rows_add_to(all), Order => rows_order(all),
        Conflicts => rows_conflicts(all), Packs => rows_packs(all), Pack => rows_pack(all), Make => rows_make(all), Bin => rows_bin(all),
    }
}
fn title_of(all: Reach&) -> u8[>..] {
    if question != Act.Nothing { return t(all, "sure", "One moment"); }
    return match view {
        Mods => t(all, "mods", "Mods"), Filter => t(all, "filter", "Show only"), Mod => str(name_of(open_mod)), Share => t(all, "share", "Share"), AddTo => t(all, "add_to", "Add to a pack"),
        Order => t(all, "order", "Load order"), Conflicts => t(all, "conflicts", "Conflicts and mistakes"), Packs => t(all, "packs", "Packs"), Pack => str(open_pack_now.name),
        Make => t(all, "make", "Make"), Bin => t(all, "bin", "Bin"),
    };
}
fn go(to: View) {
    if to == View.Mods || to == View.Packs || to == View.Make { way.clear(); } else { way.push(Step { view: view, id: open_mod, file: open_file }); }
    view = to;
    picked = -1;
    forget_typed();
}
recursive fn go_back_one() {
    var last = Step { .. };
    if way.len > 0 { last = way.pop(); }
    view = last.view;
    open_mod = last.id;
    if view == View.Pack { read_shown_pack(last.file); }
    picked = -1;
    forget_typed();
    if view == View.Mod && shown_mod(open_mod) < 0 { go_back_one(); }               // it was deleted meanwhile
    if view == View.Pack && host::storage_time(pack_path(open_file)) == 0 { go_back_one(); }
}

// Called in every frame, also while no page is open: files from others, the start after a crash, a slider that came to rest.
fn come_by_themselves(all: Reach&) {
    if waiting.id.len > 0 && host::now_ms() - waiting.since > 250.0 { settle(); }
    for &e in all.lists.events { match e { File f => { file_came(f.text); }, _ => {}, } }
    if !somebody_asks() { return; }
    widgets.clear();
    foot = 0;
    stale = true;
    say_text(notice);
    if held && after_crash { rows_after_crash(all); draw(all, t(all, "crash", "The last start did not work")); return; }
    if visit_asks() { rows_visit(all); draw(all, t(all, "visit", "Mods of this world")); return; }
    rows_offered(all);
    draw(all, t(all, "import", "Mods from others"));
}
fn somebody_asks() -> bool { return (held && after_crash) || visit_asks() || offered.len > 0 || offered_pack.len > 0 || offered_wrong.len > 0; }
fn file_came(text: u32) {
    var path: u8[>..] = [];
    host::event_text(text, path);
    let mine = picking || path[..].ends_with(".agonmod") || path[..].ends_with(".agonpack");        // worlds are opened by app
    picking = false;
    if !mine { return; }
    look_into(path);
    given_name.clear();
    data::say(given_name, path[data::last_slash(path)..]);
}

// ── questions before a change ───────────────────────────────────────────────────────────

fn note_question(text: const u8[:]) { var s = Sentence { .. }; data::say(s.text, text); asked_text.push(s); }
fn is_asked(id: const u8[:]) -> bool { for &a in asked { if a.id == id { return true; } } return false; }
fn begin_question(ids: const Id[:]) { asked.clear(); asked.append(ids); asked_text.clear(); }
fn warn(all: Reach&, m: const Installed&) {                       // docs/MODDING.md §18
    if m.patches { note_question(with(t(all, "warn_engine", "{1} changes the engine. Only turn this on if you trust {2}."), m.name, m.author)); }
    if m.shaders { note_question(with(t(all, "warn_shaders", "{1} uses its own graphics code."), m.name)); }
}
fn ask_on(all: Reach&, ids: const Id[:]) {
    begin_question(ids);
    var more: Want[>..] = [];
    var seen: Id[>..] = [];
    for &a in ids {
        let at = shown_mod(a.id);
        if at < 0 { continue; }
        warn(all, installed[at]);
        wants(at, more);
        for &w in more {
            var known = is_asked(w.id);
            for &s in seen { if s.id == w.id { known = true; } }
            if known { continue; }
            seen.push(Id { id: w.id });
            if w.at < 0 { note_question(with(t(all, "needs_missing", "{1} needs {2}, which is not on this device. It cannot run without it."), installed[at].name, w.id)); continue; }
            note_question(with(t(all, "needs_too", "{1} needs {2}: it is turned on too."), installed[at].name, installed[w.at].name));
            warn(all, installed[w.at]);
        }
    }
    if asked_text.len == 0 { do_on(all); return; }
    question = Act.ManyOn;
    question_yes.clear();
    data::say(question_yes, t(all, "turn_on", "Turn on"));
}
fn do_on(all: Reach&) { for &a in asked { let at = shown_mod(a.id); if at >= 0 { turn_on(at); } } }
fn ask_off(all: Reach&, ids: const Id[:]) {
    begin_question(ids);
    var more: Want[>..] = [];
    for &a in ids {
        needed_by(a.id, more);
        for &w in more { if !is_asked(w.id) { note_question(with(t(all, "needed_by", "{1} needs {2} and will stop."), name_of(w.id), name_of(a.id))); } }
    }
    if asked_text.len == 0 { do_off(); return; }
    question = Act.ManyOff;
    question_yes.clear();
    data::say(question_yes, t(all, "turn_off", "Turn off"));
}
fn do_off() { for &a in asked { turn_off(a.id); } }
fn ask_delete(all: Reach&, ids: const Id[:]) {
    begin_question(ids);
    var used_in: Listed[>..] = [];
    for &a in ids {
        let at = shown_mod(a.id);
        if at < 0 { continue; }
        if installed[at].place == Place.Example { note_question(with(t(all, "delete_example", "{1} comes with the game and stays."), installed[at].name)); continue; }
        note_question(with(t(all, "delete", "Delete {1}? It stays in the bin for 7 days."), installed[at].name));
        packs_with(installed[at], used_in);
        for &p in used_in { note_question(with(t(all, "delete_used", "The pack {1} uses it."), p.name)); }
    }
    question = Act.ManyDelete;
    question_yes.clear();
    data::say(question_yes, t(all, "delete_yes", "Delete"));
}
fn do_delete(all: Reach&) {
    for &a in asked {
        let at = shown_mod(a.id);
        if at < 0 || installed[at].place == Place.Example { continue; }
        turn_off(a.id);                                           // its settings stay in the pack, in case it comes back
        if !throw_away(at) { tell_text(with(t(all, "delete_failed", "{1} could not be deleted."), a.id)); }
    }
    arrange();
    changes += 1;
    selected.clear();
    selecting = false;
    if view == View.Mod && shown_mod(open_mod) < 0 { go_back_one(); }
}
fn rows_question(all: Reach&) {
    for &s in asked_text { say_text(s.text); }
    let at = widgets.len;
    put_button(Act.Yes, question_yes);
    put_button(Act.No, t(all, "not_now", "Not now"));
    end_of_list(at);
}
fn answer(all: Reach&, yes: bool) {
    let what = question;
    question = Act.Nothing;
    if !yes { return; }
    if what == Act.ManyOn { do_on(all); }
    if what == Act.ManyOff { do_off(); }
    if what == Act.ManyDelete { do_delete(all); }
    if what == Act.DeletePack { if delete_pack(open_file) { go(View.Packs); } }
}
fn tell_text(text: const u8[:]) { if notice.len > 0 { data::say(notice, " "); } data::say(notice, text); }

// ── Mods ────────────────────────────────────────────────────────────────────────────────

fn shown_version(v: const u8[:]) -> u8[..18] { var out: u8[..18] = ""; if v != "0.0.0" { format(out, " ", v); } return out; }   // a mod without a version shows none
fn shown_mod(id: const u8[:]) -> i32 {                            // the version that the active pack uses, else the newest
    let e = entry_of(active, id);
    let at = find_mod(id, if e >= 0 { active.entries[e].hash[..] } else { "" });
    return if at >= 0 { at } else { find_mod(id, "") };
}
fn one_line(m: const Installed&) -> u8[>..] {                     // Honey 1.0.0 · Philipi · matter food
    var out: u8[>..] = [];
    format(out, m.name, shown_version(m.version), " · ", m.author);
    var n = 0;
    each_word(author_tags(m)) { w => if n < 3 { format(out, if n == 0 { " · " } else { " " }, w); } n += 1; };
    return out;
}
// Only mod.c knows it: it says mods_attached(true) after a unit began, and the unit names its mods. Everything else is a hope, and no page may show it as more.
fn runs_code(id: const u8[:]) -> bool {
    if !unit_runs || fault_of(id) >= 0 { return false; }
    for &c in coded { if c.id == id { return true; } }
    return false;
}
fn is_coming() -> bool { return is_compiling() || on_its_way || unit_ready && runner_there; }
// Why this device runs no new code of mods, whatever the mods are; nothing: it can.
fn no_code_because(all: Reach&) -> u8[>..] {
    if unit_ready && !runner_there { return t(all, "no_runner", "this version of Agon has no part that runs it"); }
    for &s in said { if s.error && s.id.len == 0 { return str(s.text); } }
    return str();
}
// A sentence for a mod that is on and has code that does not run now; nothing: it runs.
fn idle_code(all: Reach&, m: const Installed&) -> u8[>..] {
    if !m.code || !is_on(m.id) || runs_code(m.id) { return str(); }
    if fault_of(m.id) >= 0 || trouble_of(m.id).len > 0 { return t(all, "idle", "Its code does not run."); }
    if is_coming() { return t(all, "compiling", "Its code is being made ready and does not run yet."); }
    let why = no_code_because(all);
    return if why.len > 0 { with(t(all, "idle_because", "Its code does not run: {1}"), why) } else { t(all, "idle", "Its code does not run.") };
}
// The same for its shader hooks. That nothing calls a hook yet is told by today_sentence().
fn idle_graphics(all: Reach&, m: const Installed&) -> u8[>..] {
    if !m.shaders || !is_on(m.id) || trouble_of(m.id).len > 0 { return str(); }
    var why = no_code_because(all);
    if chip_refused { why = t(all, "chip_refused", "the graphics chip does not take it"); }
    if why.len > 0 { return with(t(all, "idle_graphics", "Its graphics code does not run: {1}"), why); }
    return if hook_work != HookWork.Nothing || hook_wanted != hook_answered { t(all, "graphics_coming", "Its graphics code is being made ready.") } else { str() };
}

// What is wrong with a mod now, in one sentence; "": nothing.
fn wrong_with(all: Reach&, m: const Installed&) -> u8[>..] {
    let f = fault_of(m.id);
    if f >= 0 && is_on(m.id) { return with(t(all, "stopped", "It was stopped: {1}"), str(faults[f].file, if faults[f].line > 0 { str(" line ", faults[f].line, ": ") } else { str() }, faults[f].text)); }
    if trouble_of(m.id).len > 0 { return str(trouble_of(m.id)); }
    if m.problem.len > 0 { return str(m.problem); }
    for &s in said { if s.error && s.id == m.id { return with(t(all, "mistake", "A mistake: {1}"), str(s.file, if s.line > 0 { str(" line ", s.line, ": ") } else { str(": ") }, s.text)); } }
    for &p in data::problems(all.d) { if data::source(all.d, p.source).id == m.id { return with(t(all, "mistake", "A mistake: {1}"), str(place_of(p), p.text)); } }
    if cost_of(m.id) > SLOW { return with(t(all, "slow", "It is slow: {1} ms"), hundredths(cost_of(m.id))); }
    return str();
}
fn sort_name(all: Reach&, s: Sort) -> u8[>..] {
    return match s {
        Name => t(all, "by_name", "name"), Changed => t(all, "by_changed", "last changed"), Used => t(all, "by_used", "last used"), Author => t(all, "by_author", "author"),
        Size => t(all, "by_size", "size"), Cost => t(all, "by_cost", "cost"), Order => t(all, "by_order", "load order"),
    };
}
fn sort_after(s: Sort) -> Sort {
    return match s {
        Name => Sort.Changed, Changed => Sort.Used, Used => Sort.Author, Author => Sort.Size, Size => Sort.Cost, Cost => Sort.Order, Order => Sort.Name,
    };
}
fn count_wrong(all: Reach&) -> i64 {
    var n = data::conflicts(all.d).len + troubles.len + faults.len;
    for &p in data::problems(all.d) { if p.source > 0 { n += 1; } }                    // those of the game itself stand in the log
    for &s in said { if s.error { n += 1; } }
    return n;
}
fn rows_mods(all: Reach&) {
    var found: i32[>..] = [];
    find_mods(all.d, words_typed, sort_by, found);
    put_field(Act.Typed, t(all, "search", "Search"), "search", words_typed);
    if selecting {
        say_text(with(t(all, "selected", "{1} selected"), str(selected.len)));
        if selected.len > 0 {
            put_way(View.AddTo, t(all, "add_to", "Add to a pack"));
            put_field(Act.Typed, t(all, "label", "New label"), "label");
            put_button(Act.ManyLabel, t(all, "many_label", "Give them this label"));
            put_button(Act.ManyShare, t(all, "many_share", "Share as files"));
            put_button(Act.ManyDelete, t(all, "many_delete", "Delete them"));
        }
    } else if !made_tight {                                       // the first mod that was found stands right under the search then
        put_way(View.Filter, t(all, "filter", "Show only"));
        put_button(Act.NextSort, with(t(all, "sort", "Sort: {1}"), sort_name(all, sort_by)));
        let wrong = count_wrong(all);
        if wrong > 0 { put_way(View.Conflicts, with(t(all, "wrong", "Conflicts and mistakes: {1}"), str(wrong))); }
        let why = no_code_because(all);
        if words_typed.len == 0 { say_seen(all); }                 // who searches wants to see what was found, also above the keyboard of a phone
        if why.len > 0 && unit_runs { say_text(with(t(all, "some_code", "Not all code of mods runs now: {1}"), why)); }
        if why.len > 0 && !unit_runs { say_text(with(t(all, "no_code", "No code of mods runs now: {1}"), why)); }
    }
    if found.len == 0 && words_typed.len > 0 { say_text(t(all, "none_found", "No mod here fits these words.")); }
    if found.len == 0 && words_typed.len == 0 { say_text(t(all, "none", "There are no mods here yet. Open one that somebody gave you, or make your own.")); }
    for at in found {
        let m .= installed[at];
        if selecting { put_toggle(Act.Select, one_line(m), is_selected(m.id), m.id); continue; }
        put_toggle(Act.Switch, one_line(m), is_on(m.id), m.id);
        say_text(idle_code(all, m));
        say_text(idle_graphics(all, m));
        say_text(today_sentence(all, at));
        let wrong = wrong_with(all, m);
        let text: u8[>..] = if wrong.len > 0 { str(m.name, ": ", wrong) } else { with(t(all, "more", "More about {1}"), m.name) };
        put_button(Act.OpenMod, text, m.id);
    }
    if !selecting && found.len > 1 { put_button(Act.SelectMany, t(all, "select", "Select several")); }
    let at = widgets.len;
    if selecting {
        put_button(Act.ManyOn, t(all, "turn_on", "Turn on"));
        put_button(Act.ManyOff, t(all, "turn_off", "Turn off"));
        put_button(Act.SelectMany, t(all, "done", "Done"));
    } else {
        put_way(View.Packs, with(t(all, "pack_now", "Pack: {1}"), active.name));
        put_way(View.Make, t(all, "make_new", "Make a mod"));
        put_button(Act.Import, t(all, "open_file", "Open a file"));
    }
    end_of_list(at);
}
fn is_selected(id: const u8[:]) -> bool { for &s in selected { if s.id == id { return true; } } return false; }

struct ChipText { word: u8[..16], key: u8[..16], english: u8[..32] }
let CHIPS: ChipText[] = [                                         // docs/MODDING.md §16
    ChipText { word: "is:on", key: "is_on", english: "On" }, ChipText { word: "is:off", key: "is_off", english: "Off" }, ChipText { word: "is:update", key: "is_update", english: "Newer version here" },
    ChipText { word: "is:conflict", key: "is_conflict", english: "In a conflict" }, ChipText { word: "is:error", key: "is_error", english: "Cannot run" }, ChipText { word: "is:mine", key: "is_mine", english: "Made by me" },
    ChipText { word: "is:new", key: "is_new", english: "New" }, ChipText { word: "is:unused", key: "is_unused", english: "In no pack" }, ChipText { word: "has:code", key: "has_code", english: "With code" },
    ChipText { word: "has:materials", key: "has_materials", english: "With materials" }, ChipText { word: "has:parts", key: "has_parts", english: "With parts" }, ChipText { word: "has:tools", key: "has_tools", english: "With tools" },
];
fn rows_filter(all: Reach&) {
    say_text(with(t(all, "fits", "{1} mods fit"), str(count_mods(all.d, words_typed))));
    for &c in book.chips { put_button(Act.UseChip, c.name, c.words); }
    for &c in CHIPS {
        let n = count_mods(all.d, c.word);
        if n > 0 || has_word(words_typed, c.word) { put_toggle(Act.Word, str(t(all, c.key, c.english), " (", n, ")"), has_word(words_typed, c.word), c.word); }
    }
    var tags: TagCount[>..] = [];
    top_tags(tags, 12);
    for &x in tags { let word = str("tag:", x.tag); put_toggle(Act.Word, str(x.tag, " (", x.mods, ")"), has_word(words_typed, word), word); }
    if words_typed.len > 0 {
        put_field(Act.Typed, t(all, "keep_name", "Name for this search"), "chip");
        put_button(Act.KeepSearch, t(all, "keep_search", "Keep this search"));
    }
    for &c in book.chips { put_button(Act.DropChip, with(t(all, "drop_search", "Forget the search {1}"), c.name), c.name); }
    let at = widgets.len;
    put_button(Act.Back, t(all, "show", "Show them"));
    if words_typed.len > 0 { put_button(Act.UseChip, t(all, "show_all", "Show all")); }
    end_of_list(at);
}
fn turn_word(word: const u8[:]) {                                 // in the search field: there or not
    let was = words_typed;
    var had = false;
    words_typed.clear();
    each_word(was) { w => if w == word { had = true; } else { data::say(words_typed, if words_typed.len > 0 { " " } else { "" }, w); } };
    if !had { data::say(words_typed, if words_typed.len > 0 { " " } else { "" }, word); }
}

// ── the page of one mod ─────────────────────────────────────────────────────────────────

fn brings(all: Reach&, m: const Installed&) -> u8[>..] {          // materials, parts, code
    var out: u8[>..] = [];
    each_word(tags_of(m)) { w => if w.starts_with("has:") { format(out, if out.len > 0 { ", " } else { "" }, t(all, str("brings_", w[4..]), w[4..])); } };
    return out;
}
fn rows_mod(all: Reach&) {
    let at = shown_mod(open_mod);
    if at < 0 { say_text(t(all, "gone", "This mod is not on this device any more.")); let end = widgets.len; put_button(Act.Back, t(all, "back", "Back")); end_of_list(end); return; }
    let m .= installed[at];
    if m.version == "0.0.0" { say_text(with(t(all, "made_by", "by {1}"), m.author)); } else { say_text(with(t(all, "by", "{1} by {2}"), m.version, m.author)); }
    if text_in(m, "based_on").len > 0 { say_text(with(t(all, "based_on", "Made from {1}"), text_in(m, "based_on"))); }
    say_text(text_in(m, "about"));
    put_toggle(Act.Switch, t(all, "on", "On"), is_on(m.id), m.id);
    say_text(wrong_with(all, m));
    say_text(idle_code(all, m));
    say_text(idle_graphics(all, m));
    say_text(today_sentence(all, at));
    if m.code && is_on(m.id) && runs_code(m.id) {
        var old = false;
        for &s in said { if s.error && s.id == m.id { old = true; } }
        if old { say_text(t(all, "old_code", "It goes on with its last code that had no mistake.")); }
        if is_compiling() { say_text(t(all, "new_code", "Its new code is being made ready.")); }
    }
    if m.patches { say_text(with(t(all, "warn_engine", "{1} changes the engine. Only turn this on if you trust {2}."), m.name, m.author)); }
    if m.shaders { say_text(with(t(all, "warn_shaders", "{1} uses its own graphics code."), m.name)); }
    data::each(paper(), paper_of(m, "needs")) { n =>
        let id = data::key_of(paper(), n);
        say_text(str(with(t(all, "needs", "Needs {1} {2}"), name_of(id), range_in_words(data_text(n))), " (", if find_mod(id, "") < 0 { t(all, "not_here", "not on this device") } else if is_on(id) { t(all, "is_on_now", "on") } else { t(all, "is_off_now", "off") }, ")"));
    };
    if brings(all, m).len > 0 { say_text(with(t(all, "brings", "Brings: {1}"), brings(all, m))); }
    rows_settings(all, m);
    if cost_of(m.id) > 0.0 { for &c in costs { if c.id == m.id { say_text(with(t(all, "costs", "Takes {1} ms per step of the world and {2} ms per picture"), hundredths(c.tick), hundredths(c.frame))); } } }
    say_text(with(t(all, "size", "Size: {1}"), megabytes(size_of_mod(at))));
    if m.place == Place.Own { say_text(with(t(all, "files", "Its files are in {1}. A saved file takes effect at once."), m.dir)); }
    for i in installed.len {
        if i == at || installed[i].id != m.id || installed[i].guest { continue; }
        let which: u8[>..] = if installed[i].place == Place.Own { t(all, "use_own", "Use your own version {1}") } else { t(all, "use_version", "Use version {1}") };
        put_button(Act.UseVersion, with(which, installed[i].version), m.id, i);
    }
    each_word(labels_of(m.id)) { w => put_button(Act.DropLabel, with(t(all, "drop_label", "Take the label {1} off"), w), w); };
    put_field(Act.Typed, t(all, "label", "New label"), "label");
    put_button(Act.AddLabel, t(all, "add_label", "Give it this label"));
    put_way(View.AddTo, t(all, "add_to", "Add to a pack"));
    if m.place != Place.Own { put_button(Act.CopyMod, t(all, "copy", "Make my own copy"), m.id); }
    if m.guest { put_button(Act.KeepMod, with(t(all, "visit_keep", "Keep {1} on this device"), m.name), m.id); }
    if m.place != Place.Example && !m.guest { put_button(Act.DeleteMod, with(t(all, "delete_this", "Delete {1}"), m.name), m.id); }
    let end = widgets.len;
    put_button(Act.ShareMod, t(all, "share_this", "Share it"), m.id);
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}

// Its settings, made from mod.json (docs/MODDING.md §4). They belong to the pack, so a mod has them once it is in it.
fn rows_settings(all: Reach&, m: const Installed&) {
    if data::member(paper(), m.paper, "settings") == 0 { return; }
    if entry_of(active, m.id) < 0 { say_text(t(all, "settings_later", "It has settings. Turn it on to see them.")); return; }
    for everyone in [true, false] {
        var first = true;
        data::each(paper(), paper_of(m, "settings")) { c =>
            if (data_text(data::member(paper(), c, "for")) == "everyone") == everyone {
                if first && everyone { say_text(t(all, "for_everyone", "For everyone in the world:")); }
                if first && !everyone { say_text(t(all, "for_me", "Only for you:")); }
                first = false;
                row_setting(m, c);
            }
        };
    }
    for &c in active.chosen { if c.id == m.id { put_button(Act.Restart, t(all, "restart", "All settings as at the start"), m.id); break; } }
}
fn value_now(id: const u8[:], name: const u8[:]) -> u8[>..] {     // JSON, or "": as the mod starts
    if waiting.id == id && waiting.name == name { return str(waiting.value); }
    return str(chosen_value(id, name));
}
fn unquoted(json: const u8[:]) -> u8[>..] {
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    let root, _, _ = data::parse(json, nodes, pool);
    return str(data::text_of(data::Doc { nodes: nodes, pool: pool }, root));
}
fn row_setting(m: const Installed&, c: i32) {
    let name = data::key_of(paper(), c);
    let title = if data_text(data::member(paper(), c, "name")).len > 0 { str(data_text(data::member(paper(), c, "name"))) } else { plain(name) };
    let now = value_now(m.id, name);
    let start = data::member(paper(), c, "start");
    let slider = data::member(paper(), c, "slider");
    let choices = data::member(paper(), c, "choice");
    let switch = data::member(paper(), c, "switch");
    if slider > 0 {
        let lo, hi, ok = slider_ends(slider);
        if !ok { return; }                                        // data tells about it
        var w = Widget { look: Look.Slider, act: Act.Setting, lo: lo as f32, hi: hi as f32 };
        let v, fine = parse_flt(now);
        w.value = clamp(if fine { v } else if start > 0 && papers[start].is == data::Is.Number { papers[start].number } else { lo }, lo, hi) as f32;
        data::say(w.text, title);
        data::say(w.arg, name);
        w.on = is_whole(lo) && is_whole(hi) && hi - lo >= 5.0 && (start == 0 || is_whole(papers[start].number));                  // then only whole numbers make sense
        widgets.push(w);
    } else if switch > 0 {
        put_toggle(Act.Setting, title, if now.len > 0 { now == "true" } else { papers[switch].is == data::Is.Yes || papers[start].is == data::Is.Yes }, name);
    } else if choices > 0 {
        var word = if now.len > 0 { unquoted(now) } else { str(data_text(start)) };
        var known = false;
        data::each(paper(), choices) { x => if data_text(x) == word { known = true; } };
        if !known && papers[choices].first > 0 { word.clear(); word.append(data_text(papers[choices].first)); }
        say_text(str(title, ": ", word));
        data::each(paper(), choices) { x => if data_text(x) != word { put_button(Act.Choose, str(title, ": ", data_text(x)), str(name, " ", data_text(x))); } };
    } else {                                                      // a colour, a text, a key
        let color = data::member(paper(), c, "color");
        let key = str("setting ", name);
        let text: u8[>..] = if now.len > 0 { unquoted(now) } else if start > 0 { str(data_text(start)) } else { str(data_text(color)) };
        put_field(Act.Setting, title, key, text);
    }
}
fn is_whole(v: f64) -> bool { return v == floor(v); }
fn slider_ends(slider: i32) -> f64, f64, bool {
    let lo = papers[slider].first;
    let hi = if lo > 0 { papers[lo].next } else { 0 };
    if hi == 0 || papers[lo].is != data::Is.Number || papers[hi].is != data::Is.Number || papers[lo].number >= papers[hi].number { return 0.0, 1.0, false; }
    return papers[lo].number, papers[hi].number, true;
}
// A slider calls this in every frame; the pack and the data get the value once it rests, because both read files.
fn change_setting(id: const u8[:], name: const u8[:], value: const u8[:]) {
    if waiting.id != id || waiting.name != name { settle(); }
    waiting = Waiting { since: host::now_ms() };
    data::say(waiting.id, id);
    data::say(waiting.name, name);
    data::say(waiting.value, value);
}
fn settle() {
    if waiting.id.len == 0 { return; }
    let w = waiting;
    waiting.id.clear();
    set_value(w.id, w.name, w.value);
}
fn number_text(v: f64, lo: f64, hi: f64, whole: bool) -> u8[>..] {              // as short as the slider is exact: a thousandth of its length
    if whole { return str(round(v) as! i64); }
    var step = 1.0;
    while step > (hi - lo) * 0.001001 && step > 1.0e-6 { step = step * 0.1; }
    var out: u8[>..] = [];
    var n = round(v / step) as! i64;
    var digits = 0;
    var s = step;
    while s < 0.99 { s *= 10.0; digits += 1; }
    if n < 0 { out.push('-'); n = -n; }
    var p = 1;
    for _ in digits { p *= 10; }
    format(out, n / p);
    if digits > 0 { out.push('.'); var q = p / 10; while q > 0 { format(out, n / q % 10); q /= 10; } }
    return out;
}

fn rows_share(all: Reach&) {                                      // others see this: name, version, author, tags, text
    let at = find_own(open_mod);
    if at < 0 { go_back_one(); stale = true; return; }
    let m .= installed[at];
    say_text(t(all, "share_about", "This is what others see. It is written into the mod."));
    put_field(Act.Typed, t(all, "name", "Name"), "name", m.name);
    put_field(Act.Typed, t(all, "version", "Version"), "version", if text_in(m, "version").len > 0 { m.version[..] } else { "1.0.0" });
    let author: u8[>..] = if text_in(m, "author").len > 0 { str(m.author) } else { my_name(all) };
    put_field(Act.Typed, t(all, "author", "Author"), "author", author);
    put_field(Act.Typed, t(all, "tags", "Tags, with spaces between"), "tags", author_tags(m));
    put_field(Act.Typed, t(all, "about", "What it does"), "about", text_in(m, "about"));
    let end = widgets.len;
    put_button(Act.ShareNow, t(all, "share_this", "Share it"));
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}
fn my_name(all: Reach&) -> u8[>..] {
    let me = session::me(all.s);
    for &p in session::people(all.s) { if p.who.slot == me.slot && p.name.len > 0 { return str(p.name); } }
    for &m in installed { if m.place == Place.Own && text_in(m, "author").len > 0 { return str(m.author); } }
    return t(all, "me", "me");
}
fn hand_over(all: Reach&, file: const u8[:]) {                    // to the share sheet of the system
    if file.len == 0 { tell_text(t(all, "share_failed", "The file could not be made.")); return; }
    host::share_file(file, "application/zip");
    tell_text(with(t(all, "shared", "The file is {1}."), file));
}
fn share_now(all: Reach&) {
    let at = find_own(open_mod);
    if at < 0 { return; }
    let dir = installed[at].dir;
    for f in ["name", "version", "author", "about"] { if text_in(installed[at], f) != typed(f) { set_paper(dir, f, quote(typed(f))); } }
    var tags: u8[>..] = [];
    var was: u8[>..] = [];
    write_words(typed("tags"), tags);
    write_words(author_tags(installed[at]), was);
    if tags != was { set_paper(dir, "tags", tags); }
    scan();
    arrange();
    let now = find_own(open_mod);
    if now < 0 { return; }
    let more = lacks(installed[now]);
    if more.len > 0 { tell_text(with(t(all, "lacks", "Still missing: {1}"), more)); return; }
    hand_over(all, share_mod(now));
}

fn chosen_ids() -> Id[>..] {                                      // what the pages for one and for many work on
    var out: Id[>..] = [];
    if selecting { out.append(selected); } else { var i = Id { .. }; data::say(i.id, open_mod); out.push(i); }
    return out;
}
fn rows_add_to(all: Reach&) {
    var packs: Listed[>..] = [];
    list_packs(packs);
    for &p in packs { put_button(Act.PutInto, p.name, p.file); }
    let end = widgets.len;
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}
fn put_into(all: Reach&, file: const u8[:]) {
    let ids = chosen_ids();
    if file == active.file { ask_on(all, ids); return; }
    var p = Pack { .. };
    if open_pack(p, file).len > 0 { return; }
    for &a in ids { let at = shown_mod(a.id); if at >= 0 { put_entry(p, at); } }
    if keep_pack(p) { tell_text(with(t(all, "added_to", "Added to {1}."), p.name)); }
}

// ── load order, conflicts, bin ──────────────────────────────────────────────────────────

fn rows_order(all: Reach&) {
    say_text(t(all, "order_about", "From first to last. When two mods change the same thing, the later one counts."));
    for i in active.entries.len {
        let e .= active.entries[i];
        let at = find_mod(e.id, e.hash);
        put_button(Act.Pick, str(i + 1, ". ", if at >= 0 { installed[at].name[..] } else { e.id[..] }, if e.on { str() } else { str(" (", t(all, "is_off_now", "off"), ")") }), e.id, i);
        if picked != i { continue; }
        if i > 0 { put_button(Act.Earlier, t(all, "earlier", "Earlier"), "", i); }
        if i + 1 < active.entries.len { put_button(Act.Later, t(all, "later", "Later"), "", i); }
        put_button(Act.TakeOut, t(all, "take_out", "Take it out of this pack"), e.id, i);
    }
    let end = widgets.len;
    if active.entries.len > 1 { put_button(Act.SortForMe, t(all, "sort_for_me", "Sort for me")); }
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}
fn source_name(all: Reach&, i: i32) -> u8[>..] {
    if i <= 0 { return t(all, "the_game", "Agon itself"); }
    let id = data::source(all.d, i).id;
    return if id == "me" { t(all, "you", "you") } else { str(name_of(id)) };
}
fn rows_conflicts(all: Reach&) {
    for &c in data::conflicts(all.d) {
        let _, short, long = split_once(c.item, ':');
        let first = source_name(all, c.first);
        let second = source_name(all, c.second);
        let thing = plain(if long { short } else { c.item[..] });
        if c.field.len == 0 { say_text(with(t(all, "removed", "{1}: {2} takes it out, and the other one changes it."), thing, source_name(all, c.wins))); continue; }
        let a = data::conflict_value(all.d, c, c.first);
        let b = data::conflict_value(all.d, c, c.second);
        if c.kind == "controls" && c.field == "key" { say_text(with(t(all, "same_key", "{1} and {2} use the same key for different things: {3}"), first, second, if b.len > 0 { b[..] } else { a[..] })); continue; }
        let field = str(c.kind, "/", c.item, ".", c.field);
        say_text(str(thing, " · ", plain(c.field)));
        say_text(str(with(t(all, "sets", "{1} sets {2}"), first, a), "   ", with(t(all, "sets", "{1} sets {2}"), second, b)));
        var chosen = false;
        for &w in active.winners { if w.field == field { chosen = true; } }
        let winner: u8[>..] = if c.wins == 0 { t(all, "original", "the original") } else { source_name(all, c.wins) };
        if chosen { say_text(with(t(all, "now_chosen", "Now: {1} (you chose it)"), winner)); } else { say_text(with(t(all, "now_later", "Now: {1} (it is later)"), winner)); }
        for s in [c.first, c.second] { if s > 0 && (s != c.wins || !chosen) { put_button(Act.Prefer, with(t(all, "use_this", "Use {1}: {2}"), source_name(all, s), if s == c.first { a[..] } else { b[..] }), field, s); } }
        if c.wins != 0 { put_button(Act.PreferOriginal, t(all, "keep_original", "Keep the original"), field); }
        if chosen { put_button(Act.PreferLater, t(all, "by_order_again", "Let the order decide"), field); }
    }
    for &x in troubles { say_text(str(name_of(x.id), ": ", x.text)); }
    for &f in faults { say_text(fault_sentence(f)); }
    for &s in said { if s.error { say_text(sentence_of(s)); } }
    for &p in data::problems(all.d) { if p.source > 0 { say_text(str(source_name(all, p.source), ": ", place_of(p), p.text)); } }
    if widgets.len == 0 { say_text(t(all, "all_fine", "Everything is fine.")); }
    let end = widgets.len;
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}
fn rows_bin(all: Reach&) {
    say_text(t(all, "bin_about", "Deleted mods stay here for 7 days."));
    each_entry("bin") { name, folder =>
        let then, ok = parse_int(name);
        if folder && ok {
            var title: u8[>..] = [];
            var date: u8[>..] = [];
            host::storage_read(str("bin/", name, "/name"), title);
            host::date(then, date);
            put_button(Act.BringBack, with(t(all, "bring_back", "Bring back {1}, deleted {2}"), title, date), name);
        }
    };
    let end = widgets.len;
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}

// ── Packs ───────────────────────────────────────────────────────────────────────────────

fn rows_packs(all: Reach&) {
    var packs: Listed[>..] = [];
    list_packs(packs);
    for &p in packs {
        let what = if p.problem.len > 0 { str(p.problem) } else { with(t(all, "mods_in", "{1} mods"), str(p.mods)) };
        put_button(Act.OpenPack, str(p.name, " ", p.version, " · ", what, if p.file == active.file { str(" · ", t(all, "in_use", "in use")) } else { str() }), p.file);
    }
    put_field(Act.Typed, t(all, "new_pack", "Name of a new pack"), "pack");
    put_button(Act.NewPack, t(all, "pack_from_now", "Make it from what is on now"), "", 1);
    put_button(Act.NewPack, t(all, "pack_empty", "Make it empty"), "", 0);
    put_button(Act.PastePack, t(all, "paste_pack", "Take a pack from the clipboard"));
    for &h in book.trusted { put_button(Act.TrustNoMore, with(t(all, "trust_no_more", "Stop trusting the mods of {1}"), h.name), h.key); }
    let end = widgets.len;
    put_way(View.Mods, t(all, "mods", "Mods"));
    put_way(View.Make, t(all, "make_new", "Make a mod"));
    put_button(Act.Import, t(all, "open_file", "Open a file"));
    end_of_list(end);
}
fn show_pack(file: const u8[:]) { go(View.Pack); read_shown_pack(file); }
fn read_shown_pack(file: const u8[:]) { let f = file; open_file.clear(); data::say(open_file, f); open_pack(open_pack_now, open_file); }
fn rows_pack(all: Reach&) {
    let used = open_file == active.file;
    if used { rows_of_pack(all, active, true); } else { rows_of_pack(all, open_pack_now, false); }
    let end = widgets.len;
    if !used { put_button(Act.UsePack, t(all, "use_pack", "Use this pack")); }
    put_button(Act.SharePack, t(all, "share_pack", "Share as one file"));
    put_button(Act.Back, t(all, "back", "Back"));
    end_of_list(end);
}
fn rows_of_pack(all: Reach&, p: const Pack&, used: bool) {
    if used { say_text(t(all, "pack_used", "This pack is in use.")); }
    put_field(Act.Typed, t(all, "name", "Name"), "pack name", p.name);
    put_field(Act.Typed, t(all, "version", "Version"), "pack version", p.version);
    put_field(Act.Typed, t(all, "author", "Author"), "pack author", p.author);
    put_field(Act.Typed, t(all, "about", "What it does"), "pack about", p.about);
    if used {
        var new: Update[>..] = [];
        updates(new);
        for u in new { say_text(with(t(all, "update_one", "{1}: {2} is here, the pack uses {3}"), installed[u.at].name, installed[u.at].version, p.entries[u.entry].version)); }
        if new.len > 0 { put_button(Act.Update, t(all, "update", "Use the newer versions")); }
        if can_undo() { put_button(Act.UndoUpdate, t(all, "undo_update", "Undo the last update")); }
        put_way(View.Order, t(all, "order", "Load order"));
    }
    for i in p.entries.len {
        let e .= p.entries[i];
        let at = find_mod(e.id, e.hash);
        let version = if at >= 0 && e.hash.len == 0 { installed[at].version[..] } else { e.version[..] };
        put_button(Act.OpenMod, str(i + 1, ". ", if at >= 0 { installed[at].name[..] } else { e.id[..] }, shown_version(version), if at < 0 { str(" · ", t(all, "not_here", "not on this device")) } else if !e.on { str(" · ", t(all, "is_off_now", "off")) } else { str() }), e.id);
    }
    if p.entries.len == 0 { say_text(t(all, "pack_nothing", "Nothing is in it yet. Turn mods on, or add them on their pages.")); }
    put_button(Act.SharePackText, t(all, "share_pack_text", "Copy as text, for someone who has the mods"));
    if p.file != MINE { put_button(Act.DeletePack, t(all, "delete_pack", "Delete this pack")); }
}
fn write_into(p: Pack&, key: const u8[:]) {                       // a letter typed on the page of a pack
    let what = key[5..];
    let v = typed(key);
    if what == "name" && v.len > 0 { p.name.clear(); data::say(p.name, v); }
    if what == "version" { p.version.clear(); data::say(p.version, v); }
    if what == "author" { p.author.clear(); data::say(p.author, v); }
    if what == "about" { p.about.clear(); data::say(p.about, v); }
    var text: u8[>..] = [];
    write_pack(p, text);
    host::storage_write_later(pack_path(p.file), text);
}

// ── Make ────────────────────────────────────────────────────────────────────────────────

fn rows_make(all: Reach&) {
    put_field(Act.Typed, t(all, "new_name", "Name of the new mod"), "name");
    put_field(Act.Typed, t(all, "your_name", "Your name"), "author", my_name(all));
    each_entry("assets/sdk/templates") { name, folder => if folder { put_button(Act.NewMod, with(t(all, "from_template", "Start with: {1}"), t(all, str("template_", name), plain(name))), str("assets/sdk/templates/", name)); } };
    put_button(Act.NewMod, t(all, "from_nothing", "Start with an empty folder"));
    var own: i32[>..] = [];
    find_mods(all.d, "is:mine", Sort.Changed, own);
    if own.len > 0 { say_text(t(all, "yours", "Your mods:")); }
    for at in own { put_button(Act.OpenMod, one_line(installed[at]), installed[at].id); }
    let end = widgets.len;
    put_way(View.Mods, t(all, "mods", "Mods"));
    put_way(View.Packs, t(all, "packs", "Packs"));
    put_way(View.Bin, t(all, "bin", "Bin"));
    end_of_list(end);
}
fn begin_mod(all: Reach&, from: const u8[:]) {
    if typed("name").len == 0 { tell_text(t(all, "name_first", "It needs a name first.")); return; }
    let id = make_mod(from, typed("name"), typed("author"), "");
    if id.len == 0 { tell_text(t(all, "make_failed", "The mod could not be made.")); return; }
    show_mod(id);
    let at = find_own(id);
    if at >= 0 { turn_on(at); }
}
fn show_mod(id: const u8[:]) { go(View.Mod); open_mod.clear(); data::say(open_mod, id); }

// ── what comes by itself ────────────────────────────────────────────────────────────────

fn rows_offered(all: Reach&) {
    if offered_wrong.len > 0 {
        say_text(given_name);
        say_text(offered_wrong);
        let end = widgets.len;
        put_button(Act.No, t(all, "ok", "OK"));
        end_of_list(end);
        return;
    }
    var new = 0;
    var bytes: i64 = 0;
    for &o in offered { if !o.have { new += 1; bytes += o.bytes; } }
    if offered_pack.len > 0 {
        var p = Pack { .. };
        let wrong = read_pack(p, offered_pack);
        if wrong.len > 0 { say_text(wrong); }
        say_text(with(t(all, "offer_pack", "The pack {1} {2} by {3}"), p.name, p.version, p.author));
        say_text(p.about);
        say_text(with(t(all, "offer_count", "{1} mods, {2} of them new to you ({3})"), str(p.entries.len), str(new), megabytes(bytes)));
        for &e in p.entries {                                     // a list as a file may name mods that are not inside
            var here = find_mod(e.id, e.hash) >= 0;
            for &o in offered { if o.id == e.id { here = true; } }
            if !here { say_text(with(t(all, "offer_missing", "{1} is not in the file and not on this device."), e.id)); }
        }
    }
    for &o in offered {
        say_text(str(o.at.name, shown_version(o.at.version), " · ", o.at.author, " · ", megabytes(o.bytes), if o.have { str(" · ", t(all, "have", "you have it")) } else { str() }));
        if offered_pack.len == 0 { say_text(text_in(o.at, "about")); }
        if o.at.code { say_text(with(t(all, "has_own_code", "{1} brings code. It can only reach the world and the screen of the game, no files and no network."), o.at.name)); }
        if o.at.patches { say_text(with(t(all, "warn_engine", "{1} changes the engine. Only turn this on if you trust {2}."), o.at.name, o.at.author)); }
        if o.at.shaders { say_text(with(t(all, "warn_shaders", "{1} uses its own graphics code."), o.at.name)); }
    }
    let end = widgets.len;
    if offered_pack.len > 0 { put_button(Act.TakeAndUse, t(all, "take_use_pack", "Add and use it")); } else { put_button(Act.TakeAndUse, t(all, "take_use", "Add and turn on")); }
    put_button(Act.Take, t(all, "take", "Add"));
    put_button(Act.No, t(all, "not_now", "Not now"));
    end_of_list(end);
}
fn take_it(all: Reach&, use: bool) {
    var ids: Id[>..] = [];
    for &o in offered { ids.push(Id { id: o.id }); }
    var text: u8[>..] = [];
    text.append(offered_pack);
    if text.len > 0 {
        let file = take_pack(text);
        drop_offer();
        if file.len == 0 { tell_text(t(all, "take_failed", "It could not be added.")); return; }
        if use { let wrong = switch_to(file); tell_text(wrong); }
        show_pack(file);
        arrange();
        changes += 1;
        return;
    }
    var hash: u8[..64] = "";
    if offered.len > 0 { hash = offered[0].hash; }
    let fine = take_offer();
    drop_offer();
    arrange();
    changes += 1;
    if !fine || ids.len == 0 { tell_text(t(all, "take_failed", "It could not be added.")); return; }
    show_mod(ids[0].id);
    if use {                                                      // exactly this one, also when another version is here
        let at = find_mod(ids[0].id, hash);
        if at >= 0 { let on = is_on(ids[0].id); put_entry(active, at); if !on { active.entries[entry_of(active, ids[0].id)].on = false; } pack_changed(); }
        ask_on(all, ids);
    }
}
fn rows_after_crash(all: Reach&) {                                // docs/MODDING.md §18: safe start
    say_text(t(all, "crash_about", "The game did not get through its last start with mods. This time it started without them."));
    let last = last_changed();
    if last >= 0 { say_text(with(t(all, "crash_last", "Changed last: {1}"), name_of(active.entries[last].id))); }
    let end = widgets.len;
    put_button(Act.AfterStart, t(all, "crash_without", "Play without mods"), "", 0);
    if last >= 0 { put_button(Act.AfterStart, t(all, "crash_not_last", "Turn off the one changed last"), "", 1); }
    put_button(Act.AfterStart, t(all, "crash_again", "Try again with all"), "", 2);
    end_of_list(end);
}

// ── what a tap does ─────────────────────────────────────────────────────────────────────

fn perform(all: Reach&, w: const Widget&) {
    var one: Id[>..] = [];
    if w.act == Act.Switch || w.act == Act.DeleteMod { var i = Id { .. }; data::say(i.id, w.arg); one.push(i); }
    if !may_change(all, w) { return; }
    match w.act {
        Nothing => {},
        VisitYes => { answer_visit(all, true); },
        VisitNo => { answer_visit(all, false); },
        VisitOver => { visit_wrong.clear(); },
        Trust => { trust_on = w.on; },
        TrustNoMore => { for &h in book.trusted { if h.key == w.arg { tell_text(with(t(all, "trust_ended", "The next time you visit {1}, you are asked about new mods again."), h.name)); } } trust_no_more(w.arg); },
        WorldPack => { answer_world(all, w.n == 1); },
        KeepMod => { let at = shown_mod(w.arg); if at >= 0 && keep_guest(at) { tell_text(with(t(all, "visit_kept", "{1} stays on this device."), name_of(w.arg))); } },
        Go => { go(w.to); },
        Back => { go_back_one(); },
        Typed => {
            if w.arg == "search" { words_typed.clear(); data::say(words_typed, typed("search")); }
            if w.arg.starts_with("pack ") { if open_file == active.file { write_into(active, w.arg); } else { write_into(open_pack_now, w.arg); } }
        },
        // the list
        NextSort => { sort_by = sort_after(sort_by); },
        Word => { turn_word(w.arg); },
        UseChip => { words_typed.clear(); data::say(words_typed, w.arg); go_back_one(); },
        KeepSearch => { if typed("chip").len > 0 { save_search(typed("chip"), words_typed); forget_typed(); } else { tell_text(t(all, "name_first", "It needs a name first.")); } },
        DropChip => { save_search(w.arg, ""); },
        Switch => { if w.on { ask_on(all, one); } else { ask_off(all, one); } },
        OpenMod => { show_mod(w.arg); },
        Import => { picking = true; host::pick_file(); },
        // many at once
        SelectMany => { selecting = !selecting; selected.clear(); },
        Select => { var i: i64 = 0; while i < selected.len && selected[i].id != w.arg { i += 1; } if i < selected.len { selected.remove_at(i); } else { var s = Id { .. }; data::say(s.id, w.arg); selected.push(s); } },
        ManyOn => { ask_on(all, chosen_ids()); },
        ManyOff => { ask_off(all, chosen_ids()); },
        ManyLabel => { for &s in selected { label(s.id, typed("label"), true); } forget_typed(); },
        ManyShare => { for &s in selected { let at = shown_mod(s.id); if at >= 0 { let more = lacks(installed[at]); if more.len > 0 { tell_text(str(installed[at].name, ": ", with(t(all, "lacks", "Still missing: {1}"), more))); } else { hand_over(all, share_mod(at)); } } } },
        ManyDelete => { ask_delete(all, chosen_ids()); },
        PutInto => { put_into(all, w.arg); go_back_one(); },
        // one mod
        ShareMod => { let at = shown_mod(w.arg); if at >= 0 { if installed[at].place == Place.Own { go(View.Share); } else { hand_over(all, share_mod(at)); } } },
        ShareNow => { share_now(all); },
        CopyMod => { let at = shown_mod(w.arg); if at >= 0 { copy_for_me(all, at); } },
        AddLabel => { if typed("label").len > 0 { label(open_mod, typed("label"), true); forget_typed(); } },
        DropLabel => { label(open_mod, w.arg, false); },
        UseVersion => { if w.n < installed.len && installed[w.n].id == w.arg { let on = is_on(w.arg); put_entry(active, w.n as! i32); active.entries[entry_of(active, w.arg)].on = on; pack_changed(); } },
        DeleteMod => { ask_delete(all, one); },
        Setting => {
            if w.look == Look.Slider { change_setting(open_mod, w.arg, number_text(w.value, w.lo, w.hi, w.on)); }
            else if w.look == Look.Toggle { set_value(open_mod, w.arg, if w.on { "true" } else { "false" }); }
            else { change_setting(open_mod, w.arg[8..], quote(typed(w.arg))); }                 // "setting name"
        },
        Choose => { let name, word, _ = split_once(w.arg, ' '); set_value(open_mod, name, quote(word)); },
        Restart => { waiting.id.clear(); forget(active, w.arg); pack_changed(); forget_typed(); },
        // packs
        OpenPack => { show_pack(w.arg); },
        UsePack => { let wrong = switch_to(open_file); if wrong.len > 0 { tell_text(wrong); } },
        NewPack => { if typed("pack").len > 0 { show_pack(new_pack(typed("pack"), my_name(all), w.n == 1)); } else { tell_text(t(all, "name_first", "It needs a name first.")); } },
        PastePack => {
            var text: u8[>..] = [];
            host::clipboard_get(text);
            var file: u8[..64] = "";
            if find(text, "mods") >= 0 { file = take_pack(text); }
            if file.len > 0 { show_pack(file); } else { tell_text(t(all, "no_pack", "There is no pack in the clipboard.")); }
        },
        SharePack => {
            var lost: u8[..200] = "";
            let file = share_pack(open_file, lost);
            if lost.len > 0 { tell_text(with(t(all, "pack_lost", "These mods are not on this device: {1}"), lost)); } else { hand_over(all, file); }
        },
        SharePackText => {
            var text: u8[>..] = [];
            if open_file == active.file { write_pack(active, text); } else { write_pack(open_pack_now, text); }
            host::clipboard_set(text);
            tell_text(t(all, "copied", "Copied."));
        },
        DeletePack => { asked_text.clear(); note_question(with(t(all, "delete_pack_sure", "Delete the pack {1}? The mods stay."), open_pack_now.name)); question = Act.DeletePack; question_yes.clear(); data::say(question_yes, t(all, "delete_yes", "Delete")); },
        Update => { update_all(); },
        UndoUpdate => { undo_update(); },
        // load order and conflicts
        Pick => { picked = if picked == w.n { -1 } else { w.n }; },
        Earlier => { let wrong = move_entry(w.n, w.n - 1); if wrong.len > 0 { tell_text(wrong); } else { picked = w.n - 1; } },
        Later => { let wrong = move_entry(w.n, w.n + 1); if wrong.len > 0 { tell_text(wrong); } else { picked = w.n + 1; } },
        TakeOut => { take_out(w.arg); picked = -1; },
        SortForMe => { sort_for_me(); picked = -1; },
        Prefer => { choose_winner(w.arg, data::source(all.d, w.n as! i32).id); },
        PreferOriginal => { choose_winner(w.arg, "", true); },
        PreferLater => { choose_winner(w.arg, ""); },
        BringBack => { if bring_back(w.arg) { arrange(); changes += 1; } else { tell_text(t(all, "bring_failed", "Something with this name is there again.")); } },
        NewMod => { begin_mod(all, w.arg); },
        // questions, files from others, the start after a crash
        Yes => { answer(all, true); },
        No => { if question != Act.Nothing { answer(all, false); } else { drop_offer(); } },
        Take => { take_it(all, false); },
        TakeAndUse => { take_it(all, true); },
        AfterStart => { after_crash = false; decide(all.d, if w.n == 0 { AfterCrash.WithoutMods } else if w.n == 1 { AfterCrash.WithoutLast } else { AfterCrash.Again }); },
    }
}
fn copy_for_me(all: Reach&, at: i32) {                            // its author keeps the credit
    let m = installed[at];
    let id = make_mod(m.dir, m.name, my_name(all), str(m.id, " ", m.version));
    if id.len == 0 { tell_text(t(all, "make_failed", "The mod could not be made.")); return; }
    if is_on(m.id) { turn_off(m.id); let new = find_own(id); if new >= 0 { turn_on(new); } }     // both together would do everything twice
    show_mod(id);
}
