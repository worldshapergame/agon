# WS8 plan: packets, joining, coming back, the next host (steps 3 and 4)

Owner: WS8. Written before the code, 2026-12-23. Design: `docs/MULTIPLAYER.md` §5 to §10 and §15, `docs/ARCHITECTURE.md` §10.11 and §12; if this
file seems to say something else, they win.

## 1. What it does

One device hosts a world, up to seven others join it, also in the middle of the game. Only orders travel; every device calculates the
same world. A lost packet costs no time, a broken connection comes back by itself, a difference is noticed and repaired, and when the
host goes away the next one carries on.

| Part | Files | Built in |
| --- | --- | --- |
| Sockets, addresses, beacon, keys and encryption | `native/net/{net.h,socket.c,crypt.c}` | piece A |
| Handshake, packets, flows, speed | `src/net/{net,peer,flow,wire}.goose` | piece A |
| The state for somebody who joins, following, own commands | `src/session/join.goose` | piece B |
| Two and more real processes over a bad network | `tools/nettest.py`, `tests/net/peer.goose` | piece B |
| Only what is missing, near regions first; repair; back after a long break; the next host | same files | piece C |
| Mods as blobs; the sheets Play together and Join | `src/net/{blobs,sheets}.goose` | piece D, with WS2 and WS7 |

## 2. Two flows each way

Everything that must arrive is a **flow**: a row of bytes that only grows. Its pieces are confirmed by the other side and sent again if they
were lost. There are two in each direction, so there is one mechanism for all of it:

| Flow | Host → guest | Guest → host | How it is sent |
| --- | --- | --- | --- |
| **orders** | `TICKS`: the packed list of every tick | `INPUT`: own commands, packed like a list | at once, before anything else, each piece in two packets in a row, so one lost packet costs no time; the host takes three when more than one packet in 20 is lost |
| **parcels** | `STREAM`: the state, regions, check values, mods, names | `STREAM`: who I am, what I miss | once, as fast as the line allows without making it slow |

- An entry of a flow is its size and its bytes. The host has one flow of orders for all guests; a guest begins at the tick after its state.
- A parcel is one kind byte and its content. Parcels arrive whole and in order. An urgent one goes in front of those that have not begun yet.
- What everybody has confirmed is forgotten; at most the last 60 seconds of orders stay for somebody whose connection is broken.

## 3. Packet

At most 1,200 bytes. All numbers are little-endian; "whole" is a number of 1 to 10 bytes (`pack.goose`).

```
kind and version (1): version x 8 + kind      connection (8)      packet number, low 32 bits (4)      frames, encrypted      tag (16)
```

| Frame | Content |
| --- | --- |
| 1 `ORDERS` | place in the flow (whole), size (whole), bytes |
| 2 `STREAM` | the same for parcels |
| 3 `ACK` | newest packet number that came (whole), how many ms ago (1), up to which place all orders are here (whole), a list of bits for the packets before the newest (size 1, then 2, 8 or 64 bytes) |

A packet number is never used twice, so its number and the direction are the nonce. Old and repeated numbers are thrown away (a window of 1,024).
The host finds a guest by its connection, not by its address: when a valid packet with a newer number comes from another address, the guest
has moved there.

## 4. Handshake

| Step | Content | Why |
| --- | --- | --- |
| 1 hello | version, simulation id (16), hash of the guest's temporary key | filled up to 300 bytes, so that nobody can make the host send more than it gets |
| 2 retry | the host's temporary key, a cookie (hash of address, step 1, a secret, the minute) | the host remembers nothing yet: its temporary key comes from the cookie and the secret |
| 3 hello again | the guest's temporary key, the cookie | the address is real |
| 4 welcome | connection; encrypted: the host's own key, name of the world | from now on both have the keys |
| 5 first parcel of the guest | its own key with a proof, name, hash of the mods it has | the host knows a returning guest again |
| 6 answer | slot and right, or no and why; before that perhaps "the host is being asked" | |

