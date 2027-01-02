#include "hotkey.h"

#include <gdk/gdkx.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>

namespace {

void (*g_pressed)() = nullptr;
int g_code = 0;

// Caps Lock and Num Lock count as keys held down, so each of their states is asked for.
const unsigned int kLocks[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};

GdkFilterReturn on_event(GdkXEvent* raw, GdkEvent* event, gpointer data) {
  const XEvent* x = static_cast<XEvent*>(raw);
  if (x->type != KeyPress || static_cast<int>(x->xkey.keycode) != g_code) return GDK_FILTER_CONTINUE;
  if ((x->xkey.state & (Mod1Mask | ControlMask | ShiftMask | Mod4Mask)) != Mod1Mask) return GDK_FILTER_CONTINUE;
  if (g_pressed != nullptr) g_pressed();
  return GDK_FILTER_REMOVE;
}

}  // namespace

bool hotkey_set(bool on, void (*pressed)()) {
  GdkDisplay* display = gdk_display_get_default();
  if (!GDK_IS_X11_DISPLAY(display)) return false;
  Display* x = gdk_x11_display_get_xdisplay(display);
  GdkWindow* root = gdk_get_default_root_window();
  const Window id = gdk_x11_window_get_xid(root);
  if (g_code != 0) {
    for (unsigned int lock : kLocks) XUngrabKey(x, g_code, Mod1Mask | lock, id);
    gdk_window_remove_filter(root, on_event, nullptr);
    g_code = 0;
  }
  if (!on) return true;
  const int code = XKeysymToKeycode(x, XK_space);
  gdk_x11_display_error_trap_push(display);
  for (unsigned int lock : kLocks) XGrabKey(x, code, Mod1Mask | lock, id, False, GrabModeAsync, GrabModeAsync);
  XSync(x, False);
  if (gdk_x11_display_error_trap_pop(display) != 0) {
    // Another program has them.
    gdk_x11_display_error_trap_push(display);
    for (unsigned int lock : kLocks) XUngrabKey(x, code, Mod1Mask | lock, id);
    gdk_x11_display_error_trap_pop_ignored(display);
    return false;
  }
  g_code = code;
  g_pressed = pressed;
  gdk_window_add_filter(root, on_event, nullptr);
  return true;
}
