# Agon — Multiplayer

Binding design for **WS8 (Session, Multiplayer & Saves)**. It covers the session every world runs in,
the network protocol, joining and leaving, opening a world from a phone, and mods in multiplayer. The rules
that make the simulation equal on all devices are in `ARCHITECTURE.md` §11.

## 1. What is promised

1. **Phone and PC play together** in the same world. Android, Windows and Linux from the start.
2. **Any world can be shared at any time.** A single-player world is already a session with one player.
3. **Everyone has the same world, exactly**: edits, moving matter of every size, breaking solids, heat,
   circuits.
4. **Your own hands never lag.** Moving, looking and building react in the same frame.
5. **Low data use.** Players' actions travel, matter does not. A falling mountain costs nothing on the
   network.
6. **Join and leave at any moment**, also in the middle of a flood.
7. **Mods and packs just work.** Guests get the host's set.
8. **Simple.** Three taps to open a world, two or three to join, no account.

Target: 8 players; the protocol has room for 16.

## 2. The idea: the host orders, every device calculates

```
   guest (phone)                    host (phone or PC)                    guest (PC)
 ┌───────────────┐  my actions    ┌─────────────────────┐   my actions  ┌───────────────┐
 │ show at once  │ ─────────────► │ check, put in order,│ ◄──────────── │ show at once  │
 │ (preview)     │                │ give each a tick    │               │ (preview)     │
 │               │ ◄───────────── │ send the tick list  │ ────────────► │               │
 │ calculate     │  tick 5012: …  │ calculate the tick  │  tick 5012: … │ calculate     │
 └───────┬───────┘                └──────────┬──────────┘               └───────┬───────┘
         └──────────── same exact simulation, same input, same result ──────────┘
```

The host alone decides what happens and in which order; all devices calculate the consequences exactly
alike. The host never waits for guests.

**Five laws.** They hold in single player too:

1. **Only commands change the world.**
2. **The host gives every command its tick and its place in the order.**
3. **A tick depends only on the state before it and its commands.** No clock, frame rate, screen, camera,
   memory size or device type may influence it.
4. **What the graphics chip finds out takes effect exactly four ticks later, everywhere** (`ARCHITECTURE.md`
   §4.4): settled matter, places of pieces, cracks, sensors. Every device uses its own result, and it is the
   same. Nothing of this is sent.
5. **What a screen shows never changes the world.**

## 3. What each device does

| Job | Host | Guest |
| --- | --- | --- |
| Order commands, check rights | yes | no |
| Run `world.goose` of mods | yes | no (keeps a copy of its `State`, §9) |
| Edits, matter, solids, heat, circuits, everywhere | yes | yes, the same |
| Picture, sound, UI, `screen.goose` | own | own |
| World file | yes | yes while playing; kept afterwards only if the owner allows it |

Everyone calculates everything. That is the simplest rule, and it removes the need to agree about who has
what. The price is one budget for all: `limits.awake_matter` is set for the weakest device. It decides how
finely moving matter is calculated, not how much there may be (`ARCHITECTURE.md` §4.7).

## 4. Commands

A command is a small record of whole numbers. Sizes after packing. Those marked with * are measured (`tests/session/pack`), the others are
calculated. In a list one byte per player is added:

| Command | Bytes |
| --- | --- |
| Stroke: start / point / end (from a scratch to a mountain range: only the level differs) | 29* / 4* / 2 |
| Shape add, change, remove | 33* |
| Matter brush (pour, take, heat, charge, push) | 4 to 6 per point |
| Select; move, copy or delete a selection | 8 to 60; 20 |
| Place, move, pin, let loose or remove a piece; carry one: first, then 30 per second | 26; 4; 28*, 3* |
| Place or remove a part; wire; knob; use | 8 to 20; 6; 6*; 4 |
| Material value; new material; rule | 8; 20; 8 |
| Undo, redo; other values for an earlier stroke | 4; 14 |
| Pause, resume, one step | 1 |
| Player pose (30 per second): standing / walking and looking / the first one | 1* / 3 to 6* / 22* |
| Mod message, note, line of text, sound, ping | 12 to 160 |
| *Host only:* join, leave, new host, right, mod set, player moved, pin held at a voltage | 4 to 40 |

