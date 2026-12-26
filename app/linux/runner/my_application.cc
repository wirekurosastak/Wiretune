#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#include <wayland-client.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
#ifdef GDK_WINDOWING_WAYLAND
  FlView* view;
  wl_callback* frame;  // the frame the compositor has yet to say it shows
#endif
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

#ifdef GDK_WINDOWING_WAYLAND
// On Wayland nobody tells GTK or Flutter that the window is minimized or on another desktop, and Flutter would go on
// drawing it, 60 times a second. What tells is that the compositor confirms a frame only when it shows it. So, while
// another window is in use, it is asked to every second: without an answer by the next, the window is hidden, and
// Flutter draws nothing until the answer comes.
static void send_lifecycle_state(MyApplication* self, const gchar* state) {
  g_autoptr(FlStringCodec) codec = fl_string_codec_new();
  g_autoptr(FlValue) value = fl_value_new_string(state);
  g_autoptr(GBytes) message = fl_message_codec_encode_message(FL_MESSAGE_CODEC(codec), value, nullptr);
  fl_binary_messenger_send_on_channel(fl_engine_get_binary_messenger(fl_view_get_engine(self->view)),
                                      "flutter/lifecycle", message, nullptr, nullptr, nullptr);
}

static void frame_shown_cb(void* data, wl_callback* frame, uint32_t time) {
  MyApplication* self = MY_APPLICATION(data);
  g_clear_pointer(&self->frame, wl_callback_destroy);
  GtkWidget* window = gtk_widget_get_toplevel(GTK_WIDGET(self->view));
  send_lifecycle_state(self, gtk_window_is_active(GTK_WINDOW(window)) ? "AppLifecycleState.resumed"
                                                                      : "AppLifecycleState.inactive");
}

static const wl_callback_listener frame_listener = {frame_shown_cb};

static gboolean check_shown_cb(gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  GtkWidget* window = gtk_widget_get_toplevel(GTK_WIDGET(self->view));
  if (gtk_window_is_active(GTK_WINDOW(window))) return G_SOURCE_CONTINUE;
  if (self->frame != nullptr) {
    send_lifecycle_state(self, "AppLifecycleState.hidden");
  } else {
    self->frame = wl_surface_frame(gdk_wayland_window_get_wl_surface(gtk_widget_get_window(window)));
    wl_callback_add_listener(self->frame, &frame_listener, self);
    gtk_widget_queue_draw(GTK_WIDGET(self->view));  // the question goes with a frame
  }
  return G_SOURCE_CONTINUE;
}
#endif

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
#ifdef GDK_WINDOWING_WAYLAND
  if (GDK_IS_WAYLAND_DISPLAY(gtk_widget_get_display(GTK_WIDGET(view)))) {
    self->view = view;
    g_timeout_add_seconds(1, check_shown_cb, self);
  }
#endif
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
    gtk_header_bar_set_title(header_bar, "Wiretune");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Wiretune");
  }

  gtk_window_set_default_size(window, 1280, 820);
  // The smallest window the layout is made for. UI automation goes below it, to look at the phone layout
  // (docs/development.md).
  const gboolean automation = g_strcmp0(g_getenv("WIRETUNE_UI_AUTOMATION"), "1") == 0;
  GdkGeometry hints = {};
  hints.min_width = automation ? 320 : 720;
  hints.min_height = automation ? 480 : 560;
  gtk_window_set_geometry_hints(window, nullptr, &hints, GDK_HINT_MIN_SIZE);

  // The window icon: the logo from the bundled assets, next to the executable.
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* dir = g_path_get_dirname(exe);
    g_autofree gchar* icon =
        g_build_filename(dir, "data", "flutter_assets", "assets", "wiretune.png", nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }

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

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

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
