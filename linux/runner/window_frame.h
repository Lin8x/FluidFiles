#ifndef RUNNER_WINDOW_FRAME_H_
#define RUNNER_WINDOW_FRAME_H_

#include <flutter_linux/flutter_linux.h>

// The window's frame, over the "fluidtransfer/window" channel (the same one as on Windows and
// macOS). FluidFiles draws the window's buttons in its own bars, unless the person wants the
// desktop's title bar.

// Takes the desktop's title bar away. Call before the window is realized.
void window_frame_prepare(GtkWindow* window);

// Answers Dart, and tells it when the window is maximized or loses the focus.
void window_frame_init(GtkWindow* window, FlView* view);

// What the view is painted on.
void window_frame_background(GdkRGBA* color);

#endif  // RUNNER_WINDOW_FRAME_H_
