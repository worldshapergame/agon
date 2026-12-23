// shaders/common/bindings.glsl (WS1): one fixed number for every shared resource. docs/ARCHITECTURE.md §5.2.
//
// The owner of a resource calls gfx::put(number, handle) once after creating it; every shader then finds it with
//   layout(std430, binding = AT_WORLD + 2) readonly buffer Edits { ... };
// A package gives names to the numbers of its own range in its own folder (shaders/world/…, shaders/matter/layout.glsl)
// and other packages include that file. The same beginnings are in src/gfx/gfx.goose; tools/layout_check.py compares them.
#ifndef AGON_BINDINGS
#define AGON_BINDINGS

#define AT_WORLD 0     //  0 to 15: pages and edits (WS3)
#define AT_MATTER 16   // 16 to 31: matter (WS4) from 16, solids (WS5) from 28
#define AT_SOLID 28
#define AT_PICTURE 32  // 32 to 47: picture (WS6)
#define AT_UI 48       // 48 to 55: UI (WS7)
#define AT_MOD 56      // 56 to 63: free for the buffers of a mod's pass
#define AT_SCREEN 64   // the screen itself, filled by gfx: see screen.glsl
#define AT_CHECK 65    // 65 to 79: the tests of the page "Check this phone" (WS1)

#endif
