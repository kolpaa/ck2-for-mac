// clang -F <path-to-SDL2-2.32.10> tests/input.c -o /tmp/ck2-input && /tmp/ck2-input
#include "../preview/ingame/Input.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(previewWindowAllowed(SDL_WINDOW_SHOWN | SDL_WINDOW_OPENGL));
    assert(!previewWindowAllowed(0));
    assert(!previewWindowAllowed(SDL_WINDOW_SHOWN | SDL_WINDOW_FULLSCREEN));
    assert(!previewWindowAllowed(SDL_WINDOW_SHOWN | SDL_WINDOW_FULLSCREEN_DESKTOP));
    assert(!previewWindowAllowed(SDL_WINDOW_SHOWN | SDL_WINDOW_BORDERLESS));
    assert(!previewWindowAllowed(SDL_WINDOW_SHOWN | SDL_WINDOW_MINIMIZED));
    assert(!previewWindowAllowed(SDL_WINDOW_SHOWN | SDL_WINDOW_HIDDEN));
    SDL_Event event = {0};
    event.type = SDL_KEYDOWN;
    event.key.keysym.scancode = SDL_SCANCODE_P;
    assert(keepGameShortcut(NULL, &event));
    event.key.keysym.mod = KMOD_LALT;
    assert(!keepGameShortcut(NULL, &event));
    event.key.keysym.scancode = SDL_SCANCODE_ESCAPE;
    assert(keepGameShortcut(NULL, &event));

    Uint32 start = 100;
    event.common.timestamp = start - 1;
    assert(keepGameEvent(&start, &event));
    event.common.timestamp = start;
    assert(!keepGameEvent(&start, &event));
    event.common.timestamp = start + 10;
    event.type = SDL_KEYUP;
    assert(!keepGameEvent(&start, &event));
    event.type = SDL_MOUSEBUTTONUP;
    assert(!keepGameEvent(&start, &event));
    event.type = SDL_WINDOWEVENT;
    assert(keepGameEvent(&start, &event));
    event.type = SDL_QUIT;
    assert(keepGameEvent(&start, &event));

    start = UINT32_MAX - 2;
    event.type = SDL_KEYDOWN;
    event.common.timestamp = 1;
    assert(!keepGameEvent(&start, &event));
    puts("OK — reject fullscreen, borderless, hidden and minimized windows, filter view input, keep quit");
}
