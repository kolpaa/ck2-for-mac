#include <SDL2/SDL_events.h>
#include <SDL2/SDL_timer.h>

// Only ordinary windows. Never touch exclusive fullscreen, fullscreen
// desktops, borderless windows or an SDL window transitioning between modes.
static inline int previewWindowAllowed(Uint32 flags) {
    return (flags & SDL_WINDOW_SHOWN) &&
        !(flags & (SDL_WINDOW_FULLSCREEN_DESKTOP | SDL_WINDOW_BORDERLESS |
                   SDL_WINDOW_HIDDEN | SDL_WINDOW_MINIMIZED));
}

static inline int hasWindowedSDLFocus(void) {
    SDL_Window *window = SDL_GetKeyboardFocus();
    return window && previewWindowAllowed(SDL_GetWindowFlags(window));
}

// Cocoa SDL can queue keyboard input before AppKit's event monitor fires.
// Limit filtering to input in the active view. Never pause SDL's event loop,
// change focus policy, or replace the game's own event filter.
static int SDLCALL keepGameShortcut(void *unused, SDL_Event *event) {
    return !(event->type == SDL_KEYDOWN && event->key.keysym.scancode == SDL_SCANCODE_P &&
             (event->key.keysym.mod & KMOD_ALT));
}

static inline void consumePreviewShortcut(void) {
    SDL_FilterEvents(keepGameShortcut, NULL);
}

static int SDLCALL keepGameEvent(void *context, SDL_Event *event) {
    const Uint32 start = *(const Uint32 *)context;
    if (!SDL_TICKS_PASSED(event->common.timestamp, start)) return 1;
    switch (event->type) {
        case SDL_KEYDOWN:
        case SDL_KEYUP:
        case SDL_TEXTEDITING:
        case SDL_TEXTINPUT:
        case SDL_MOUSEBUTTONDOWN:
        case SDL_MOUSEBUTTONUP:
        case SDL_MOUSEWHEEL:
            return 0;
        default:
            return 1;
    }
}

static inline void consumePreviewInput(Uint32 start) {
    SDL_FilterEvents(keepGameEvent, &start);
}
