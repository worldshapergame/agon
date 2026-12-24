// tests/world/setting/land.goose (WS3): a landscape with every kind of layer in it.
import data;
import world;
namespace setting;

fn layer(noise: const u8[:], size: f32, height: f32) -> world::LayerData {
    var l = world::LayerData { size: size, height: height, .. };
    l.noise = "";
    l.noise.append(noise);
    return l;
}
// Every kind of layer, with and without patches and formulas.
fn full_style() -> world::Style {
    var s = world::Style { .. };
    s.layers.push(layer("warp", 900.0, 160.0));
    s.layers.push(layer("smooth", 5000.0, 900.0));
    s.layers.push(layer("ridge", 1300.0, 420.0));
    var valley = layer("valley", 2100.0, 130.0);
    valley.width = 0.2;
    s.layers.push(valley);
    var steps = layer("terrace", 700.0, 24.0);
    steps.width = 0.35;  steps.patch = 1500.0;  steps.share = 0.5;
    s.layers.push(steps);
    var heaps = layer("billow", 90.0, 11.0);
    heaps.where.code.push(1);
    s.layers.push(heaps);
    var small = layer("smooth", 7.0, 0.6);
    small.patch = 60.0;  small.share = 0.6;
    small.where.code.push(1);
    s.layers.push(small);
    s.layers.push(layer("ridge", 0.7, 0.05));
    var rough = layer("rough", 23.0, 9.0);
    rough.patch = 300.0;  rough.share = 0.5;
    s.layers.push(rough);
    var stones = layer("stones", 5.0, 1.4);
    stones.width = 0.8;  stones.patch = 80.0;  stones.share = 0.7;
    stones.material = "granite";
    s.layers.push(stones);
    var gravel = layer("stones", 0.2, 0.05);
    gravel.where.code.push(1);
    gravel.material = "gravel";
    s.layers.push(gravel);
    s.caves.push(world::CaveData { size: 70.0, radius: 3.0, below: 400.0, .. });
    s.covers.push(world::CoverData { material: "grass", depth: 0.2, flatter: 0.6, .. });
    s.covers.push(world::CoverData { material: "soil", depth: 1.5, flatter: 1.0, .. });
    s.covers.push(world::CoverData { material: "sandstone", band: 6.0, share: 0.4, .. });
    s.material = "granite";
    return s;
}
fn fill_tables(w: world::World&) {             // instead of formulas, as long as `data` cannot read them
    for t in 0..w.tables.len / 289 { for i in 0..17 { for k in 0..17 { w.tables[t * 289 + i * 17 + k] = (1.0 - i / 16.0) as f32; } } }
    world::store(w);
}
fn land(w: world::World&) {
    let names: u8[..16][5] = ["granite", "gravel", "grass", "soil", "sandstone"];
    for i in 0..5 { let number = 10 + w.known.len as u32; world::material(w, names[i], number); }
    w.styles.push(data::Row<world::Style> { name: "test", from: 0, value: full_style() });
    world::create(w, 0, 77);
    fill_tables(w);
}
