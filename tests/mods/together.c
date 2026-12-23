// tests/mods/together.c (WS2): the main loop for tests/mods/together.goose in the order of native/platform/main.c, and the wire between the two
// programs: a socket in the folder of the test. A message is its kind, its length and its bytes.
#include "../abi.h"
#include "../../build/gen/game.h"
#include <SDL3/SDL.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static int door = -1, line = -1;
static uint8_t *in;
static size_t have, room;

bool wire_open(Bytes path, bool listens) {
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    SDL_snprintf(a.sun_path, sizeof a.sun_path, "%.*s", (int)path.len, (const char *)path.data);
    if (listens) {
        door = socket(AF_UNIX, SOCK_STREAM, 0);
        unlink(a.sun_path);
        if (bind(door, (struct sockaddr *)&a, sizeof a) || listen(door, 1)) return false;
        fcntl(door, F_SETFL, O_NONBLOCK);
        return true;
    }
    for (int i = 0; i < 500; i++) {                               // the other one may still be starting
        line = socket(AF_UNIX, SOCK_STREAM, 0);
        if (!connect(line, (struct sockaddr *)&a, sizeof a)) return true;
        close(line);
        line = -1;
        SDL_Delay(20);
    }
    return false;
}
static void put(const void *data, size_t len) {
    for (const uint8_t *p = data; len;) {
        ssize_t n = send(line, p, len, MSG_NOSIGNAL);
        if (n <= 0) { if (errno == EINTR) continue; return; }
        p += n;
        len -= (size_t)n;
    }
}
void wire_send(int32_t kind, Bytes b) {
    if (line < 0) return;
    int64_t head[2] = { kind, b.len };
    put(head, sizeof head);
    put(b.data, (size_t)b.len);
}
int32_t wire_take(Out out) {
    if (line < 0 && door >= 0) line = accept(door, NULL, NULL);
    if (line < 0) return -1;
    for (;;) {
        if (room - have < 65536) in = realloc(in, room = room * 2 + 131072);
        ssize_t n = recv(line, in + have, room - have, MSG_DONTWAIT);
        if (n <= 0) break;
        have += (size_t)n;
    }
    int64_t head[2];
    if (have < sizeof head) return -1;
    memcpy(head, in, sizeof head);
    size_t whole = sizeof head + (size_t)head[1];
    if (have < whole) return -1;
    out_bytes(out, in + sizeof head, head[1]);
    memmove(in, in + whole, have - whole);
    have -= whole;
    return (int32_t)head[0];
}

int main(int argc, char **argv) {
    goose_init(argc, argv);
    if (!together_boot()) return 1;
    mod_attach();
    for (int step; (step = together_step()) != 0;) {
        if (step == 2) { mod_detach(); continue; }
        together_begin();
        mod_input();
        while (together_tick_open()) { if (together_is_host()) mod_world_tick(); together_tick_run(); }
        together_screen();
        mod_screen_frame();
        together_end();
        mod_poll();
        SDL_Delay(1);
    }
    goose_exit();
    return 0;
}
