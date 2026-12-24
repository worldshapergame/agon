// mods/philipi.big-brush/patch/src/build/stroke.goose   (example; look up real names in the engine source)
fn brush_radius(tool_radius: f32, pressure: f32) -> f32 {
    return base_brush_radius(tool_radius, pressure) * 1.2;
}
