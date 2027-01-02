#include "file_clipboard.h"

#include <gtk/gtk.h>

#include <cstring>

namespace {

GtkWidget* g_view = nullptr;
FlMethodChannel* g_channel = nullptr;

enum Format : guint { kUris, kGnome, kKdeCut, kText };

GtkTargetEntry g_targets[] = {
    {const_cast<gchar*>("text/uri-list"), 0, kUris},
    {const_cast<gchar*>("x-special/gnome-copied-files"), 0, kGnome},
    {const_cast<gchar*>("application/x-kde-cutselection"), 0, kKdeCut},
    {const_cast<gchar*>("UTF8_STRING"), 0, kText},
    {const_cast<gchar*>("text/plain;charset=utf-8"), 0, kText},
};

GtkClipboard* clipboard() { return gtk_clipboard_get(GDK_SELECTION_CLIPBOARD); }

// ---------------------------------------------------------------- writing

struct Files {
  gchar** uris;
  gchar* text;  // the paths, for apps that only take text
  bool cut;
};

void on_get(GtkClipboard* board, GtkSelectionData* selection, guint info, gpointer data) {
  Files* files = static_cast<Files*>(data);
  GdkAtom target = gtk_selection_data_get_target(selection);
  auto put = [&](const gchar* s) {
    gtk_selection_data_set(selection, target, 8, reinterpret_cast<const guchar*>(s), strlen(s));
  };
  switch (info) {
    case kUris:
      gtk_selection_data_set_uris(selection, files->uris);
      break;
    case kGnome: {
      g_autofree gchar* list = g_strjoinv("\n", files->uris);
      g_autofree gchar* all = g_strconcat(files->cut ? "cut\n" : "copy\n", list, nullptr);
      put(all);
      break;
    }
    case kKdeCut:
      put(files->cut ? "1" : "0");
      break;
    default:
      gtk_selection_data_set_text(selection, files->text, -1);
  }
}

void on_clear(GtkClipboard* board, gpointer data) {
  Files* files = static_cast<Files*>(data);
  g_strfreev(files->uris);
  g_free(files->text);
  g_free(files);
}

bool write(FlValue* args) {
  FlValue* paths = fl_value_lookup_string(args, "paths");
  FlValue* cut = fl_value_lookup_string(args, "cut");
  const size_t count = paths == nullptr ? 0 : fl_value_get_length(paths);
  if (count == 0) return false;
  Files* files = g_new0(Files, 1);
  files->uris = g_new0(gchar*, count + 1);
  files->cut = cut != nullptr && fl_value_get_bool(cut);
  GString* text = g_string_new(nullptr);
  for (size_t i = 0, n = 0; i < count; i++) {
    const gchar* path = fl_value_get_string(fl_value_get_list_value(paths, i));
    gchar* uri = g_filename_to_uri(path, nullptr, nullptr);
    if (uri != nullptr) files->uris[n++] = uri;
    if (i > 0) g_string_append_c(text, '\n');
    g_string_append(text, path);
  }
  files->text = g_string_free(text, FALSE);
  if (!gtk_clipboard_set_with_data(clipboard(), g_targets, G_N_ELEMENTS(g_targets), on_get, on_clear, files)) {
    on_clear(nullptr, files);
    return false;
  }
  // The desktop keeps it when the app closes.
  gtk_clipboard_set_can_store(clipboard(), nullptr, 0);
  return true;
}

// ---------------------------------------------------------------- reading

struct Reading {
  FlMethodCall* call;
  FlValue* paths;
};

void answer(Reading* reading, bool cut) {
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, "paths", reading->paths);
  fl_value_set_string_take(result, "cut", fl_value_new_bool(cut));
  fl_method_call_respond_success(reading->call, result, nullptr);
  g_object_unref(reading->call);
  g_free(reading);
}

void add(Reading* reading, const gchar* uri) {
  g_autofree gchar* path = g_filename_from_uri(uri, nullptr, nullptr);
  if (path != nullptr && g_utf8_validate(path, -1, nullptr)) {
    fl_value_append_take(reading->paths, fl_value_new_string(path));
  }
}

void on_kde_cut(GtkClipboard* board, GtkSelectionData* selection, gpointer data) {
  const guchar* bytes = gtk_selection_data_get_data(selection);
  answer(static_cast<Reading*>(data), gtk_selection_data_get_length(selection) > 0 && bytes[0] == '1');
}

void on_uris(GtkClipboard* board, GtkSelectionData* selection, gpointer data) {
  Reading* reading = static_cast<Reading*>(data);
  g_auto(GStrv) uris = gtk_selection_data_get_uris(selection);
  for (gchar** uri = uris; uri != nullptr && *uri != nullptr; uri++) add(reading, *uri);
  if (fl_value_get_length(reading->paths) == 0) return answer(reading, false);
  gtk_clipboard_request_contents(board, gdk_atom_intern_static_string("application/x-kde-cutselection"),
                                 on_kde_cut, reading);
}

void on_gnome(GtkClipboard* board, GtkSelectionData* selection, gpointer data) {
  Reading* reading = static_cast<Reading*>(data);
  const gint length = gtk_selection_data_get_length(selection);
  if (length <= 0) {
    gtk_clipboard_request_contents(board, gdk_atom_intern_static_string("text/uri-list"), on_uris, reading);
    return;
  }
  g_autofree gchar* all =
      g_strndup(reinterpret_cast<const gchar*>(gtk_selection_data_get_data(selection)), length);
  g_auto(GStrv) lines = g_strsplit(all, "\n", -1);
  bool cut = false;
  for (gchar** line = lines; *line != nullptr; line++) {
    g_strstrip(*line);
    if (line == lines) {
      cut = strcmp(*line, "cut") == 0;
    } else if (**line != '\0') {
      add(reading, *line);
    }
  }
  answer(reading, cut);
}

void on_method_call(FlMethodChannel* channel, FlMethodCall* call, gpointer data) {
  const gchar* method = fl_method_call_get_name(call);
  if (strcmp(method, "write") == 0) {
    g_autoptr(FlValue) ok = fl_value_new_bool(write(fl_method_call_get_args(call)));
    fl_method_call_respond_success(call, ok, nullptr);
  } else if (strcmp(method, "read") == 0) {
    Reading* reading = g_new0(Reading, 1);
    reading->call = FL_METHOD_CALL(g_object_ref(call));
    reading->paths = fl_value_new_list();
    gtk_clipboard_request_contents(clipboard(), gdk_atom_intern_static_string("x-special/gnome-copied-files"),
                                   on_gnome, reading);
  } else if (strcmp(method, "raise") == 0) {
    // A folder was opened from another app: its window comes to the front.
    // Wayland only allows that with the pass the other app got for it.
    GtkWindow* window = GTK_WINDOW(gtk_widget_get_toplevel(g_view));
    FlValue* pass = fl_method_call_get_args(call);
    if (pass != nullptr && fl_value_get_type(pass) == FL_VALUE_TYPE_STRING) {
      gtk_window_set_startup_id(window, fl_value_get_string(pass));
    }
    gtk_window_present(window);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (strcmp(method, "clear") == 0) {
    gtk_clipboard_clear(clipboard());
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

}  // namespace

void file_clipboard_init(FlView* view) {
  g_view = GTK_WIDGET(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_channel = fl_method_channel_new(fl_engine_get_binary_messenger(fl_view_get_engine(view)),
                                    "fluidtransfer/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_channel, on_method_call, nullptr, nullptr);
}
