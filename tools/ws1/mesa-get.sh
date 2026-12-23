#!/bin/bash
# Builds only the Vulkan driver for Adreno chips (Turnip) and the layer that pretends one is there. For measuring shaders.
set -e
B=/workspace/chats/a5ef43ab8d5a74a400a2e6cd/build/mesa; cd $B
date -u +%T
curl -sL -m 200 -o mesa.tar.xz https://archive.mesa3d.org/mesa-26.3.3.tar.xz &
pip3 install -q --disable-pip-version-check --target $B/py meson ninja mako pyyaml packaging &
wait
python3 -I - <<'P'
# bison, flex, m4, libdrm out of conda-forge, unpacked into one folder
import json, urllib.request, zipfile, io, subprocess, pathlib, tarfile, re
base = 'https://conda.anaconda.org/conda-forge/linux-64/'
out = pathlib.Path('conda'); out.mkdir(exist_ok=True)
raw = subprocess.run(['sh', '-c', f'curl -s -m 100 {base}current_repodata.json'], capture_output=True).stdout
repo = json.loads(raw)
every = {**repo['packages'], **repo['packages.conda']}
for want in ('bison', 'flex', 'm4', 'libdrm', 'libpciaccess', 'glslang', 'spirv-tools', 'libstdcxx', 'libgcc', 'zlib', 'libzlib', 'libflex'):
    found = [(p['timestamp'], f) for f, p in every.items() if p['name'] == want and f.endswith('.conda')]
    if not found: print('no', want); continue
    name = max(found)[1]; print(name, flush=True)
    data = urllib.request.urlopen(base + name, timeout=90).read()
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for n in z.namelist():
            if n.startswith('pkg-'):
                subprocess.run(['tar', '--zstd', '-x', '-C', str(out)], input=z.read(n), check=True)
P
mkdir -p src && tar -xf mesa.tar.xz -C src --strip-components=1
date -u +%T; echo unpacked