- What comes 30 times a second (pose, stroke point, carrying) says only how it differs from the last one, or from going on like the last one,
  whichever is shorter. So a steady walk costs less than a wild one. Places are rounded to 1/256 cell (0.2 mm) and looks to 1/4,096 turn (0.09
  degrees) for that; finer ones work, too, and take more bytes.
- Values are rounded **before** sending, and the preview uses the rounded values.
- Order inside a tick: results of tick − 4; joins, leaves, rights; commands by (player slot, number);
  commands of world code; circuits; matter (`ARCHITECTURE.md` §12.2).
- New things get their ids in command order. World code needs an id at once and gets a reserved one.
- **Only the action travels, never its result.** What breaks after a hit is calculated by everyone.
- A saved piece is named by its hash. The host orders the command only when it has the piece, and
  waits up to a minute for guests that are just getting it, so nobody stands still. A device that still lacks it then
  fetches it and waits as for a missing list.
- A command that is no longer possible does nothing, the same nothing everywhere.

## 5. Time

- **Tick** = 1/60 s with six matter steps. The tick number is the only clock of the world.
- The host runs ticks at a steady pace and sends the list of each tick, also if it is empty.
- A guest runs a little behind: travel time plus a small reserve against uneven arrival (2 ticks on a LAN,
  up to 8). It changes speed by at most 5 % to keep that reserve.
- **Missing list:** the guest waits. Its screen keeps drawing, moving and previewing; matter pauses and then
  catches up, up to 8 ticks per frame.
- **Few pictures a second:** the host does not wait for anybody. So below 30 pictures a second a guest that is behind has no
  fixed number of ticks per picture: it runs as many as are missing, for at most three times as long as everything else in the
  picture took, and never longer than 0.6 s. While it is behind it also waits for its chip inside a picture; without that only
  four ticks would fit into one in a world with loose matter (`core::LATE`).
- **Behind is said aloud:** from 2 seconds on "You are 6 s behind the others. What you see is old. This device is catching up.", with
  a new number every 5 seconds for as long as it lasts, beside the own name on the page *Play together*, and at the end "You
  have caught up again". If it gets no better: "This device is too slow for this world".
- **A slow device** first lowers the size of its inner picture. If matter itself is too much for it, it
  reports that, and the host lowers `limits.awake_matter` by command: everyone's moving matter gets a little
  coarser at the same tick. The host may instead set a lowest value; a device that cannot keep up with it
  falls behind and is told so. (Reporting it to the host is not built yet, being told is.)

## 6. Your own actions feel instant

| Action | At once on your screen | After the round trip |
| --- | --- | --- |
| Walk, fly, look | You move. Your device decides your place; the host checks speed and walls. | others see it |
| Sculpt, remove, smooth, place parts | drawn into the picture as a preview | matter reacts; the preview is replaced without a visible step |
| Paint, heat, charge, torch | brush, glow and sound | the matter itself changes |
| Move a selection or a piece | it follows the finger as a preview | it really is there |
| Buttons, knobs, sliders | position and value | the effect |

The round trip is the network time plus about 40 ms: about 50 ms on one Wi-Fi, 100 ms on a typical internet
way (calculated). Matter you push reacts after that time. That is the one honest limit of this design.

If the host refuses a command, the preview fades and a short text says why. Others appear with name, body and
brush ring, moved smoothly between poses.

## 7. Players far apart

Players may be thousands of kilometres apart. Commands and ticks do not change. Each device draws only what
is near its own player. Matter near the others is calculated too, inside the one budget, finer near each
player (`ARCHITECTURE.md` §4.7). Regions nobody is near lie in the world file of every device.

## 8. Joining a running world

| Step | What happens | Size (estimate) |
| --- | --- | --- |
| 1 Connect | versions, encryption, name; the host is asked if it wants to be | 1 KB |
| 2 Mods | compare sets, consent, fetch missing mods from the host (§12) | only what is missing |
| 3 Basics | seed, rules, changed materials, circuits, players | 10 to 100 KB |
| 4 Near regions | edits, pieces and stored cells near all players, yours first | 30 bytes per edit, 0.6 KB per brick |
| 5 Moving matter | awake and parked matter, solids in motion, results on their way, at tick **S** | 40 bytes per particle |
| 6 Catch up | the tick lists since S, as many per frame as §5 says | |
| 7 In | you appear; far regions follow in the background into your world file | a huge world: 10 MB and more |

