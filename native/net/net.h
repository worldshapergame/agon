// native/net/net.h (WS8): sockets, addresses and keys for src/net/wire.goose. Everything else of the network is Goose.
// Plan: docs/plans/ws8-packets-and-joining.md. Included by native/abi.h; the rules there hold: nothing blocks, nothing of Goose is kept.
#pragma once
#pragma pack(push, 1)
typedef struct { uint8_t ip[16]; uint16_t port; } NetAddress;          // net::Address: IPv6, or IPv4 as ::ffff:a.b.c.d
typedef struct { uint8_t bytes[64]; } NetMix;                          // net::Mix
#pragma pack(pop)

// ── Sockets ─────────────────────────────────────────────────────────────────────────────
int32_t net_open(int32_t port, bool beacon);                           // UDP for IPv6 and IPv4; port 0: any. `beacon`: IPv4 only, shares its port, may shout to everybody. -1: no
int32_t net_port(int32_t socket);
void net_close(int32_t socket);
bool net_send(int32_t socket, const NetAddress *to, Bytes bytes);      // false: the line is full or there is none
int32_t net_receive(int32_t socket, NetAddress *from, Out out);        // bytes of the next packet; -1: none is waiting
void net_hear_refusals(int32_t socket, bool on);                        // whether the system tells when a device answers "nobody listens at this port". Off at first: it disturbs sending to others
int32_t net_refusals(int32_t socket, const NetAddress *of);            // how many such answers this address has given since the last question
bool net_shout(int32_t socket, int32_t port, Bytes bytes);             // to everybody in all networks this device is in
void net_own_addresses(Out addresses);                                 // NetAddress of every network card that is up, port 0

// A name becomes addresses in a thread of its own, because that can take seconds. Numbers are answered at once.
int32_t net_look_up(Bytes name, int32_t port);                         // the number of the question
int32_t net_found(int32_t question, Out addresses);                    // 0: still looking; -1: there is no such name; else how many

// ── Keys: X25519, BLAKE2b, XChaCha20-Poly1305 from Monocypher ───────────────────────────
void net_public_key(const Hash *secret, Hash *out);
void net_shared_key(const Hash *secret, const Hash *other, Hash *out); // all zeros if `other` is no proper key
void net_mix(Bytes key, Bytes text, NetMix *out);                      // key: at most 64 bytes
void net_lock(const Hash *key, uint8_t direction, int64_t number, Bytes head, Bytes text, Out out);     // adds the text, encrypted, and 16 bytes that prove it
bool net_unlock(const Hash *key, uint8_t direction, int64_t number, Bytes head, Bytes locked, Out out);  // false: not from the other side, or changed
