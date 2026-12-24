// tests/mods/pages.c (WS2): a file dropped on the window, as the system tells it. For tests/mods/pages.goose.
#include "../../native/abi.h"
#include <SDL3/SDL.h>

void test_drop(Bytes path) {
    static char kept[8][1024];                                    // SDL does not copy the text
    static int next;
    char *text = kept[next++ % 8];
    SDL_snprintf(text, 1024, "%.*s", (int)path.len, (const char *)path.data);
    SDL_Event e = { .type = SDL_EVENT_DROP_FILE };
    e.drop.data = text;
    SDL_PushEvent(&e);
}