- Keys: X25519 of the two temporary keys, and of the host's own key with the guest's temporary key, mixed with BLAKE2b over everything that was sent.
  Only the owner of the host's own key can calculate them.
- The guest's key is fixed (as a hash) before it sees the host's, so somebody in the middle cannot search for keys that give both sides the same
  **small picture**: 20 bits of the hash of both temporary keys.
- A link brings the host's own key; if another one comes in step 4, the guest stops and says so.
- Refused at step 1 with a reason: another version, another simulation, full, not open.

## 5. How fast

- Orders: after every second tick, on a fast line (round trip under 12 ms) after every tick. A guest sends a deed (a stroke begins, a shape, undo ...) in the
  frame it is made; walking, drawing and carrying go every second frame.
- A piece counts as lost when a packet three numbers later was confirmed and it is 8 ms later than usual, or after 1.25 round trips and 20 ms. If it turns up
  after all, it was only overtaken: then this device waits so much longer from now on (`patience`, slowly forgotten again). An answer that comes later still counts:
  the piece has arrived, and the round trip is measured with it. (Without that a line that becomes slower stays "lost" forever: found by `tests/net/wire`.)
- Parcels: only so many bytes are on their way at once (the window). It grows while the round trip stays within 15 ms of the shortest one seen, and
  shrinks when it is 40 ms longer or more than one packet in 20 is lost. At most 64 packets per frame and guest.
- `session::travel` gets the average delay and unevenness of the lists as they arrive; the clock of guests makes the reserve from it.

## 6. Joining

1. The host takes a snapshot at tick S: a save, as at any time (`ws8-saves.md`). It is the same file form, so nothing new has to be tested.
2. The snapshot goes to the guest as parcels. Piece B sends all of it. Piece C sends first what the guest needs to begin (session, matter, circuits, what
   belongs to no region, the regions near players), then the rest into the guest's own file, and leaves out what that file has already (same hash).
3. The lists since S wait at the guest. It opens the state and runs up to 8 ticks per frame until it is where it should be.
4. Only then its `Join` is ordered: it appears when it can act. (It is not in the world before; the others see its name in the list with "is coming".)

**Several at once** (`Session.images`, since 24 December; `tests/session/door_test.goose`). Whoever comes within 2 s after a snapshot gets the same one and runs the
lists since then. Whoever comes later gets a snapshot of its own, also while somebody on a slow line still reads an older one. At most 6 lie in the memory at once, and one
that nobody reads any more is let go. Before, everybody waited until the slowest had read to the end: 2.7 s on a good line, because a friend with 256 kbit/s was still reading.

**Repair.** A guest whose check value differs from the host's says so (parcel 4). The host sends the state of now, the guest runs on meanwhile, takes the
state when it is whole, and runs the lists after it once more. It ignores check values until then.

**The host goes back to a save point.** In the flow of orders stands an entry of 13 bytes that is no list: 255, the tick of the next list and how often this
world went back (`Session.age`). Every guest gets the state as if it joined. It reads no list of a world that it has not got yet, and leaves out
lists that are older than its state.

Parcels, first byte: 1 who I am (guest: key, proof, name), 2 wait, the host is asked, 3 come in (slot), 4 for the session, 5 no (why), 6 the tick of the
first list and `age`. For the session, second byte: 1 a part of a snapshot (64 KB), 2 a check value, 3 I can follow now, 4 I have another check value.

## 6b. The same mods, or not at all

`net` moves lists and files and does not know what they are; `mods` (WS2) knows it and does not know the network.

| Step | Host | Guest |
| --- | --- | --- |
| 1 | `set_manifest`: the list of its mods as bytes, on every device whenever the own set changes | the same call: so `net` knows the own list, too |
| 2 | after the guest has proved who it is: parcel 7, the list | equal to the own list, byte for byte: goes on at once. Else state `AskMods`, `manifest()` gives the host's list |
| 3 | `wanted()` tells `mods` which files guests ask for, `offer()` gives them; 64 KB per parcel, as fast as the line allows | `fetch(hash)` for each missing one; `arrived(hash, out)` when it is whole; `mods` compares the hash, because it is the one of the files inside |
| 4 | | asks the player, switches to the host's set, then `ready(world_hash)`; or `refuse()` |
| 5 | parcel 9 has the hash of the list, the world hash, and where this guest stands (§6c). Only if both are the host's own: slot, snapshot. Else "no" with a reason | |

