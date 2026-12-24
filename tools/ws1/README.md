# Helpers of WS1 that are not part of the build

They find the project folder by themselves. First `mkdir -p /tmp/ws1`: pictures and reports go there.

| File | What it does |
| --- | --- |
| `checkpage.py name w h scale` | plays *Check this phone* to its end in a window and keeps three pictures and the report; 45 s. A phone: `name 1080 2400 3` |
| `startnow.py w h scale seconds name` | the start page: a picture and the lines of the log about speed |
| `firststart.py` | a first start in an empty folder: which files are there after some seconds |
| `phonecheck11.py file.apk`, `update11.py file.apk` | the real APK on the virtual Android 11 (`python3 tools/phone.py on android-11` first): new, or as an update |
| `early.py` | on the running virtual phone: a first start, left by Back in the first seconds, while shaders are made; how Android notes the end |
| `phonesound.py` | on the running virtual phone: when Android has the loudspeaker open for Agon: after a tap, behind another app, after a quiet minute |
| `phonebench.py` | on the running virtual phone: how long a first and a second start of an APK take until the page stands and moves, waits for shaders, times of the pictures, memory |
| `tickbench.py` | on the running virtual phone: *Check this phone* with several APKs in turns, 100 seconds for each. Beside each: how quick the computer was just before, and how much of it others took. Put old and new next to each other: `tickbench.py 1 old.apk new.apk older.apk new.apk` |
| `phonestart.py file.apk […] [--starts 2] [--wait 200] [--pictures folder]` | on the running virtual phone: a first start of each APK and a second one: seconds from *Start* to the rough view, to the first real picture and until it stands; the size of the store for finished shaders; pictures of both views, and how black six pictures after it are. Needs an APK that draws land |
| `cache.sh [phone] [pc] [adreno]`, `cache.c`, `cache_phone.py` | asks a graphics driver whether it hands back the shaders it has made: two runs, the second with what the first one got. On the virtual phone, on the software driver of this computer, and on Mesa's driver for an Adreno 810 (after `adr-make.sh`; that is not Qualcomm's own driver). On this computer's driver `world/bake` stops the program; the others run |
| `pages16b.py file.apk seconds picture` | the start page on the running virtual phone |
| `pkg3.py linux\|windows` | unpacks a PC package and plays its check to the end |
| `zoom.py`, `pair.py`, `worst.py`, `diff.py` | enlarge a part of a picture; the same part of two; where two differ most; what differs |
| `docblock.py` | after every change of `src/main/game.goose`: copies it into `docs/ARCHITECTURE.md` §10.7 |
| `adr.sh shader.spv` | what a shader costs on an Adreno 810: instructions, registers, waves at once; `AS=1` shows the machine code. Use `build/shaders/`, not `build/layouts/` |
| `adr.c`, `mesa-get.sh`, `mesa-build.sh` | what `adr.sh` needs: the small program, and how Mesa 26.3.3 (Turnip) was fetched and built. About 4 minutes on 4 cores: `bash tools/ws1/mesa-get.sh && bash tools/ws1/mesa-build.sh`, then `bash tools/ws1/adr-make.sh`; the result lies in `build/adreno/`, not in Git |
| `blocks.py as.txt` | that machine code in pieces between its jumps, with the cost of each |
| `parts_test.goose` | what each part of a tick costs, all ways in turns; how to run it stands in its head |
| `lists_test.goose`, `simcells.py`, `simfinal.py` | write out what lies in the cells of the solver scene, and count the work of one step from it |
| `traffic.py [tick …]` | from the same lists: megabytes that a step moves through memory, and waves of instructions |
| `same.py folder folder` | two versions of the solver: all particles at four moments, bit for bit, from the lists of each |
| `solver-b.patch` | the solver without stored mirror images: tried, right, not taken (`docs/plans/ws1-speed.md` §3). `git apply` brings it in |
