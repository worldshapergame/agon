# Helpers of WS1 that are not part of the build

Written for one chat's folder. In another folder first: `sed -i "s#/workspace/chats/a5ef43ab8d5a74a400a2e6cd#$PWD#g" tools/ws1/*` and
`mkdir -p /tmp/ws1` (pictures and reports go there). Only `publish.py` was tried from here; the others ran from `/tmp/ws1`.

| File | What it does |
| --- | --- |
| `publish.py "message" [--dry]` | brings the sources of HEAD to this chat's branch on GitHub through the connected account; never forces; compares every check sum |
| `landclone.sh` | lands the committed branch from a second checkout, so that work goes on in the first one; log in `/tmp/ws1/land.log`, about 6 minutes |
| `checkpage.py name w h scale` | plays *Check this phone* to its end in a window and keeps three pictures and the report; 45 s. A phone: `name 1080 2400 3` |
| `startnow.py w h scale seconds name` | the start page: a picture and the lines of the log about speed |
| `firststart.py` | a first start in an empty folder: which files are there after some seconds |
| `phonecheck11.py file.apk`, `update11.py file.apk` | the real APK on the virtual Android 11 (`python3 tools/phone.py on android-11` first): new, or as an update |
| `pages16b.py file.apk seconds picture` | the start page on the running virtual phone |
| `pkg3.py linux\|windows` | unpacks a PC package and plays its check to the end |
| `zoom.py`, `pair.py`, `worst.py`, `diff.py` | enlarge a part of a picture; the same part of two; where two differ most; what differs |
| `docblock.py` | after every change of `src/main/game.goose`: copies it into `docs/ARCHITECTURE.md` §10.7 |
| `adr.sh shader.spv` | what a shader costs on an Adreno 810: instructions, registers, waves at once; `AS=1` shows the machine code. Use `build/shaders/`, not `build/layouts/` |
| `adr.c`, `mesa-get.sh`, `mesa-build.sh` | what `adr.sh` needs: the small program, and how Mesa 26.3.3 (Turnip) was fetched and built. Ready in `build/adreno/` of the first chat, not in Git |
| `blocks.py as.txt` | that machine code in pieces between its jumps, with the cost of each |
| `lists_test.goose`, `simcells.py`, `simfinal.py` | write out what lies in the cells of the solver scene, and count the work of one step from it |
