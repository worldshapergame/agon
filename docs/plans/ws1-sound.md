# WS1 — Sound (`src/audio/`, `native/audio/`, `mods/agon.base/sounds/`)

Owner: WS1. Step 9 of `docs/WORKSTREAMS.md` §4, for M2 to M5. Contract: `docs/ARCHITECTURE.md` §8.2 and §10.6. How mods write
sounds: `docs/MODDING.md` §3 and §11. **State: step 1 is done.** The mixer makes its samples and was tested without a loudspeaker.
Nothing uses it yet: `audio::play` and `audio::frame` still have neutral bodies, and Agon is silent.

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

**Files of mods** (`.ogg`, `.wav`): decoded once when a mod is loaded, into one pool of 32 MB; a voice then plays from it. Own
reader for `.wav`; `stb_vorbis` for `.ogg` (public domain, pinned like the others).

## 3. Steps

1. **Done:** `mixer.c` with a function that makes samples into a list instead of the loudspeaker, and its test. The function
   that opens the loudspeaker (`audio_open`) is written, but was never run.
2. The loudspeaker opens with the first sound, and is silent when Agon is not in front. `audio.goose`: `play`, voices, places, the settings. The buttons of the shell get a quiet tick, so that sound can be heard
   and tried before matter sends events.
3. The base sounds and tables, `on_hit` and `on_break` first (M3), then fire and phases (M4), circuits (M5).
4. Files of mods, together with WS2.

## 4. How it is checked

`tests/audio/mixer_test.goose`, without a loudspeaker, over the samples themselves:

- a tone of 440 Hz has 440 periods in a second, within one; a decay of 300 ms is silent after 300 ms; left is only left;
- 64 voices at full loudness never leave -1 to 1, and between two samples there is never a jump that no voice asked for;
- after the last voice everything is exactly 0;
- a sound that waits begins on time, and never when it was ended before;
- 3,000 damaged records (no numbers, endless ones, negative times) never give a number outside -1 to 1;
- 64 voices with four tones, noise and filter each need less than a tenth of the time they play, on one core of this computer
  (measured: 6.7 %; the test fails only above a quarter, because other programs may be running). A phone was not measured;
- 100,000 orders from one thread while another makes samples: those that did not fit are counted, and all voices end. That no
  order is read half written follows from how the ring is built; the test cannot show it.

On a phone: a row *Sound* on the page *Check this phone*: a short tone and the question whether it was heard. Nobody can hear
anything in the cloud, so how it **sounds** has to be judged by Philipi.
