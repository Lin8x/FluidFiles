#include "file_drag.h"

#include <gtk/gtk.h>

#include <cstring>
#include <initializer_list>

namespace {

GtkWidget* g_view = nullptr;
FlMethodChannel* g_channel = nullptr;

// The last press of the main button: GTK starts a drag from it.
GdkEvent* g_press = nullptr;

// The files being dragged out, and the call to answer once they're dropped.
gchar** g_uris = nullptr;
FlMethodCall* g_start = nullptr;

GtkTargetEntry g_targets[] = {{const_cast<gchar*>("text/uri-list"), 0, 0}};

void on_event(GdkEvent* event, gpointer data) {
  if (event->type == GDK_BUTTON_PRESS && event->button.button == GDK_BUTTON_PRIMARY) {
    g_clear_pointer(&g_press, gdk_event_free);
    g_press = gdk_event_copy(event);
  }
  gtk_main_do_event(event);
}

GdkModifierType keys_and_buttons(GdkDevice* device) {
  GdkModifierType mask = static_cast<GdkModifierType>(0);
  GdkWindow* window = gtk_widget_get_window(g_view);
  if (window != nullptr && device != nullptr) {
    gdk_window_get_device_position(window, device, nullptr, nullptr, &mask);
  }
  return mask;
}

bool is_own(GdkDragContext* context) {
  return gtk_drag_get_source_widget(context) != nullptr;
}

// What Dart needs to know about a drag over the window.
FlValue* describe(GdkDragContext* context, gint x, gint y) {
  GdkModifierType mask = keys_and_buttons(gdk_drag_context_get_device(context));
  FlValue* args = fl_value_new_map();
  fl_value_set_string_take(args, "x", fl_value_new_float(x));
  fl_value_set_string_take(args, "y", fl_value_new_float(y));
  fl_value_set_string_take(args, "own", fl_value_new_bool(is_own(context)));
  fl_value_set_string_take(args, "ctrl", fl_value_new_bool((mask & GDK_CONTROL_MASK) != 0));
  fl_value_set_string_take(args, "shift", fl_value_new_bool((mask & GDK_SHIFT_MASK) != 0));
  return args;
}

// ---------------------------------------------------------------- files coming in

struct Asked {
  GdkDragContext* context;
  guint time;
};

// Dart said what a drop here would do: "move", "copy" or "none". It shows in the pointer.
void on_motion_answer(GObject* object, GAsyncResult* result, gpointer data) {
  Asked* asked = static_cast<Asked*>(data);
  g_autoptr(FlMethodResponse) response =
      fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(object), result, nullptr);
  const gchar* what = "none";
  FlValue* value = response == nullptr ? nullptr : fl_method_response_get_result(response, nullptr);
  if (value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_STRING) {
    what = fl_value_get_string(value);
  }
  GdkDragAction action = static_cast<GdkDragAction>(0);
  if (strcmp(what, "move") == 0) {
    action = GDK_ACTION_MOVE;
  } else if (strcmp(what, "copy") == 0) {
    // Say "copy" to other apps whenever they allow it: after a "move" some delete their file.
    action = is_own(asked->context) || (gdk_drag_context_get_actions(asked->context) & GDK_ACTION_COPY)
                 ? GDK_ACTION_COPY
                 : gdk_drag_context_get_suggested_action(asked->context);
  }
  gdk_drag_status(asked->context, action, asked->time);
  g_object_unref(asked->context);
  g_free(asked);
}

gboolean on_drag_motion(GtkWidget* widget, GdkDragContext* context, gint x, gint y, guint time, gpointer data) {
  if (gtk_drag_dest_find_target(widget, context, nullptr) == GDK_NONE) return FALSE;
  Asked* asked = g_new0(Asked, 1);
  asked->context = GDK_DRAG_CONTEXT(g_object_ref(context));
  asked->time = time;
  g_autoptr(FlValue) args = describe(context, x, y);
  fl_method_channel_invoke_method(g_channel, "motion", args, nullptr, on_motion_answer, asked);
  return TRUE;
}

