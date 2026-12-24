// src/render/light.goose (WS6): the kind `light`: everything of the picture that a player or a mod can change without code. What the
// base game has is in mods/agon.base/light/. Items: `sky` and `sun` (sky.goose), `eye` and `look` (display.goose), `quality` (here).
import data;
import .sky;
import .display;
namespace render;

struct Quality {                                       // light/: `quality`
    scale: f32 = 0.5,                                  // for so much of the picture's width and height light is followed; the rest comes from the frames before
    short_side: i32 = 1080,                            // at most so many pixels along the picture's short side
    still_frames: f32 = 16.0,                          // so many frames count in a picture that stands still
    moving_frames: f32 = 4.0,                          // and where it moves
    waves_frames: f32 = 1.0,                           // and in what is seen through moving water: its lines of light run on by a few pixels in each frame
    bounce_frames: f32 = 31.5,                         // and in light that came by way of matt surfaces
    learns: i32 = 4096,                                // so many places look anew, in each frame, at the light around them
    searches: i32 = 2048,                              // so many looks in each frame for glass, water and mirrors that send sunlight elsewhere
    paths: i32 = 8192,                                 // so many paths of sunlight go by way of them in each frame
    caustic_frames: f32 = 96.0,                        // so many frames count in the light they bring
    caustic_moving_frames: f32 = 1.0,                  // and where that changes
    extras: i32 = 1,                                   // 0: no mirrors in water and glass, no light that is learned, no light by way of water
}
let MOST_LEARNS: i32 = 16384;                          // what the lists on the graphics chip hold
let CELLS: u32 = 131072;                               // of sunlight by way of water, glass and mirrors: as in shaders/render/caustics.glsl

fn field(unit: data::Unit, lo: f64, hi: f64, group: const u8[:], help: const u8[:]) -> data::Field { return data::Field { unit: unit, lo: lo, hi: hi, group: group, help: help }; }
fn times(hi: f64, group: const u8[:], help: const u8[:]) -> data::Field { return field(data::Unit.None, 0.0, hi, group, help); }
fn many(lo: f64, hi: f64, group: const u8[:], help: const u8[:]) -> data::Field {
    var f = field(data::Unit.None, lo, hi, group, help);
    f.log_scale = true;
    return f;
}

fn describe(s: const Sky&, name: const u8[:]) -> data::Field {
    if name == "haze" { return times(100.0, "Air", "How much haze: 1 is a clear day, 0 none, 10 thin fog"); }
    if name == "haze_height" { return field(data::Unit.Metre, 10.0, 20000.0, "Air", "So high up haze is thinner by two thirds"); }
    if name == "haze_forward" { return field(data::Unit.None, 0.0, 0.95, "Air", "How much brighter haze is around the sun: 0 not at all"); }
    if name == "haze_keeps" { return field(data::Unit.Share, 0.0, 1.0, "Air", "How much light haze sends on; the rest it swallows"); }
    if name == "ozone" { return times(20.0, "Air", "How much ozone, beside the Earth's: it makes evenings blue"); }
    if name == "air" { return times(20.0, "Air", "How much air, beside the Earth's: it makes the sky blue"); }
    if name == "ground" { return field(data::Unit.Share, 0.0, 1.0, "Air", "How much light the land far around gives back to the sky"); }
    if name == "sun_size" { return field(data::Unit.Degree, 0.05, 20.0, "Sun", "How large the sun looks: larger ones make softer shadows"); }
    return data::Field { .. };
}
fn describe(s: const Sun&, name: const u8[:]) -> data::Field {
    if name == "up" { return field(data::Unit.Degree, -90.0, 90.0, "Sun", "How high the sun stands where no day passes"); }
    if name == "around" { return field(data::Unit.Degree, -360.0, 360.0, "Sun", "Where it stands then, from +x towards +z"); }
    if name == "strength" { return times(1000.0, "Sun", "How bright the sun is, beside the real one"); }
    if name == "color" { return times(100.0, "Sun", "Its colour beside the real one's: red, green, blue"); }
    return data::Field { .. };
}
fn describe(s: const Sight&, name: const u8[:]) -> data::Field {
    if name == "exposure" { return field(data::Unit.None, -20.0, 20.0, "Eye", "Brighter or darker than the eye wants it: +1 is twice as bright, -1 half"); }
    if name == "nerves" { return field(data::Unit.Second, 0.001, 3600.0, "Eye", "Until the eye is used to more light, and to less"); }
    if name == "pupil" { return field(data::Unit.Second, 0.001, 3600.0, "Eye", "Until its pupil has closed, and has opened"); }
    if name == "colors" { return field(data::Unit.Share, 0.0, 1.0, "Eye", "How much it gets used to the colour of light: at 1 every light looks white after a while"); }
    return data::Field { .. };
}
fn describe(s: const ScreenLook&, name: const u8[:]) -> data::Field {
    if name == "screen" { return many(20.0, 4000.0, "Screen", "How bright white is on the screen, in candela per square metre"); }
    if name == "room" { return data::Field { group: "Screen", help: "Where the screen is looked at: dark, dim or daylight" }; }
    if name == "saturation" { return times(4.0, "Look", "How strong colours are: 1 as an eye would see them, 0 grey"); }
    if name == "lively" { return field(data::Unit.None, 0.0, 1.0, "Look", "How much stronger weak colours are made"); }
    if name == "knee" { return field(data::Unit.None, 1.0, 100.0, "Look", "From this brightness on, of 100, bright light is pressed together"); }
    return data::Field { .. };
}
fn describe(s: const Quality&, name: const u8[:]) -> data::Field {
    if name == "scale" { return field(data::Unit.Share, 0.1, 1.0, "Picture", "Light is followed for so much of the picture's width and height"); }
    if name == "short_side" { return many(120.0, 4320.0, "Picture", "At most so many pixels along the short side"); }
    if name == "still_frames" { return many(1.0, 1000.0, "Picture", "So many frames count where the picture stands still"); }
    if name == "moving_frames" { return many(1.0, 100.0, "Picture", "So many frames count where it moves"); }
    if name == "waves_frames" { return many(0.25, 100.0, "Picture", "So many frames count in what is seen through moving water: few keep its lines of light sharp, many keep it calm"); }
    if name == "bounce_frames" { return field(data::Unit.None, 1.0, 31.5, "Light", "So many frames count in light that came by way of matt surfaces"); }
    if name == "learns" { return many(256.0, MOST_LEARNS, "Light", "So many places look anew at the light around them, in each frame"); }
    if name == "searches" { return many(64.0, 24576.0, "Caustics", "So many looks for glass, water and mirrors in each frame"); }
    if name == "paths" { return field(data::Unit.None, 0.0, 262144.0, "Caustics", "So many paths of sunlight go by way of them in each frame; 0: none"); }
    if name == "caustic_frames" { return many(1.0, 1000.0, "Caustics", "So many frames count in the light they bring"); }
    if name == "caustic_moving_frames" { return many(1.0, 100.0, "Caustics", "So many frames count where that light changes"); }
    if name == "extras" { return field(data::Unit.None, 0.0, 1.0, "Light", "1: mirrors in water and glass, light that goes on from wall to wall, lines of light under water. 0: none of them, for weak chips"); }
    return data::Field { .. };
}

// One item, as the base game and all mods together have it. false: there is none, and `v` stays what it was
fn read_light<T>(d: const data::Store&, name: const u8[:], v: T&) -> bool {
    var rows: data::Row<T>[>..] = [];
    data::table(d, "light", rows);
    for &row in rows { if row.name == name { v = row.value; return true; } }
    return false;
}
