#!/bin/bash
# cache.sh [phone] [pc] [adreno]: does the driver hand back the shaders it has made? Two runs each: the second one gives the driver what the first one got back. FILES="a.spv b.spv" for other shaders
set -e
R=$(cd "$(dirname "$0")/../.." && pwd); O=$R/build/adreno; T=$(mktemp -d); mkdir -p $O; part() { python3 $R/scripts/fetch_toolchain.py path $1; }
FILES=${FILES:-$R/build/shaders/world-blocks.comp.spv}; V=$(part vulkan-headers)/include
for where in ${@:-phone pc}; do case $where in
phone)  # the running virtual phone (tools/phone.py on)
    $(part ndk)/toolchains/llvm/prebuilt/linux-x86_64/bin/clang --target=x86_64-linux-android29 -O2 -fPIE -pie -nostartfiles -w -I$V $R/tools/ws1/cache.c -o $O/cache-android -ldl
    python3 $R/tools/ws1/cache_phone.py $O/cache-android $FILES;;
pc)     # the software driver of the tests, without its own store on the disk
    d=$(part lavapipe)/usr; gcc -O1 -w -I$V -o $O/cache-pc $R/tools/ws1/cache.c -ldl
    for n in 1 2; do MESA_SHADER_CACHE_DISABLE=true VK_DRIVER_FILES=$d/share/vulkan/icd.d/lvp_icd.json LD_LIBRARY_PATH=$R/build/linux-libraries:$d/lib/x86_64-linux-gnu DRIVER=libvulkan.so.1 $O/cache-pc $T/pc.bin $FILES; done;;
adreno) # Mesa's driver for an Adreno 810 (adr-make.sh first), no chip needed. Not Qualcomm's own driver
    I=$R/build/mesa/conda/include; gcc -O1 -w -DADRENO -rdynamic -I$V -I$I -I$I/libdrm -o $O/cache $R/tools/ws1/cache.c -ldl
    for n in 1 2; do DRIVER=$O/lib/libvulkan_freedreno.so LD_LIBRARY_PATH=$O/lib LD_PRELOAD=$O/lib/libfreedreno_noop_drm_shim.so FD_CHIP_ID=0xffff44010000 $O/cache $T/adreno.bin $FILES; done;;
esac; done; rm -r $T
