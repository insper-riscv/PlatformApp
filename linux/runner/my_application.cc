#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// O ícone do pacote instalado; fora dele, o arquivo ao lado do executável.
static void set_window_icon(GtkWindow* window) {
  gtk_window_set_icon_name(window, APPLICATION_ID);
  g_autofree gchar* binary = g_file_read_link("/proc/self/exe", nullptr);
  if (binary == nullptr) {
    return;
  }
  g_autofree gchar* folder = g_path_get_dirname(binary);
  g_autofree gchar* icon =
      g_build_filename(folder, "data", APPLICATION_ID ".svg", nullptr);
  if (g_file_test(icon, G_FILE_TEST_EXISTS)) {
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }
}

// No GTK 3 em Wayland a janela nasce com a escala da primeira tela, e o quadro
// desenhado com a GPU fica com o tamanho errado numa tela de outra escala: o
// dobro, com o resto cortado, ou a metade. Uma escala fracionada conta como a
// inteira de cima, por isso 125% ao lado de 100% já basta.
static gboolean has_mixed_wayland_scales(GdkDisplay* display) {
#ifdef GDK_WINDOWING_WAYLAND
  if (!GDK_IS_WAYLAND_DISPLAY(display)) {
    return FALSE;
  }
  int first = 0;
  for (int i = 0; i < gdk_display_get_n_monitors(display); i++) {
    int scale =
        gdk_monitor_get_scale_factor(gdk_display_get_monitor(display, i));
    if (first != 0 && scale != first) {
      return TRUE;
    }
    first = scale;
  }
#endif
  return FALSE;
}

// Nesse caso o Flutter desenha na CPU, o que o GTK escala certo em qualquer
// tela. Quem define FLUTTER_LINUX_RENDERER escolhe por conta própria.
static void choose_renderer(GdkDisplay* display, FlDartProject* project) {
  if (g_getenv("FLUTTER_LINUX_RENDERER") != nullptr ||
      !has_mixed_wayland_scales(display)) {
    return;
  }
  g_message("Telas com escalas diferentes: desenhando sem a GPU.");
  g_setenv("FLUTTER_LINUX_RENDERER", "software", TRUE);
  fl_dart_project_set_enable_impeller(project, FALSE);
}

// O tamanho inicial cabe em qualquer tela ligada, porque no Wayland não se sabe
// antes em qual a janela vai abrir; a folga é para a barra do sistema e o
// título.
static void set_window_size(GtkWindow* window) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  int width = 1280;
  int height = 720;
  for (int i = 0; i < gdk_display_get_n_monitors(display); i++) {
    GdkRectangle area;
    gdk_monitor_get_workarea(gdk_display_get_monitor(display, i), &area);
    width = MIN(width, area.width * 9 / 10);
    height = MIN(height, area.height * 85 / 100);
  }
  gtk_window_set_default_size(window, width, height);

  GdkGeometry minimum = {};
  minimum.min_width = MIN(800, width);
  minimum.min_height = MIN(560, height);
  gtk_window_set_geometry_hints(window, nullptr, &minimum, GDK_HINT_MIN_SIZE);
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
  set_window_size(window);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "PlatformApp");
  set_window_icon(window);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);
  choose_renderer(gtk_widget_get_display(GTK_WIDGET(window)), project);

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