- At 5 Mbit/s a small world (0.3 MB) takes under a second, a busy place (3 to 4 MB) about 6 seconds; on one
  Wi-Fi both are under a second (calculated).
- You can look around from step 4 on. Building opens at step 7.
- If something happens in a far region that has not arrived yet, its commands wait for it and that region is
  sent first.
- Regions the guest already has from last time are recognised by their hash and not sent again.
- The game of the others does not stop. Joining uses spare bandwidth only.
- A broken connection is kept for 60 seconds. Coming back costs only the missed ticks.

## 9. Leaving, and when the host goes

- **A guest leaves:** its body disappears, its work stays.
- **The next host** is always known: the connected guest in the lowest slot that has the whole world.
  Because every guest calculates everything, it already has all but one thing: the `State` of world code.
  Every 1 to 10 seconds (often if it is little) the host sends to all guests what has changed in it, if the owner has allowed one of the
  two things below (`src/session/memory.goose`).
- **The host leaves or its phone goes to the background:** it finishes a tick, sends the newest `State` and
  says "from tick T on, it is you" (`NewHost`). Players see "Ana is hosting now". Without a suitable guest
  the world pauses for up to 60 seconds.
- **The host vanishes:** after 5 seconds the next host takes over from its own last tick. World code goes
  back at most 10 seconds; the world itself loses nothing that had reached a guest. At least two devices must
  have lost the host: one alone may only have lost its own line. If only one guest was there, it waits for a
  minute and then goes on alone. It does not have to wait if the host's device itself says that no program
  listens there any more (the game crashed, or the system ended it): then it goes on after five seconds, too.
- **Somebody comes back:** a device is known by its key, so it gets its old place and its old role. If it has
  missed no more than 30 seconds, it goes on in its own world and only gets what is missing.
- **Whoever the host sends away** does not go on, not even alone, and does not learn where the others are.
- **There is no meeting server** (§15): the guests must be able to reach each other: in the same network they
  can, over the internet only if their routers let them.
- **Whose world is it?** The owner's. When the owner comes back, **Take it back** returns the newest state
  to the owner's save. Copies on other devices are removed at the end unless the owner allowed them.

The owner chooses once per world: *Others may continue without me* and *Others may keep a copy*. Both start
at no. They are the rules `goes_on` and `copies` (0 or 1). While `goes_on` is 0, no guest learns the address of another, and
the world ends for everybody when the host goes.

## 10. Staying exactly equal

1. **Self-test** at first start and after a driver change (`ARCHITECTURE.md` §11). A device that fails plays
   alone and cannot join; it is told why.
2. **Check value** every 30 ticks: four sums over the state (edits and bricks; moving matter; solids;
   circuits), independent of any order. The host's values travel with the tick lists (32 bytes).
3. **Repair.** If one differs, only that part is compared region by region and only what differs is sent,
   exactly. The player may see a tiny jump; the others see nothing.
4. **Find the cause.** A difference is always a bug. The device writes a report (tick, part, driver, last
   orders) that `tools/replay.py` runs again.

## 11. Electricity and logic

Circuits are solved on every device for the whole world with exact operations. Sensors and wires read matter
with the delay of four ticks, everywhere alike. Heaters, motors and lamps act in the same tick everywhere.
None of this needs network traffic, however long it runs. Buttons and levers used by players are commands.

## 12. Mods and packs

**Everyone in a session has the same set, in the same order, with the same shared settings, and it
comes from the host.**

1. The host sends its list: id, version, hash, size, order, conflict choices, *for everyone* settings.
2. The guest fetches missing ones **from the host**, checks the hash and keeps them in the store.
3. **Consent.** Before joining, one page shows what will be used:

   ```
   Philipi's island uses 5 mods. 2 are new to you (0.4 MB).
      Honey · Geyser · Ice brush · Pond · Night vision
      Night vision uses its own graphics code.
                                             [ Not now ]   [ Join ]
   ```

   Mods that change the engine get their own warning and are never accepted silently. "Always trust
   mods from Philipi" can be ticked for normal code mods, not for engine patches or graphics code. A
   host is known by its key, because a name is easy to copy; the page *Packs* takes the trust back. When every file is already on the device and nothing needs a
   warning, there is no question.
