#ifndef RUNNER_FILE_DRAG_H_
#define RUNNER_FILE_DRAG_H_

#include <flutter_linux/flutter_linux.h>

// Dragging files between FluidFiles and other apps, both ways, over the "fluidtransfer/drag"
// channel (the same one as on Windows and macOS).
void file_drag_init(FlView* view);

// The press of the main button that's still held down, or null.
GdkEvent* file_drag_press();

#endif  // RUNNER_FILE_DRAG_H_
