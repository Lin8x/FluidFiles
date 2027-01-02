#include "window_frame.h"

#include <glib/gstdio.h>

#include <cstring>

#include "file_drag.h"
#include "hotkey.h"

namespace {

GtkWindow* g_window = nullptr;
FlMethodChannel* g_channel = nullptr;

// Whether FluidFiles draws the frame, and whether what's outside its round corners is see-through.
bool g_own = false;
bool g_see_through = false;

// GTK decides about the title bar before the app runs, so the choice is kept in a file.
gchar* marker() {
  return g_build_filename(g_get_user_data_dir(), APPLICATION_ID, "system-frame", nullptr);
}

void remember(bool system) {
  g_autofree gchar* path = marker();
  if (!system) {
    g_unlink(path);
    return;
  }
  g_autofree gchar* dir = g_path_get_dirname(path);
  g_mkdir_with_parents(dir, 0700);
  g_file_set_contents(path, "", 0, nullptr);
}

GdkWindowState window_state() {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(g_window));
  return window == nullptr ? static_cast<GdkWindowState>(0) : gdk_window_get_state(window);
}

FlValue* describe() {
  FlValue* map = fl_value_new_map();
  const int filled = GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN | GDK_WINDOW_STATE_TILED;
  fl_value_set_string_take(map, "frame", fl_value_new_string(g_own ? "app" : "system"));
  fl_value_set_string_take(map, "maximized", fl_value_new_bool((window_state() & filled) != 0));
  fl_value_set_string_take(map, "active", fl_value_new_bool(gtk_window_is_active(g_window)));
  fl_value_set_string_take(map, "seeThrough", fl_value_new_bool(g_see_through));
  return map;
}

void tell() {
  if (g_channel == nullptr) return;
  g_autoptr(FlValue) state = describe();
  fl_method_channel_invoke_method(g_channel, "state", state, nullptr, nullptr, nullptr);
}

gboolean on_state(GtkWidget* widget, GdkEvent* event, gpointer data) {
  tell();
  return FALSE;
}

void on_active(GObject* object, GParamSpec* spec, gpointer data) { tell(); }

// The desktop moves the window from here on, and keeps the button's release to itself.
void move() {
  GdkEvent* press = file_drag_press();
  if (press == nullptr) return;
  GdkEvent* release = gdk_event_copy(press);
  release->type = GDK_BUTTON_RELEASE;
  release->button.state |= GDK_BUTTON1_MASK;
  gtk_window_begin_move_drag(g_window, GDK_BUTTON_PRIMARY, static_cast<gint>(press->button.x_root),
                             static_cast<gint>(press->button.y_root), press->button.time);
  gtk_main_do_event(release);
  gdk_event_free(release);
}

void on_hotkey() {
  gtk_window_present_with_time(g_window, gtk_get_current_event_time());
  if (g_channel != nullptr) {
    fl_method_channel_invoke_method(g_channel, "hotkey", nullptr, nullptr, nullptr, nullptr);
  }
}

bool is_on(FlValue* args) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return false;
  FlValue* on = fl_value_lookup_string(args, "on");
  return on != nullptr && fl_value_get_type(on) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(on);
}

bool wants_system(FlValue* args) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return false;
  FlValue* frame = fl_value_lookup_string(args, "frame");
  return frame != nullptr && fl_value_get_type(frame) == FL_VALUE_TYPE_STRING &&
         strcmp(fl_value_get_string(frame), "system") == 0;
}

void on_call(FlMethodChannel* channel, FlMethodCall* call, gpointer data) {
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlValue) result = nullptr;
  if (strcmp(method, "hello") == 0) {
    remember(wants_system(fl_method_call_get_args(call)));
    result = describe();
  } else if (strcmp(method, "frame") == 0) {
    const bool system = wants_system(fl_method_call_get_args(call));
    remember(system);
    result = fl_value_new_bool(system == g_own);
  } else if (strcmp(method, "hotkey") == 0) {
    result = fl_value_new_bool(hotkey_set(is_on(fl_method_call_get_args(call)), on_hotkey));
  } else if (strcmp(method, "move") == 0) {
    move();
  } else if (strcmp(method, "minimize") == 0) {
    gtk_window_iconify(g_window);
  } else if (strcmp(method, "maximize") == 0) {
    gtk_window_is_maximized(g_window) ? gtk_window_unmaximize(g_window) : gtk_window_maximize(g_window);
  } else if (strcmp(method, "close") == 0) {
    gtk_window_close(g_window);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, result, nullptr);
}

}  // namespace

void window_frame_prepare(GtkWindow* window) {
  g_window = window;
  g_autofree gchar* path = marker();
  g_own = !g_file_test(path, G_FILE_TEST_EXISTS);
  if (!g_own) return;
  GdkScreen* screen = gtk_window_get_screen(window);
  g_see_through = gdk_screen_is_composited(screen) && gdk_screen_get_rgba_visual(screen) != nullptr;

  // An empty title bar: GTK then draws the shadow and the edges to resize by, and nothing else.
  gtk_window_set_titlebar(window, gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0));
  gtk_style_context_add_class(gtk_widget_get_style_context(GTK_WIDGET(window)), "fluidfiles");
  g_autoptr(GtkCssProvider) css = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      css,
      "window.fluidfiles.csd, window.fluidfiles.csd.background { background: transparent; border-radius: 12px; }"
      "window.fluidfiles.csd > decoration { border: none; border-radius: 12px; margin: 10px;"
      " box-shadow: 0 6px 22px 2px rgba(0,0,0,.38), 0 0 0 1px rgba(0,0,0,.28); }"
      "window.fluidfiles.csd > decoration:backdrop {"
      " box-shadow: 0 4px 16px 1px rgba(0,0,0,.26), 0 0 0 1px rgba(0,0,0,.24); }"
      "window.fluidfiles.maximized > decoration, window.fluidfiles.fullscreen > decoration,"
      " window.fluidfiles.tiled > decoration { border-radius: 0; box-shadow: none; }"
      "window.fluidfiles.solid-csd > decoration { border: none; border-radius: 0; margin: 0; padding: 4px;"
      " box-shadow: none; background: #2a2a2c; }",
      -1, nullptr);
  gtk_style_context_add_provider_for_screen(screen, GTK_STYLE_PROVIDER(css),
                                            GTK_STYLE_PROVIDER_PRIORITY_USER);
}

void window_frame_background(GdkRGBA* color) {
  // The app's own grey, so the window doesn't flash black while it starts. Nothing where the
  // corners outside the round ones show what's behind the window.
  gdk_rgba_parse(color, g_see_through ? "rgba(0,0,0,0)" : "#1e1e1e");
}

void window_frame_init(GtkWindow* window, FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_channel = fl_method_channel_new(fl_engine_get_binary_messenger(fl_view_get_engine(view)),
                                    "fluidtransfer/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_channel, on_call, nullptr, nullptr);
  g_signal_connect(window, "window-state-event", G_CALLBACK(on_state), nullptr);
  g_signal_connect(window, "notify::is-active", G_CALLBACK(on_active), nullptr);
}
