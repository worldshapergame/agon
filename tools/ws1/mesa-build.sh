#!/bin/bash
set -e
B=$(cd "$(dirname "$0")/../.." && pwd)/build/mesa; mkdir -p $B; cd $B
C=$B/conda
for f in $(grep -rlI --include=*.pc . $C 2>/dev/null) $(find $C -name '*.pc'); do sed -i -E "s#^prefix=.*#prefix=$C#; s#/home/conda/feedstock_root[^ ]*(placehold|_env)[^/ ]*#$C#g" "$f"; done
export PYTHONPATH=$B/py PATH=$B/py/bin:$C/bin:$PATH PKG_CONFIG_PATH=$C/lib/pkgconfig:$C/share/pkgconfig LD_LIBRARY_PATH=$C/lib
export M4=$C/bin/m4 BISON_PKGDATADIR=$C/share/bison
bison --version | head -1; flex --version; glslangValidator --version | head -1; pkg-config --modversion libdrm zlib
export CFLAGS="-I$C/include" CXXFLAGS="-I$C/include" LDFLAGS="-L$C/lib -Wl,-rpath,$C/lib"
rm -rf out
python3 $B/py/bin/meson setup out src -Dbuildtype=release -Db_ndebug=true -Dplatforms= -Dvulkan-drivers=freedreno -Dgallium-drivers= -Dopengl=false -Dglx=disabled \
  -Degl=disabled -Dgbm=disabled -Dgles1=disabled -Dgles2=disabled -Dllvm=disabled -Dfreedreno-kmds=msm -Dtools=drm-shim -Dvideo-codecs= -Dzstd=disabled \
  -Dxmlconfig=disabled -Dexpat=disabled -Dlmsensors=disabled -Dlibunwind=disabled -Dvalgrind=disabled -Dbuild-tests=false -Dspirv-tools=disabled -Dshader-cache=disabled
date -u +%T
nice $B/py/bin/ninja -C out
date -u +%T; find out -name '*.so' | head