4. The guest's game switches to the host's set, compiles what is needed, and joins. When the guest leaves,
   its own pack comes back. Fetched mods are not added to *My mods* unless the guest taps **Keep**.

Details:

- **What has to match** is the *world hash*: data that belongs to the world, matter hooks, world patches
  (`MODDING.md` §21).
- **Personal screen mods** (theme, language, controls, sounds, night vision) may stay on if the host allows
  them, which is the default.
- **World code runs only on the host.** An unfair change on a guest's device has no effect.
- **Changing mods while playing.** The new set is sent, everyone prepares it in the background, then all
  switch at the same tick (`UseMods`). A new permission asks for consent again. **Building mods together**
  is this same mechanism.
- World code that floods the network is slowed to its budget: calls that repeat are merged, the newest value
  wins.

## 13. Roles, undo, keeping the peace

| Role | May |
| --- | --- |
| **Owner** | everything, also when someone else is hosting |
| **Builder** | build, paint, place parts, wire, change knobs, own undo |
| **Player** | walk, carry loose pieces, use buttons and doors |
| **Watcher** | look |

- Roles are data (`rules/` `roles`), so mods and owners can refine them: no plasma torch, no change of
  other people's work, limited to an area.
- **Undo is personal.** It undoes *your* last action, never someone else's. If others changed the same place
  since, it says so and asks. For matter that has moved on, undo removes what your action added and restores
  places nobody touched since.
- **The owner's tools** (long press on a name): change role, remove, block for this world, **undo everything
  by this player**, jump to them. A save point every 5 minutes for the last hour: **Go back to 15:35**.
- No public list of worlds, no text or voice chat. A ping (hold a spot with two fingers, middle click on a
  PC) shows others where to look.

## 14. Host and join: the screens

Built with WS7's UI toolkit, one sheet, the same on phone and PC. Quick menu → **Play together**.

**Open: three taps** (menu, Play together, Open this world to others):

```
┌────────────────────────────────────────────────┐
│  Playing together                            ✕ │
│   Address  192.168.1.20               [ Copy ] │
│  People nearby can see this world       [on ]  │
│  Ask me before someone joins            [on ]  │
│  New people may        ( Watch  Play  Build )  │
│ ────────────────────────────────────────────── │
│   Philipi   host                               │
│   Ana       builder       12 ms            ⋯   │
│   Ben       player        48 ms            ⋯   │
│                             [ Stop sharing ]   │
└────────────────────────────────────────────────┘
```

**Join: three taps**, or two from the start screen:

```
┌────────────────────────────────────────────────┐
│  Join                                        ✕ │
│  Nearby                                        │
│   ▣  Philipi's island      2 of 8 · 5 mods     │
│   ▣  Lava lab  (PC)        1 of 8              │
│  [ Address: 192.168.1.                      ]  │
│  Played before                                 │
│   ▣  Ana's castle          not open now        │
└────────────────────────────────────────────────┘
```

- **Nearby** fills itself on the same Wi-Fi or on a phone's hotspot, without internet.
- **One field** takes an address. It begins with the first three numbers of the own network, so often only the last one is missing. There are no codes (§15).
- **Blue is only the next step**: *Join dunes*, *Join this address*, *Let in*, *Go to Ana*, or *Open this world to others* when there is nothing to join. The way back
  and the end of something (*Back*, *Leave*, *Stop sharing*) are quiet, below the page, always at the same place.
- **A silent line is said aloud**: after 3 seconds "No answer from the host. Waiting for 57 s more" (or "This device is in no network."), again every 15 seconds, beside
  the name on the page, and "The connection is back".
- **A link** (`agon://join/…`) opens the game and joins directly. On a PC, `agon --join CODE` and
  `agon --host FILE`.
- **Ask me before someone joins** means somebody new. Whoever was let in once comes back without a question as long as this world is shared: after a broken
  line, after a restart of Agon, or when somebody else has become the host. *Send away* takes that back.
