#ifndef RUNNER_HOTKEY_H_
#define RUNNER_HOTKEY_H_

#include <gtk/gtk.h>

// Takes Alt+Space from every program, or gives it back. Only X11 lets an app do this; on
// Wayland, and when another program has the keys, it returns false.
bool hotkey_set(bool on, void (*pressed)());

#endif  // RUNNER_HOTKEY_H_
