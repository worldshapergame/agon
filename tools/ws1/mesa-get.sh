#!/bin/bash
# Builds only the Vulkan driver for Adreno chips (Turnip) and the layer that pretends one is there. For measuring shaders.
set -e
B=$(cd "$(dirname "$0")/../.." && pwd)/build/mesa; mkdir -p $B; cd $B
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
    found = [(f.endswith('.conda'), p.get('timestamp', 0), p['build_number'], f) for f, p in every.items() if p['name'] == want]
    if not found: print('no', want); continue
    name = max(found)[3]; print(name, flush=True)
    data = urllib.request.urlopen(base + name, timeout=90).read()
    if not name.endswith('.conda'):                       # flex exists only as the older kind of package
        subprocess.run(['tar', '-xj', '-C', str(out)], input=data, check=True); continue
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for n in z.namelist():
            if n.startswith('pkg-'):
                subprocess.run(['tar', '--zstd', '-x', '-C', str(out)], input=z.read(n), check=True)
P
mkdir -p src && tar -xf mesa.tar.xz -C src --strip-components=1
date -u +%T; echo unpacked
