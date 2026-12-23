#!/bin/bash
# adr.sh file.spv …: what these shaders cost on an Adreno 810, by Mesa's compiler (Turnip 26.3.3, built on 2026-12-23): instructions, registers, waves at once. AS=1 also shows the machine code.
K=$(cd "$(dirname "$0")" && pwd)
ADR=$K/lib/libvulkan_freedreno.so LD_LIBRARY_PATH=$K/lib LD_PRELOAD=$K/lib/libfreedreno_noop_drm_shim.so FD_CHIP_ID=${CHIP:-0xffff44010000} $K/adr "$@"