- So a device with other mods never gets into a world: not when `mods` does nothing (it stays at the question), not when it calculated another hash, and not
  when the host changed its set in the meantime (it gets the new list instead).
- A file that is not what the list says: `mods` notices it after unpacking, asks for it again up to three times, then the guest leaves with a reason. (Until 0.0.14 `net` compared the bytes;
  but the hash in the list is the one of the files inside a mod.)
- **The last net:** a guest that needs the state again five times within two minutes calculates differently for a reason nobody has found. It leaves and says so,
  instead of playing on in a world that is not the others'.
- While playing: a new list goes to everybody, `manifest()` gives it, each says `ready`; `everyone_has(world_hash)` tells the host when `UseMods` can be ordered.
- **No tick with other data than the host's:** when `UseMods` ran and the guest has not read the new data yet, its ticks wait (`session::waits_for_data`). The host never waits. After 20 s the
  guest asks for the whole world once more: with two changes at once it may only have the second one, and the ticks between them cannot run then.

Parcels: 7 the list, 8 a part of a file (hash 32, size, place, bytes), 9 ready (hash of the list 32, world hash 8), 10 I miss this file (hash 32).
Limits: list 1 MB, one file 64 MB, 64 files on their way.

## 6c. When the host goes away, and coming back (`src/net/heir.goose`)

Both are the same thing: a guest that still has its world gets a new connection and goes on, without a new state.

**Where I stand.** With "I have the same set" (parcel 9) a guest says how far it is: the tick that ran last and the mixture of all orders up to there
(`Session.mix`), up to which tick it has lists, a mixture of those, and `age`. The host has the mixture of every tick of the last minutes. If all is the same and
no more than 30 seconds are missing, only the missing lists are sent. Otherwise the guest gets the state, as somebody new does. A guest is known by its key, so
it gets its old place back.

**The family.** Only if the rule `goes_on` is 1 (*Others may continue without me*; it starts at 0): the host tells every guest who else is here: place, key,
address, right, and a secret of this session (parcel 11). Without that no guest learns the address of another, and the world ends when the host goes.

| The host ... | What happens |
| --- | --- |
| leaves | It writes one more list, which it does not run itself: `NewHost`, `Leave`. It waits until everybody has confirmed that list, at most 0.6 s. Who runs it knows the new host |
| hands over and stays (*Take it back*) | The same with `NewHost` alone; it runs that list, too, and is a guest from then on |
| vanishes | After 5 seconds of silence the guests call the next one: the lowest place that has the whole world. Whoever is that waits for such a call. The secret of the session proves it. Two devices that have both lost the host are enough reason; one alone may just have lost its own line |
| vanishes, and only one guest was there | It waits for a minute like today, then it goes on alone. **Shorter, if it is certain:** when a game has crashed or was killed but its device is still on, the system of that device answers every packet with "nobody listens at this port" (ICMP). After 1.5 s of silence the guest lets its own system report such answers (`net_hear_refusals`: `IP_RECVERR` on Linux and Android, `SIO_UDP_CONNRESET` on Windows). Three of them and five seconds of silence: it goes on. A broken line of its own brings no such answer, so it still waits then. Some firewalls keep the answer back: then a minute, as before |

- Each candidate is called for 4 seconds, then the one after it. If the old host is heard again before somebody has answered, nothing happened.
- The new host first **gathers**, for at most 1.5 seconds: a guest that has newer lists than it hands them over (parcels 12 and 13). So nothing is lost that
  had reached anybody. Then it orders `NewHost` and `Leave`, and everybody goes on.
