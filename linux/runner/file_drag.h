#ifndef RUNNER_FILE_DRAG_H_
#define RUNNER_FILE_DRAG_H_

#include <flutter_linux/flutter_linux.h>

// Dragging files between FluidFiles and other apps, both ways, over the "fluidtransfer/drag"
// channel. Call after the plugins are registered: it takes the place of desktop_drop on Linux,
// which only takes files in and doesn't tell which keys are held.
void file_drag_init(FlView* view);

#endif  // RUNNER_FILE_DRAG_H_
