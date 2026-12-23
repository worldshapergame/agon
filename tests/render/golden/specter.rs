//! Asks Specter's own code for the numbers that Agon's ports are tested with, and writes them as `specter.goose`.
//! Needs Specter's source at commit 8d0ef2e and its Rust 1.97.1; nothing of Agon needs either. From Specter's folder:
//!
//!   CARGO_PKG_VERSION=0.1.9 rustc -O --edition 2024 --crate-type rlib --crate-name specter_core --out-dir <tmp> crates/specter-core/src/lib.rs
//!   rustc -O --edition 2024 --extern specter_core=<tmp>/libspecter_core.rlib -o <tmp>/ask <agon>/tests/render/golden/specter.rs
//!   <tmp>/ask > <agon>/tests/render/golden/specter.goose
use specter_core::{air, appearance, eye, gloss, metals, optics, spectral};

fn row(values: &[f32]) -> String {
    values.iter().map(|v| format!("{v:?}")).collect::<Vec<_>>().join(", ")
}

/// One table: rows of what was asked and what Specter says.
fn table(name: &str, about: &str, rows: Vec<Vec<f32>>) {
    println!("\n// {about}\nlet {name}: f32[{}][{}] = [", rows[0].len(), rows.len());
    for r in &rows {
        println!("    [{}],", row(r));
    }
    println!("];");
}

