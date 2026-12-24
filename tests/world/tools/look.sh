#!/bin/bash
# look.sh out.png "hills 1 0 0 1.7 40 -4 60 256 144" [seconds] (WS3): draws one picture of the exact world with the test program
# world/look that is already built. The words: style, seed, x and z in metres, height above the ground, turn, tilt, field of
# view, width, height. TEST=view: through pages, with world/view. THREADS=2 when two run at the same time.
[ -n "$KEEP" ] && KEEP=$(realpath -m "$KEEP")
cd "$(dirname "$0")/../../.."
here=$PWD
test=${TEST:-look}
new=$(find shaders/world shaders/common src/world tests/world -name '*.g*' -newer build/test/world-$test/built -o -name '*.comp' -newer build/test/world-$test/built 2>&1 | head -3)
[ -n "$new" ] && { echo "not built since these changed: $new; first: python3 tests/world/tools/build.py $test"; exit 1; }
box=$(mktemp -d /tmp/look.XXXX); mkdir -p $box/files $box/a/b/c/run
ln -s $here/mods $box/mods; ln -s $here/build/assets $box/a/b/c/assets
D=$(python3 -c "import sys; sys.path.insert(0,'scripts'); import fetch_toolchain; print(fetch_toolchain.path('lavapipe'))")/usr
out=$(realpath -m "$1")
cd $box/a/b/c/run
AGON_LOOK="$2" AGON_QUIET=1 AGON_FILES=$box/files LD_LIBRARY_PATH=$here/build/linux-libraries:$D/lib/x86_64-linux-gnu VK_DRIVER_FILES=$D/share/vulkan/icd.d/lvp_icd.json \
 XDG_RUNTIME_DIR=$box/files MESA_SHADER_CACHE_DIR=$here/build/mesa-cache LP_NUM_THREADS=${THREADS:-3} SDL_VIDEODRIVER=offscreen \
 timeout ${3:-60} $here/build/test/world-$test/test 2>&1 | grep -v "graphics:"
p=$(find $box -name $test.png -type f | head -1); [ -n "$p" ] && cp "$p" "$out"
p=$(find $box -name levels.png -type f | head -1); [ -n "$p" ] && cp "$p" "${out%.png}-levels.png"   # view: which level every pixel took
[ -n "$KEEP" ] && mkdir -p "$KEEP" && find $box -name '*.png' -type f -exec cp {} "$KEEP" \;          # KEEP=folder: every picture the test made
rm -rf "$box"
