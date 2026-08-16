#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gst/gst.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static GstElement* tts_playbin = nullptr;
static GstElement* tts_pitch_filter = nullptr;
static guint tts_bus_watch_id = 0;
static FlMethodCall* tts_play_call = nullptr;
static double tts_speed = 1.0;

static void respond_success(FlMethodCall* call) {
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_null()));
  fl_method_call_respond(call, response, nullptr);
}

static void respond_error(FlMethodCall* call,
                          const gchar* code,
                          const gchar* message) {
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_error_response_new(code, message, nullptr));
  fl_method_call_respond(call, response, nullptr);
}

static void finish_playback_success() {
  if (tts_playbin != nullptr) {
    gst_element_set_state(tts_playbin, GST_STATE_NULL);
    gst_object_unref(tts_playbin);
    tts_playbin = nullptr;
  }
  tts_pitch_filter = nullptr;
  if (tts_bus_watch_id != 0) {
    g_source_remove(tts_bus_watch_id);
    tts_bus_watch_id = 0;
  }
  if (tts_play_call != nullptr) {
    respond_success(tts_play_call);
    g_object_unref(tts_play_call);
    tts_play_call = nullptr;
  }
}

static void finish_playback_error(const gchar* message) {
  if (tts_playbin != nullptr) {
    gst_element_set_state(tts_playbin, GST_STATE_NULL);
    gst_object_unref(tts_playbin);
    tts_playbin = nullptr;
  }
  tts_pitch_filter = nullptr;
  if (tts_bus_watch_id != 0) {
    g_source_remove(tts_bus_watch_id);
    tts_bus_watch_id = 0;
  }
  if (tts_play_call != nullptr) {
    respond_error(tts_play_call, "playback_error", message);
    g_object_unref(tts_play_call);
    tts_play_call = nullptr;
  }
}

static gboolean playback_bus_cb(GstBus* bus, GstMessage* message, gpointer data) {
  switch (GST_MESSAGE_TYPE(message)) {
    case GST_MESSAGE_EOS:
      finish_playback_success();
      return G_SOURCE_REMOVE;
    case GST_MESSAGE_ERROR: {
      g_autoptr(GError) error = nullptr;
      gst_message_parse_error(message, &error, nullptr);
      finish_playback_error(error != nullptr ? error->message : "Unknown playback error");
      return G_SOURCE_REMOVE;
    }
    default:
      return G_SOURCE_CONTINUE;
  }
}

static gboolean apply_playback_speed(double speed) {
  if (tts_playbin == nullptr) {
    return FALSE;
  }

  tts_speed = CLAMP(speed, 0.5, 2.0);
  if (tts_pitch_filter != nullptr) {
    g_object_set(tts_pitch_filter, "pitch", 1.0, "rate", 1.0, "tempo",
                 tts_speed, nullptr);
    return TRUE;
  }

  gint64 position = 0;
  if (!gst_element_query_position(tts_playbin, GST_FORMAT_TIME, &position)) {
    position = 0;
  }

  return gst_element_seek(tts_playbin, tts_speed, GST_FORMAT_TIME,
                          static_cast<GstSeekFlags>(GST_SEEK_FLAG_FLUSH |
                                                    GST_SEEK_FLAG_ACCURATE),
                          GST_SEEK_TYPE_SET, position, GST_SEEK_TYPE_NONE,
                          GST_CLOCK_TIME_NONE);
}

static void play_audio_file(const gchar* path, double speed, FlMethodCall* call) {
  finish_playback_success();

  tts_playbin = gst_element_factory_make("playbin", "ttsg-playbin");
  if (tts_playbin == nullptr) {
    respond_error(call, "gstreamer_missing", "Could not create GStreamer playbin.");
    return;
  }

  g_autofree gchar* uri = g_filename_to_uri(path, nullptr, nullptr);
  if (uri == nullptr) {
    gst_object_unref(tts_playbin);
    tts_playbin = nullptr;
    respond_error(call, "bad_path", "Could not convert audio path to URI.");
    return;
  }

  g_object_set(tts_playbin, "uri", uri, nullptr);
  tts_speed = CLAMP(speed, 0.5, 2.0);
  tts_pitch_filter = gst_element_factory_make("pitch", "ttsg-pitch");
  if (tts_pitch_filter != nullptr) {
    g_object_set(tts_pitch_filter, "pitch", 1.0, "rate", 1.0, "tempo",
                 tts_speed, nullptr);
    g_object_set(tts_playbin, "audio-filter", tts_pitch_filter, nullptr);
  }

  GstBus* bus = gst_element_get_bus(tts_playbin);
  tts_bus_watch_id = gst_bus_add_watch(bus, playback_bus_cb, nullptr);
  gst_object_unref(bus);

  tts_play_call = FL_METHOD_CALL(g_object_ref(call));
  gst_element_set_state(tts_playbin, GST_STATE_PLAYING);
  if (tts_speed != 1.0 && tts_pitch_filter == nullptr) {
    g_timeout_add(80, [](gpointer data) -> gboolean {
      apply_playback_speed(tts_speed);
      return G_SOURCE_REMOVE;
    }, nullptr);
  }
}

static void native_tts_method_call_cb(FlMethodChannel* channel,
                                      FlMethodCall* method_call,
                                      gpointer user_data) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (strcmp(method, "playAudio") == 0) {
    FlValue* path_value = fl_value_lookup_string(args, "path");
    FlValue* speed_value = fl_value_lookup_string(args, "speed");
    if (path_value == nullptr || fl_value_get_type(path_value) != FL_VALUE_TYPE_STRING) {
      respond_error(method_call, "bad_args", "playAudio requires a path.");
      return;
    }
    double speed = 1.0;
    if (speed_value != nullptr) {
      if (fl_value_get_type(speed_value) == FL_VALUE_TYPE_FLOAT) {
        speed = fl_value_get_float(speed_value);
      } else if (fl_value_get_type(speed_value) == FL_VALUE_TYPE_INT) {
        speed = fl_value_get_int(speed_value);
      }
    }
    play_audio_file(fl_value_get_string(path_value), speed, method_call);
    return;
  }

  if (strcmp(method, "setSpeed") == 0) {
    FlValue* speed_value = fl_value_lookup_string(args, "speed");
    double speed = 1.0;
    if (speed_value != nullptr && fl_value_get_type(speed_value) == FL_VALUE_TYPE_FLOAT) {
      speed = fl_value_get_float(speed_value);
    } else if (speed_value != nullptr && fl_value_get_type(speed_value) == FL_VALUE_TYPE_INT) {
      speed = fl_value_get_int(speed_value);
    }
    gboolean changed = apply_playback_speed(speed);
    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(changed)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  if (strcmp(method, "stop") == 0) {
    finish_playback_success();
    respond_success(method_call);
    return;
  }

  if (strcmp(method, "configDirectory") == 0) {
    g_autofree gchar* config_dir = g_build_filename(g_get_user_config_dir(), "ttsg", nullptr);
    g_mkdir_with_parents(config_dir, 0755);
    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_string(config_dir)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  fl_method_call_respond(method_call, response, nullptr);
}

static void register_native_tts_channel(FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "ttsg/native_tts",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, native_tts_method_call_cb,
                                            nullptr, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "ttsg");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "ttsg");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  register_native_tts_channel(view);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.
  gst_init(nullptr, nullptr);

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.
  finish_playback_success();

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
