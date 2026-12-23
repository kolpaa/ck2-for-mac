// The loader exports the unmodified SDL2 framework via -reexport_framework.
// Defer AppKit work until the game's main event loop starts.
#import <dispatch/dispatch.h>
extern void ClearTextPreviewStart(void);

__attribute__((constructor))
static void SchedulePreview(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        ClearTextPreviewStart();
    });
}
