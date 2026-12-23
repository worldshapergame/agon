// native/platform/entry.c (WS1): where the system starts the program. SDL makes the same `main` out of all systems.
#include "main.h"
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

int main(int argc, char **argv) {
    if (!desktop_first(argc - 1, argv + 1)) return 0;
    for (int i = 1; i < argc; i++)                       // opened with a file, or through an agon:// link
        if (argv[i][0] != '-') window_message(MESSAGE_FILE, 0, argv[i]);
    return agon_main(argc, argv);
}
