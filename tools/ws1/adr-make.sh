#!/bin/bash
# After mesa-build.sh: puts the driver, the layer that plays the chip, and adr.c together in build/adreno/. Then: build/adreno/adr.sh file.spv
set -e
R=$(cd "$(dirname "$0")/../.." && pwd); M=$R/build/mesa; K=$R/build/adreno
mkdir -p $K/lib
cp $M/out/src/freedreno/vulkan/libvulkan_freedreno.so $M/out/src/freedreno/drm-shim/libfreedreno_noop_drm_shim.so $K/lib/
cp -L $M/conda/lib/{libdrm.so.2,libstdc++.so.6,libgcc_s.so.1,libz.so.1} $K/lib/
find $M/out/subprojects -name '*.so*' -type f -exec cp {} $K/lib/ \;
gcc -O1 -w -rdynamic -I$M/conda/include -I$M/conda/include/libdrm -I$(python3 $R/scripts/fetch_toolchain.py path vulkan-headers)/include -o $K/adr $R/tools/ws1/adr.c -ldl
cp $R/tools/ws1/adr.sh $K/adr.sh; chmod +x $K/adr.sh
echo "ready: $K/adr.sh"
