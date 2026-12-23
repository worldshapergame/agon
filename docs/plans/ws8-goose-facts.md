# WS8: what Goose v2026.6 gives sessions, networking and saves

Facts only, written on 2026-12-23 before WS8 could read `docs/ARCHITECTURE.md`. There is no design here: no wire
format, no save format, no interfaces. Those come from `ARCHITECTURE.md` and `MULTIPLAYER.md`. If this file seems to
say something else, they win.

## Facts

Sources are files of `aardappel/goose` at tag `v2026.6`. The Linux build used here has the published SHA-256
`76a4b32b…3702640b`.

| Fact | What it means for WS8 | Source |
| --- | --- | --- |
| The standard library has no networking. | Sockets need the C layer in `native/net`. | `docs/stdlib.md`, os |
| Only scalars, flat fixed-size structs, slices and a byte builder cross to C. C may not keep a borrowed argument. C called from Goose may not call back into Goose. | The C layer is polled: Goose asks for the next packet and C appends it to a builder. No callbacks. | `docs/reference.md` §24 |
| `write_file_atomic` flushes to disk, then renames. A crash leaves the old file or the whole new one. | Safe for complete save files as it is. | `docs/stdlib.md`, os; `src/runtime/runtime_os.h` |
| `append_file` and `write_file` never flush to disk. | An appended edit list survives the app being killed. To survive a power loss it needs a flush function in the C layer. Each record needs a length and a checksum either way. | `src/runtime/runtime_os.h`, `gs_os_put_file` |
| `read_file(path, offset, max, out)` reads one range, and opens the file again on every call. | Far regions can be read from the file piece by piece. Many tiny reads would be wasteful. | `docs/stdlib.md`, os |
| `binary` reads are checked: a short or broken packet gives `false`, not a crash. | Use it for everything that comes from the network or a file. | `docs/stdlib.md`, binary |
| `from_bytes` proves that data is safe to use, not that it is unchanged. | Saves and transfers need their own checksum. | `docs/reference.md` §23 |
| Unsigned numbers wrap in every build. Signed overflow wraps in release and stops the program with `--debug`. | A debug build stops at an overflow instead of drifting away from the others. | `docs/reference.md` §3 |
| Every growable array lives on a stack chosen by the compiler, with 2 GB of address space reserved for each by default. `goose build --stacks` reports the number, `--stack-reserve` changes the size. | The test below takes 7 of them. Phones have less address space than PCs, so the full game's number must be checked on a phone. | `docs/reference.md` §4, `goose help build` |
| `random_bytes` is cryptographically secure, `rng` is not. | Session keys and join secrets come from `random_bytes`. | `docs/stdlib.md`, os |

## Real run: one host and two clients as separate processes

`tests/net/two_process_probe/` is a toy, not Agon code. The host puts commands in order, every process runs the same
whole-number simulation (4,096 cells, 600 ticks at 60 per second), and only commands cross the network. Every process
folds its whole state into a running checksum after each tick, and the host compares it every 60 ticks.

Run it with `GOOSE=/path/to/goose python3 tests/net/two_process_probe/run.py`. It takes about 15 seconds.

| Case | Result, the same in both runs |
| --- | --- |
| Clean session | All checksums equal |
| 10% packet loss both ways, one client gone for 2 s and back on another port | All equal |
| Client killed with SIGKILL, half a record added to its log, restarted from its save | Half record found and dropped, 109 logged ticks replayed, all equal |
| Client joins after 5 s, debug build against a release host | All equal |
| Control: one client changes one cell at tick 300 | Caught at every check from tick 300 on (5 of 10), the other client stays equal |

Not covered: phones and ARM, Windows, a real network, finding a host, mods, Agon's matter. The late client replayed
every command from tick 0. It did not receive a snapshot, which a long session will need.

Two things the test had to get right, and the real plan must too:

- A player is known by an id, never by an address. After the break the client came back on another port.
- A restarted client catches up before it sends new commands. Otherwise it reuses sequence numbers that the host has
  already accepted from its earlier life, and the host drops the new commands as repeats.