fn main() {
    println!("// Written by specter.rs beside this file: what Specter's own code says (MIT, Copyright (c) 2026 Specter contributors,");
    println!("// commit 8d0ef2e). Each row holds what was asked, then the answer.");
    println!("namespace specter;");
    let colors = [
        [1.0, 1.0, 1.0], [0.5, 0.5, 0.5], [0.18, 0.18, 0.18], [0.02, 0.02, 0.02], [0.8, 0.8, 0.78], [0.62, 0.045, 0.035],
        [0.05, 0.16, 0.5], [0.02, 0.3, 0.05], [0.46, 0.43, 0.38], [0.9, 0.6, 0.1], [0.3, 0.08, 0.3], [0.1, 0.5, 0.6],
    ];
    table("SURFACE", "red, green, blue; what a surface of that colour gives back in 8 wavelengths",
        colors.iter().map(|c| [&c[..], &spectral::surface(*c)].concat()).collect());
    table("LIGHT", "red, green, blue; light of that colour in 8 wavelengths",
        [[3.0, 3.0, 3.0], [12.0, 6.0, 1.5], [0.2, 0.5, 4.0], [0.0, 9.0, 0.4]].iter().map(|c| [&c[..], &spectral::light(*c)].concat()).collect());
    table("COLOR", "8 wavelengths; red, green, blue",
        [[1.0, 0.5, 0.25, 0.1, 0.1, 0.25, 0.5, 1.0], [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8], [0.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0]]
            .iter().map(|b: &[f32; 8]| [&b[..], &spectral::color(b)].concat()).collect());
    let metal_colors = [[0.95, 0.93, 0.88], [1.0, 0.71, 0.29], [0.95, 0.64, 0.54], [0.56, 0.57, 0.58], [0.3, 0.2, 0.1], [0.1, 0.12, 0.2]];
    table("METAL", "red, green, blue; what metal in that colour gives back straight, then how much less of Hoffman's term",
        metal_colors.iter().map(|c| [&c[..], &metals::metal(*c), &metals::drop(*c)].concat()).collect());
    let measured = [optics::SILVER, optics::GOLD, optics::COPPER, optics::ALUMINIUM, optics::IRON, optics::CHROME, optics::TITANIUM, optics::BRASS];
    table("BARE", "which measured metal, cosine; what it gives back by its n and k",
        measured.iter().enumerate().flat_map(|(i, m)| [1.0f32, 0.5, 0.15].map(|c| [&[i as f32, c][..], &m.back(c)].concat())).collect());
    table("DROP", "which measured metal; how much less of Hoffman's term it gives back",
        measured.iter().enumerate().map(|(i, m)| [&[i as f32][..], &m.drop()].concat()).collect());
    table("FACE", "cosine, index; what a clear face gives back: exact, and by the fitted curves",
        [1.33f32, 1.5168, 2.4175].iter().flat_map(|&n| [1.0f32, 0.7, 0.4, 0.2, 0.08, 0.02].map(|c| {
            vec![c, n, optics::dielectric(c, n), optics::fitted(c, ((n - 1.0) / (n + 1.0)).powi(2))]
        })).collect());
    table("INSIDE", "cosine, index; what the face gives back from within",
        [1.33f32, 1.5168].iter().flat_map(|&n| [1.0f32, 0.8, 0.7, 0.5].map(|c| vec![c, n, optics::dielectric(c, 1.0 / n)])).collect());
    table("THROUGH", "metres of water; what is left in 8 wavelengths",
        [0.5f32, 2.0, 10.0].iter().map(|&m| [&[m][..], &optics::WATER.through(m)].concat()).collect());
    table("PARTED", "index at 542.5 nm; index in 8 wavelengths where nothing says more",
        [1.33f32, 1.52, 1.785].iter().map(|&n| [&[n][..], &optics::dispersed(n)].concat()).collect());
    let table_of = gloss::table();
    table("GLOSS", "row of roughness, column of the cosine's root; the four parts",
        [(0usize, 31usize), (4, 20), (10, 10), (16, 25), (20, 1), (31, 0), (31, 31)].iter()
            .map(|&(r, c)| [&[r as f32, c as f32][..], &table_of[r * gloss::STEPS + c]].concat()).collect());
    table("PHASE", "cosine; how air and haze scatter",
        [1.0f32, 0.9, 0.5, 0.0, -0.5, -1.0].iter().map(|&c| vec![c, air::air_phase(c), air::haze_phase(c)]).collect());
    let sky = air::Air::new();
    table("SKY", "sine of the sun, sine and turn of the way; the sky's light there in 8 wavelengths, of a sun of 1",
        [0.766f32, 0.1736].iter().flat_map(|&height| {
            let made = sky.sky(height);
            [[0.98f32, 1.57], [0.7, 3.14], [0.5, 1.05], [0.14, 2.09], [0.035, 1.57]].map(|[up, around]| {
                let flat = (1.0 - up * up).sqrt();
                let towards = flat * around.cos() * (1.0 - height * height).sqrt() + up * height;
                [&[height, up, around][..], &air::look(&made.table, up, around, towards)].concat()
            })
        }).collect());
    // An eye that comes from the sun into the shade, then into a dark room: what it multiplies light by, second by second
    let each = (eye::BRIGHTEST - eye::DARKEST) / (eye::STEPS - 2) as f32;
    let step = |cd: f32| ((cd.log2() - eye::DARKEST) / each + 1.0).clamp(0.0, 127.0) as usize;
    let mut one = eye::Eye::default();
    let mut rows = Vec::new();
    for (white, seconds) in [(30000.0f32, 2), (900.0, 6), (2.0, 10), (30000.0, 4)] {
        let mut counts = vec![0u32; eye::METERED];
        for (share, count) in [(0.18f32, 500u32), (0.5, 300), (0.05, 200)] {
            counts[step(white * share)] += count;
        }
        counts[eye::STEPS + step(white)] = 800;
        counts[eye::STEPS + step(white * 0.1)] = 200;
        for _ in 0..seconds {
            for _ in 0..60 {
                one.see(&counts, 1.0 / 60.0);
            }
            rows.push(vec![white, one.exposure(), one.used()]);
        }
    }
    table("EYE", "white seen, candela per square metre, for one more second; what the eye multiplies by, and what it will", rows);
    // What a screen shows: for five kinds of light one is used to, eleven colours each
    let lights = [([1.0f32, 1.0, 1.0], 30000.0f32), ([1.35, 0.93, 0.66], 3000.0), ([1.0, 1.0, 1.0], 250.0), ([1.6, 0.86, 0.6], 5.0), ([0.85, 1.02, 1.24], 0.02)];
    let seen = [
        [0.0f32, 0.0, 0.0], [0.02, 0.02, 0.02], [0.18, 0.18, 0.18], [0.5, 0.45, 0.4], [1.0, 1.0, 1.0], [0.05, 0.1, 0.4], [0.6, 0.05, 0.02],
        [0.1, 0.5, 0.08], [1.5, 1.2, 0.7], [0.3, 0.8, 2.5], [4.0, 3.5, 3.0],
    ];
    table("SHOWN", "colour of white (as bright as 1), how bright it is, a colour beside it; what the screen shows",
        lights.iter().flat_map(|&(color, bright)| {
            let one = 0.2126729 * color[0] + 0.7151522 * color[1] + 0.072175 * color[2];
            let color = color.map(|v| v / one);
            let look = appearance::look(color.map(|v| v * bright), 0.2 * bright, 250.0, appearance::Room::Dim);
            seen.iter().map(move |c| [&color[..], &[bright], &c[..], &look.show(*c)].concat()).collect::<Vec<_>>()
        }).collect());
}