void on_drag_leave(GtkWidget* widget, GdkDragContext* context, guint time, gpointer data) {
  fl_method_channel_invoke_method(g_channel, "leave", nullptr, nullptr, nullptr, nullptr);
}

gboolean on_drag_drop(GtkWidget* widget, GdkDragContext* context, gint x, gint y, guint time, gpointer data) {
  GdkAtom target = gtk_drag_dest_find_target(widget, context, nullptr);
  if (target == GDK_NONE) return FALSE;
  gtk_drag_get_data(widget, context, target, time);
  return TRUE;
}

void on_drag_data_received(GtkWidget* widget, GdkDragContext* context, gint x, gint y,
                           GtkSelectionData* selection, guint info, guint time, gpointer data) {
  g_autoptr(FlValue) args = describe(context, x, y);
  FlValue* paths = fl_value_new_list();
  g_auto(GStrv) uris = gtk_selection_data_get_uris(selection);
  for (gchar** uri = uris; uri != nullptr && *uri != nullptr; uri++) {
    g_autofree gchar* path = g_filename_from_uri(*uri, nullptr, nullptr);
    if (path != nullptr && g_utf8_validate(path, -1, nullptr)) {
      fl_value_append_take(paths, fl_value_new_string(path));
    }
  }
  const bool some = fl_value_get_length(paths) > 0;
  fl_value_set_string_take(args, "paths", paths);
  fl_method_channel_invoke_method(g_channel, "drop", args, nullptr, nullptr, nullptr);
  // Never ask the other app to delete its files: FluidFiles does its own moving.
  gtk_drag_finish(context, some, FALSE, time);
}

// ---------------------------------------------------------------- files going out

void answer_start(bool value) {
  if (g_start == nullptr) return;
  g_autoptr(FlValue) result = fl_value_new_bool(value);
  fl_method_call_respond_success(g_start, result, nullptr);
  g_clear_object(&g_start);
}

void on_drag_data_get(GtkWidget* widget, GdkDragContext* context, GtkSelectionData* selection,
                      guint info, guint time, gpointer data) {
  if (g_uris != nullptr) gtk_selection_data_set_uris(selection, g_uris);
}

void on_drag_end(GtkWidget* widget, GdkDragContext* context, gpointer data) {
  g_clear_pointer(&g_uris, g_strfreev);
  answer_start(true);
}

// The little card under the pointer: the first file's icon and name, and how many there are.
GtkWidget* drag_card(const gchar* path, const gchar* label, const gchar* colors) {
  GtkWidget* box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
  g_autoptr(GFile) file = g_file_new_for_path(path);
  g_autoptr(GFileInfo) info = g_file_query_info(file, G_FILE_ATTRIBUTE_STANDARD_ICON,
                                                G_FILE_QUERY_INFO_NONE, nullptr, nullptr);
  GIcon* icon = info == nullptr ? nullptr : g_file_info_get_icon(info);
  if (icon != nullptr) {
    gtk_box_pack_start(GTK_BOX(box), gtk_image_new_from_gicon(icon, GTK_ICON_SIZE_LARGE_TOOLBAR),
                       FALSE, FALSE, 0);
  }
  GtkWidget* text = gtk_label_new(label);
  gtk_label_set_ellipsize(GTK_LABEL(text), PANGO_ELLIPSIZE_END);
  gtk_label_set_width_chars(GTK_LABEL(text), MIN(g_utf8_strlen(label, -1) + 1, 32));
  gtk_box_pack_start(GTK_BOX(box), text, FALSE, FALSE, 0);
  g_autoptr(GtkCssProvider) css = gtk_css_provider_new();
  g_autofree gchar* style = g_strdup_printf("* { %s } box { padding: 6px 10px; border-radius: 8px; }", colors);
  gtk_css_provider_load_from_data(css, style, -1, nullptr);
  for (GtkWidget* w : {box, text}) {
    gtk_style_context_add_provider(gtk_widget_get_style_context(w), GTK_STYLE_PROVIDER(css),
                                   GTK_STYLE_PROVIDER_PRIORITY_USER);
  }
  gtk_widget_show_all(box);
  return box;
}