- ***Others may continue without me*** stands on the same page, only for the owner, and starts at no (§9).
- There is no QR code: people in one room see the world in the list, people elsewhere get a link.
- While sharing, a small badge with the number of players sits on the status pill.
- **Plain messages:** "Philipi has a newer version of Agon (0.6.2). Update to join." · "This Wi-Fi does not
  let devices talk to each other. Open a hotspot on one phone." · "Philipi said not now." · "Agon has no codes.
  Type the address that the host reads on its own page."

## 15. Network protocol

One UDP socket per device, IPv6 and IPv4, implemented in `native/net/` (sockets, encryption, beacon)
and `src/net/` (everything else, in Goose).

**Packet** (at most 1,200 bytes so that it is never split):

| Bytes | Field |
| --- | --- |
| 1 | kind (hello, retry, welcome, data, close) and protocol version |
| 8 | connection id, random, given by the host; stays valid when the phone changes from Wi-Fi to mobile data |
| 4 | packet number (low 32 bits of a 64-bit counter) |
| … | encrypted frames (XChaCha20-Poly1305; nonce from direction and full packet number) |
| 16 | authentication tag |

**Frames** inside a data packet:

| Frame | Direction | Content | Delivery |
| --- | --- | --- | --- |
| `TICKS` | host → guest | lists of the newest ticks with check values, plus older ones not yet confirmed (up to 600 bytes) | repeated until confirmed; one lost packet costs no time |
| `INPUT` | guest → host | own commands with sequence numbers | repeated until confirmed |
| `ACK` | both | newest tick or input received, bit list of the last 64 packets, time stamps | each packet |
| `STREAM` | both | piece of an ordered, reliable stream: join data, regions, mods, `State`, repairs | resent if lost, paced |
| `NOTE` | host → guest | its newest tick, four times a second, so that a guest knows how far it is behind while the lists are still on their way | newest wins |

- **Rate:** 30 packets a second each way with two ticks each; 60 on a LAN. `STREAM` fills what is left and
  backs off as soon as delay grows, so a download never causes lag.
- **Handshake:** hello (version, temporary key, join token) → retry with a cookie, so that forged senders
  cannot cause work → hello with cookie → welcome (temporary key, proof with the host's own key, mod list
  hash). Keys: X25519, mixed with BLAKE2b. Library: Monocypher.
- **Trust:** a link carries the host's public key, so nobody can step in between. For *Nearby* and for a typed address, both screens show the same small picture during the question
  "Ana wants to join".
- **Must be equal to play together:** protocol version, *simulation id* (hash of all simulation code and
  shaders, `ARCHITECTURE.md` §9.2) and mod world hash. Phone and PC builds of one version have the same
  simulation id.
- **Every value from the network is checked** (range, length, right) before use. A malformed packet is
  dropped; a guest that keeps sending them is disconnected.

**Finding each other**

| Way | How | Needs |
| --- | --- | --- |
| Nearby, hotspot | the host sends a small UDP beacon every second to the local network | nothing |
| Address | type `192.168.1.20` or a host name | reachable address |
| Over the internet | the same address way, with the address that the host's router has outside | the host lets UDP port 41720 through its router, or both are in the same private network (VPN) |

**There is no extra server.** Philipi decided this on 2026-12-24: the device of the host does the part of the meeting itself, and players join the host's address. So
friends can play, nothing has to be rented, and no third machine stands in between. The price: a home router keeps strangers' packets out, so over the internet
the host has to open the port once. A rented server that lets two such routers meet (codes, links, a relay) may come later, for playing with people who are not friends;
`tools/relay/` stays empty until then.

**Phone specifics (WS1 provides, WS8 uses)**

- Manifest: `INTERNET`, `CHANGE_WIFI_MULTICAST_STATE` (hear beacons), `ACCESS_NETWORK_STATE`, `WAKE_LOCK`
  (low-latency Wi-Fi while in a session). None of these shows a question, and the game asks for no other.
- Android 17 with target SDK 37 or newer asks before using the local network (`ACCESS_LOCAL_NETWORK`). Agon
  targets 36 for now.
- In the background, Android stops the game's network soon. That is why hosting is handed over (§9).

## 16. Budgets

Calculated with the sizes above, to be verified with real devices:

