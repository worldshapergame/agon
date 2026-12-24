# WS1 — Sound (`src/audio/`, `native/audio/`, `mods/agon.base/sounds/`)

Owner: WS1. Step 9 of `docs/WORKSTREAMS.md` §4, for M2 to M5. Contract: `docs/ARCHITECTURE.md` §8.2 and §10.6. How mods write
sounds: `docs/MODDING.md` §3 and §11. **State: steps 1 and 2 are done.** Buttons tick, the end of *Check this phone* chimes, and what
world code plays (`audio::play`) has a place. Matter and circuits are still silent: `frame` does not read their events yet.

## 1. What the player hears

- **Matter sounds like itself.** What is hit rings by its size, stiffness and density: a small steel rod high and long, a big
  oak trunk low and short, rubber hardly at all. Breaking, crumbling, splashing, burning, boiling and freezing have a sound too.
- **Where it happens.** Nearer is louder, left is left. Behind the player it is a little duller.
- **Circuits:** a switch clicks, a motor hums higher the faster it turns.
- **Many things at once stay clear.** A thousand grains are one rustle, not a thousand clicks, and nothing ever crackles.
- **Settings:** *Everything* and *Effects* (`sounds/volume`). On a phone Agon is silent when another app is in front.

## 2. How it is built

| Part | What it does |
| --- | --- |
| `native/audio/mixer.c` | Opens one SDL3 audio stream, 48 kHz, stereo, 32-bit decimals. SDL calls it from its own thread; there it makes the samples of at most 64 voices. No memory is asked for, nothing waits. |
| The loudspeaker, same file | A small thread opens it with the first touch or sound, so that no picture waits, and closes it after 60 quiet seconds or 0.3 s behind another app. Pausing it as SDL does would only play silence, and the hardware would stay awake. Without a loudspeaker orders are thrown away, and one is looked for again every 10 s. |
| The way between both | One ring of 256 orders, written only by the game and read only by the mixer: *begin* (whole record), *change* (loudness, side, pitch, filter), *end*, *end all*. When it is full an order is dropped and counted. |
| `src/audio/audio.goose` | Turns events into voices, once per frame. Knows which voice belongs to what, how far away it is, and which ones matter most. |
| `mods/agon.base/sounds/` | The sounds and the tables `on_hit`, `on_break`, `on_fire`, `on_phase`, `on_signal`, `on_touch`: recipe or part → sound. |

**One voice** is a flat record of 64 bytes, the same in Goose and C:

| Fields | Meaning |
| --- | --- |
| `id` | to change or end it later; the same `id` again takes the place of the old sound |
| `wave`, `noise`, `colour` | sine, triangle, saw or square; how much of it is noise; white, pink or brown |
| `pitch`, `glide` | in Hz, and octaves per second |
| `ring` | 0: one tone. 1 to 4: the four strongest tones of a bar, a plate, a bell, a pot, each shorter the higher it is |
| `attack`, `hold`, `decay` | seconds; `hold` below 0: until *end* |
| `low_pass`, `sharp` | the filter that makes things dull, and how much it stresses its edge |
| `loud`, `side` | 0 to 1, and -1 (left) to 1 (right) |
| `wait`, `file` | seconds until it begins, at most 1; and room for the files of mods |

The sum goes through a soft limit, so loud never becomes noise. A voice that ends or changes its loudness does so within 5 ms,
never at once: a jump is a click.

**From an event to a voice.** `Hit { at, recipe, force }`: pitch from the speed of sound in the material (stiffness and density of
the recipe) and the size of the piece, loudness from the force, decay from its damping. Events of one frame that are near each
other and of one kind become one voice, with their energies added. At most 8 new voices per frame. When more than 64 are wanted
the quietest one ends.

**A sound with a place** (`heard` in `audio.goose`): half as loud at its `reach` (4 m, if it does not say another), weaker by `reach / (reach + distance)`;
to the side by at most 0.85, so that no ear is ever quite empty; duller with the distance (from 10,000 Hz on at 60 m) and by up to 40 % from behind;
later by the time sound needs, at most 1 s. Equal sounds within a metre become one. What is weaker than 0.002 is not begun. While it sounds it moves with the
player. A slider in the middle is a quarter of the strength, which the ear takes for about half. *Effects* counts for sounds with a place, *Everything* for all.

**Files of mods** (`.ogg`, `.wav`): decoded once when a mod is loaded, into one pool of 32 MB; a voice then plays from it. Own
reader for `.wav`; `stb_vorbis` for `.ogg` (public domain, pinned like the others).

## 3. Steps

1. **Done:** `mixer.c` with a function that makes samples into a list instead of the loudspeaker, and its test.
2. **Done:** the loudspeaker opens with the first touch and is closed when Agon is not in front. `audio.goose`: `play`, `touch`, places, the settings. The buttons
   of the shell tick (`tap`), the end of *Check this phone* chimes, and its report names the loudspeaker. The sounds are in the code (`BASE`) and in
   `mods/agon.base/sounds/base.json`, the same in both, until `data` can read files.
3. The base sounds and tables, `on_hit` and `on_break` first (M3), then fire and phases (M4), circuits (M5). To mind then: a sound without an end (a motor) has to begin again when
   the loudspeaker was missing at its beginning, and `describe` for `Sound` belongs to it (`data::Unit` has no Hertz yet: request to WS2).
4. Files of mods, together with WS2.

## 4. How it is checked

`tests/audio/mixer_test.goose`, without a loudspeaker, over the samples themselves:

- a tone of 440 Hz has 440 periods in a second, within one; a decay of 300 ms is silent after 300 ms; left is only left;
- 64 voices at full loudness never leave -1 to 1, and between two samples there is never a jump that no voice asked for;
- after the last voice everything is exactly 0;
- a sound that waits begins on time, and never when it was ended before;
- 3,000 damaged records (no numbers, endless ones, negative times) never give a number outside -1 to 1;
- 64 voices with four tones, noise and filter each need less than a tenth of the time they play, on one core of this computer
  (measured: 7 %, counted in processor time, so other programs do not matter much; the test fails above a quarter). A phone was not measured;
- 100,000 orders from one thread while another makes samples: those that did not fit are counted, and all voices end. That no
  order is read half written follows from how the ring is built; the test cannot show it.

`tests/audio/sound_test.goose`, over the orders: side, distance, delay, joining, the eight loudest, turning around, leaving a world, the slider *Effects*.

`tests/audio/game_test.py`, the real game in a window, with SDL's driver that writes a file instead of playing: nothing is open before the first touch; three taps are three
ticks of 48 ms with nothing between; a hidden window closes the loudspeaker; the next tap opens it again; *Everything* at 0 is silent; and a computer without sound plays on.

`tools/ws1/phonesound.py`, on the running virtual phone, asks Android who has the loudspeaker: nobody before the first touch, Agon after it (open after 83 to 1,032 ms, in
its own thread), nobody behind another app and after a quiet minute.

On a phone the report of *Check this phone* has a line *Sound* with the driver, its speed and how long it took to open. Nobody can hear
anything in the cloud, so how it **sounds** has to be judged by Philipi.
