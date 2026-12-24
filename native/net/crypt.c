// native/net/crypt.c (WS8): keys and encryption for the network, over Monocypher.
#include "../abi.h"
#include "../third/monocypher.h"

void net_public_key(const Hash *secret, Hash *out) { crypto_x25519_public_key(out->bytes, secret->bytes); }
void net_shared_key(const Hash *secret, const Hash *other, Hash *out) { crypto_x25519(out->bytes, secret->bytes, other->bytes); }
void net_mix(Bytes key, Bytes text, NetMix *out) {
    crypto_blake2b_keyed(out->bytes, sizeof out->bytes, key.data, key.len > 64 ? 64 : (size_t)key.len, text.data, (size_t)text.len);
}

// A number is used once per direction and key, so it is the nonce.
static void nonce_of(uint8_t nonce[24], uint8_t direction, int64_t number) {
    memset(nonce, 0, 24);
    nonce[0] = direction;
    for (int i = 0; i < 8; i++) nonce[16 + i] = (uint8_t)((uint64_t)number >> (i * 8));
}
void net_lock(const Hash *key, uint8_t direction, int64_t number, Bytes head, Bytes text, Out out) {
    uint8_t nonce[24], mac[16], body[2048];
    if (text.len < 0 || text.len > (int64_t)sizeof body) return;
    nonce_of(nonce, direction, number);
    crypto_aead_lock(body, mac, key->bytes, nonce, head.data, (size_t)head.len, text.data, (size_t)text.len);
    out_bytes(out, body, text.len);
    out_bytes(out, mac, sizeof mac);
}
bool net_unlock(const Hash *key, uint8_t direction, int64_t number, Bytes head, Bytes locked, Out out) {
    uint8_t nonce[24], body[2048];
    int64_t size = locked.len - 16;
    if (size < 0 || size > (int64_t)sizeof body) return false;
    nonce_of(nonce, direction, number);
    if (crypto_aead_unlock(body, locked.data + size, key->bytes, nonce, head.data, (size_t)head.len, locked.data, (size_t)size)) return false;
    out_bytes(out, body, size);
    return true;
}