- Whoever has not come after 60 seconds leaves the world.
- The secret itself never travels in the open: the call has a mixture of it and of the caller's own temporary key. When somebody is sent away, the others get
  a new secret. When the owner sets `goes_on` back to 0, parcel 11 is one byte: forget what you know.
- Whoever is sent away or refused is out: it calls nobody and does not lead.
- Somebody who is behind gets the missing lists as fast as the line allows, not one packet per turn.
- What mods remember (`State`) goes to every guest every 1 to 10 seconds: §6e.

Parcels: 11 the family (nearby and ask 1, right for new people 1, secret 16, how many 1; per person: place, right, has the world: 1 each, key 32, address 18),
12 give me the lists after this tick (8), 13 the lists after this tick (8; then size and bytes of each).

## 6d. Files of pieces (`src/session/fetch.goose`)

`PlacePiece` names a piece by the first 8 bytes of its hash. The file travels to whoever lacks it, once.

| Who has it | What happens |
| --- | --- |
| Only the guest that places it | The host asks that guest (parcel 5), gets the file (6), checks the hash. The order waits in the host's inbox meanwhile; the guest's other orders go on |
| The host, not all guests | The host asks every guest "do you have this?" (7). A guest says yes (8), or asks for the file and says yes afterwards. The order waits until all have it: 2 seconds for a guest that does not answer, **up to a minute for one that is just getting the file**. The piece comes later then, but nobody stands still. Measured before with 2 seconds for everybody: a guest on a bad line stood still for 53 seconds because of a piece of 2 MB |
| A guest still lacks it when its tick comes | It waits with that tick, as for a missing list |
| Somebody **joins** while such an order is on its way | It gets the world before that order, and then waits for the file with the tick that needs it: on a bad line 2.7 s for 100 KB. Its own place in the world comes only after that tick. Until then everything it does is turned down on its own device, so the page *Joining* stays until the place is there ("Almost there") |
| Nobody (or it is no piece, or nothing came for 10 seconds) | The host puts the number 0 in its place. Nobody has number 0, so everybody refuses the order alike |

- A file goes in parts of 32 KB, at most 16 MB; the host takes at most 4 at the same time. Only from somebody who may build.
- Nobody keeps a list of who has what between connections: whoever connects again is asked again.
- A guest that gets the whole state again keeps its own files.
- Not used yet: `Person.body`, the look of a player, is a piece, too. Until somebody sets it there is nothing to fetch.

## 6e. What mods remember (`src/session/memory.goose`)

Only the host runs the world code of mods. What it remembers (`State`) lies in the world as sections that `session::keep` writes: `mod:<name>`, and `mods:at`
with the tick. A guest gets them with the state when it joins. After that it knows nothing new, so the next host would begin with an old State.

- Every 60 to 600 ticks the host makes a **round** (its bytes divided by 16, so about 1 KB/s for one guest; most mods remember little, then it is every second): the names of all its sections, and the bytes of those that somebody does not have yet. A section that the round
  does not name is gone. Nothing has changed: nothing is sent. Without mods with world code there is never a byte. And none while nobody may go on without the
  owner (`goes_on`) or keep a copy (`copies`), which is how every world starts. Once one of them is switched on, the next round has all that was missed.
- A guest takes a round only when it is whole, before a tick. So all sections are of the same tick.
- The next round begins when everybody has read this one. So a slow line makes State older for all, instead of never finishing.
- Whoever joins has everything from its state. Whoever came back, or has a new host, gets everything once more: the new host does not know what they have.
- **The host leaves on purpose** (`say_goodbye`, `give`): the next host gets a round at once, before the last list. It waits for it, at most 0.3 s, and at most
  1 s when a part is there already.
- **The host vanishes:** State goes back to the last round. That is 1 second for little and at most 10 seconds for much, plus the way. The world itself loses nothing.
- Names that belong to `session`, `world`, `matter` and `logic` are not taken from anybody.
- WS2 has to do nothing: after a change of the host its `is_another_world` sees another tick in `mods:at` and takes State from the world.