| Budget | Value |
| --- | --- |
| Guest, download, 8 players: some building / all building without pause | ≤ 8 / ≤ 16 KB/s |
| Guest, upload | ≤ 3 KB/s |
| Host, upload to 7 guests, typical / worst | ≤ 60 / ≤ 110 KB/s |
| Extra for joining | only spare bandwidth |
| CPU for session and network | ≤ 0.7 ms per frame |
| GPU for matter | the one matter budget (`PLAN.md` §5.1), shared by all places where something moves |

Measured so far (2026-12-23, `tools/nettest.py`, 8 processes on one PC, everybody walks, looks around, draws and builds; with the heads of UDP and IP): a
guest gets 4.7 to 9.6 KB/s (with the world that it joined) and sends 2.4 to 2.8 KB/s. On a fast line in the same network that is up to 3.7, because it sends 60 packets per second
there instead of 30, and each costs about 65 bytes before anything is in it. The host sends about 50 KB/s to seven guests; 0.16 to 0.24 ms per frame for
the network on the host (debug build, 8 programs on 2 cores). Not yet with real devices.

For comparison, a published account of a destruction game with multiplayer (Teardown, 2026) uses about
1 Mbit/s per guest for object states, and found that sending the voxel data itself "completely choked the
connection". Agon avoids both.

## 17. Session and saves

- **World file** (`.agon`) and **snapshot** are the same data (`ARCHITECTURE.md` §12.4): exact, in checked
  chunks, first to a temporary file, then renamed. Used for saves, joining, save points, engine restarts by
  patches and tests.
- **One chunk per region.** Only changed regions are written again, and far regions stay in the file and out
  of memory. So saving costs what changed, not what exists.
- **Autosave** every 60 seconds while something changes, and always when the app loses focus.
- Older files are converted on load; a damaged chunk loses only its region, and the previous autosave is kept.

## 18. How it is tested

Session and network run without a window; matter runs on the software GPU (`ARCHITECTURE.md` §9.4). So
several players run on one machine, in every build:

| Test | What it proves |
| --- | --- |
| `tools/nettest.py` | One host and 2 to 7 guests in separate processes, scripted building and breaking, random joins and leaves, delay 0 to 300 ms, loss 0 to 20 %. All check values equal. About one minute per run. |
| Replay | A recorded session gives the same hashes on Linux, Windows and Android. |
| Join at random ticks | of a recorded flood; equal from the first calculated tick. |
| Hostile packets | never crash and never change the world. |
| Handover | Kill the host at random ticks; the session continues. |
| Real network | Phone host with PC guest and the other way round; Wi-Fi, hotspot, mobile data, switching in the middle. |
| Mods | Guests with none, some and other versions of the host's mods; changes while playing. |

| Milestone | Multiplayer works when |
| --- | --- |
| M0 | The session runs commands and ticks for one player; two processes exchange encrypted packets |
| M1 | Replays are exact; phone and PC on one Wi-Fi see each other's hands and shape edits |
| M2 | Host and join screens, joining mid-game, roles, personal undo, pack sync for data mods |
| M3 | Internet with an address, without an extra server (§15); players 1,000 km apart; reconnect; code and shader mods sync |
| M4 | Moving matter of every size and breaking solids are equal on phone and PC for 10 minutes; joining into a flood; repair |
| M5 | Circuits, world code, handover of the host, going back in time |
| M6 | 8 players for 30 minutes, phone hosting, within budgets; crash takeover; all messages checked |

## 19. Tested during planning, and still open

| Question | Result |
| --- | --- |
| Can one solver handle water, elastic solids and sand together? | Yes, 25,536 particles, three seconds (`docs/plans/ws4-solver-prototype.md`). |
| Can the GPU calculate with normal decimals and still be equal everywhere? | Yes, if they are strict: stored and summed as whole numbers, only `+ − ×`, rounded one by one. A software GPU, gcc with three settings and clang for emulated arm64 gave the same bits. Without the exact pass they differ after one or two ticks. |
| Are decimals on the CPU equal? | Yes for `+ − × ÷` and square root, if fused multiply-add is off and no invalid number occurs. |

Open, in this order: the hashes on **real phone and PC GPUs** (WS4 step 1), two levels side by side (WS4
step 2), blocks and bonds (WS5 step 1), and real network behaviour.
