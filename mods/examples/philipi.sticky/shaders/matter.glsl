// mods/philipi.sticky/shaders/matter.glsl
// Physics hook: every awake bit of matter, every step, on every device.
// Normal decimals. The game makes sure that all players calculate exactly the same thing.
void mod_matter(inout Cell c, const Place p) {
    if (c.material == MAT_honey) { c.move *= 0.98; }
}