Parcel of the session: 9 a part of a round: size of the round, place of this part, bytes (64 KB at most). A round: how many sections; for each its name, then 0 (as
before) or its size plus one, and its bytes.

## 6f. Repair only what is wrong (`src/session/repair.goose`; half 1 is done, half 2 waits for WS4)

Until 24 December a guest whose world differed got the whole world again. Nearly all of it is right: usually one region differs. In two halves:

**Half 1 needs nothing from WS4.** The host leaves out what the guest has already.
1. The guest writes in parcel 4 what it has, at the tick in which it asks: for each region its key and its hash (`world::regions`), and the hashes of its files of pieces (`Session.pieces`). It keeps
   the bytes of these regions (`world::write`) until the answer is there. 16 bytes for each region: 145 regions are 2.3 KB.
2. The host takes the snapshot as now. For this guest the image has all entries of the index, but the bytes of a region or a piece are left out where the hash is the one that the guest has named.
   So this image is for this guest alone and is never handed to another (`Image.only`).
3. The guest puts its own bytes at the empty places and then opens the state as now. Two devices may write the parts of an equal region in another order: the hash of the content counts, not the bytes.
   If the state cannot be opened, or if a second difference comes within 10 s, the guest names nothing and gets everything.
4. Session, circuits and the **whole matter** still travel. So nothing can be wrong at the border between new and old. That two different regions have
   the same hash by chance does not happen: 64 bits.
5. The same list of hashes helps who comes back after a longer break, and who joins a world of which it has a copy.

**Half 2 waits for WS4:** the matter of single regions, `matter::write(m, only, out)`, as `world` has it. A state of 8,704 particles is 1.1 MB, more than most regions together, so with real
matter this half counts most. Matter moves over borders in every tick, so a region of matter is right only together with its neighbours: WS4 has to say how many rings of regions belong to it.

Check: `tests/net/repair_test.goose`: one shape of the guest is changed by hand: 328,512 bytes instead of 624,928, every tick after it equal; the same with a guest that kept other bytes than it has named.

## 7. Interfaces

The functions of the contract; between `session` and `net` those of §10.10 (`parcel`, `posted`, `take_parcel`, `take_packed`, `packed`, `receive`, `waiting`,
`enter`, `gone`, `travel`). `native/net/net.h` has one function per thing; C never blocks, never keeps memory of Goose, and names are looked up by a small thread.

## 8. Verification

| Test | What it shows |
| --- | --- |
| `tests/net/wire` | two ends in one program with a line that loses, doubles, delays and mixes up packets: both flows arrive whole and in order; changed, foreign, old and repeated packets are thrown away; 100,000 random packets never crash |
| `tools/nettest.py` | separate processes: a host and 1 to 7 guests, each behind a line with its own delay and losses. Joins in the middle, a line that breaks for 5 seconds and comes back from another address, leaving. All check values equal; measured: bytes per second, delay, milliseconds per frame |
| `tests/net/lan.py` | real processes in networks of their own on one machine (Linux: `unshare`, a switch, one cable for each device, real addresses 10.7.0.x). Cables are pulled out and put in again, one line is slow, one guest leaves and comes back, one is killed and starts again, one gets a new address, the host's own cable is out. `radio`: lines like Wi-Fi with phones: packets in bundles because a phone saves power, losses in bursts, gaps of 1.5 s. This is no radio: the numbers are assumptions |
| `tools/nettest.py --spoil` | the control: one guest changes one cell. It must be noticed |
| Later with piece C | killed host, repair, guests that come back after minutes with their own file |

## 9. What I need from others

| From | What | Until then |
| --- | --- | --- |
| WS1 | on Android the multicast lock while the page Join is open or a world is shared (permission is in the manifest); the event `Network` when Wi-Fi changes | the beacon may not be heard with the screen dimmed |
| WS2 | the manifest and the hash of the set (`set_manifest`, `ready`) | no mods: the hash is 0 on both sides |
| WS7 | the toolkit for the sheets | `net::join` with an address |