void start(FlMethodCall* call) {
  FlValue* args = fl_method_call_get_args(call);
  FlValue* paths = fl_value_lookup_string(args, "paths");
  FlValue* label = fl_value_lookup_string(args, "label");
  FlValue* colors = fl_value_lookup_string(args, "colors");
  const size_t count = paths == nullptr ? 0 : fl_value_get_length(paths);
  // The button may be up again by the time this call arrives: then there's nothing to drag.
  const bool held = g_press != nullptr &&
                    (keys_and_buttons(gdk_event_get_device(g_press)) & GDK_BUTTON1_MASK) != 0;
  if (count == 0 || !held || g_start != nullptr) {
    g_autoptr(FlValue) no = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(call, no, nullptr);
    return;
  }
  g_clear_pointer(&g_uris, g_strfreev);
  g_uris = g_new0(gchar*, count + 1);
  for (size_t i = 0, n = 0; i < count; i++) {
    gchar* uri = g_filename_to_uri(fl_value_get_string(fl_value_get_list_value(paths, i)), nullptr, nullptr);
    if (uri != nullptr) g_uris[n++] = uri;
  }
  g_start = FL_METHOD_CALL(g_object_ref(call));
  g_autoptr(GtkTargetList) targets = gtk_target_list_new(g_targets, G_N_ELEMENTS(g_targets));
  GdkDragContext* context = gtk_drag_begin_with_coordinates(
      g_view, targets, static_cast<GdkDragAction>(GDK_ACTION_COPY | GDK_ACTION_MOVE | GDK_ACTION_LINK),
      GDK_BUTTON_PRIMARY, g_press, -1, -1);
  if (context == nullptr) {
    g_clear_pointer(&g_uris, g_strfreev);
    answer_start(false);
    return;
  }
  gtk_drag_set_icon_widget(
      context, drag_card(fl_value_get_string(fl_value_get_list_value(paths, 0)),
                         label == nullptr ? "" : fl_value_get_string(label),
                         colors == nullptr ? "" : fl_value_get_string(colors)),
      -10, -10);
}

void on_method_call(FlMethodChannel* channel, FlMethodCall* call, gpointer data) {
  const gchar* method = fl_method_call_get_name(call);
  if (strcmp(method, "start") == 0) {
    start(call);
  } else if (strcmp(method, "hello") == 0) {
    g_autoptr(FlValue) yes = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(call, yes, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

}  // namespace

void file_drag_init(FlView* view) {
  g_view = GTK_WIDGET(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_channel = fl_method_channel_new(fl_engine_get_binary_messenger(fl_view_get_engine(view)),
                                    "fluidtransfer/drag", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_channel, on_method_call, nullptr, nullptr);
  gdk_event_handler_set(on_event, nullptr, nullptr);

  // Only desktop_drop listens to these on Flutter's view.
  for (const gchar* name : {"drag-motion", "drag-leave", "drag-data-received"}) {
    g_signal_handlers_disconnect_matched(view, G_SIGNAL_MATCH_ID, g_signal_lookup(name, GTK_TYPE_WIDGET),
                                         0, nullptr, nullptr, nullptr);
  }
  gtk_drag_dest_set(g_view, static_cast<GtkDestDefaults>(0), g_targets, G_N_ELEMENTS(g_targets),
                    static_cast<GdkDragAction>(GDK_ACTION_COPY | GDK_ACTION_MOVE | GDK_ACTION_LINK));
  g_signal_connect(view, "drag-motion", G_CALLBACK(on_drag_motion), nullptr);
  g_signal_connect(view, "drag-leave", G_CALLBACK(on_drag_leave), nullptr);
  g_signal_connect(view, "drag-drop", G_CALLBACK(on_drag_drop), nullptr);
  g_signal_connect(view, "drag-data-received", G_CALLBACK(on_drag_data_received), nullptr);
  g_signal_connect(view, "drag-data-get", G_CALLBACK(on_drag_data_get), nullptr);
  g_signal_connect(view, "drag-end", G_CALLBACK(on_drag_end), nullptr);
}
