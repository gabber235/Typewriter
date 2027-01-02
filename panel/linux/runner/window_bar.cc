#include "window_bar.h"

struct _WindowBar {
  GObject parent_instance;
  GtkWindow* window;
  gboolean replaces;
  FlMethodChannel* channel;
  GtkGesture* presses;

  // The newest press, which the system wants to know to move the window.
  GdkEvent* press;

  // How many clicks in a row it makes.
  gint clicks;
};

G_DEFINE_TYPE(WindowBar, window_bar, G_TYPE_OBJECT)

static GdkWindowState window_state(WindowBar* self) {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  return window == nullptr ? static_cast<GdkWindowState>(0)
                           : gdk_window_get_state(window);
}

static gchar* setting(WindowBar* self, const gchar* name) {
  gchar* value = nullptr;
  g_object_get(gtk_widget_get_settings(GTK_WIDGET(self->window)), name, &value,
               nullptr);
  return value;
}

// The buttons in one side of a decoration layout such as
// "menu:minimize,maximize,close".
static FlValue* buttons_of(const gchar* side) {
  FlValue* buttons = fl_value_new_list();
  if (side == nullptr) return buttons;
  g_auto(GStrv) names = g_strsplit(side, ",", -1);
  for (gchar** name = names; *name != nullptr; name++) {
    g_strstrip(*name);
    if (g_str_equal(*name, "minimize") || g_str_equal(*name, "maximize") ||
        g_str_equal(*name, "close")) {
      fl_value_append_take(buttons, fl_value_new_string(*name));
    }
  }
  return buttons;
}

// Which buttons the panel draws, or null while it has no title bar.
static FlValue* controls(WindowBar* self) {
  GdkWindowState state = window_state(self);
  if (!self->replaces || (state & GDK_WINDOW_STATE_FULLSCREEN) != 0) {
    return fl_value_new_null();
  }
  g_autofree gchar* layout = setting(self, "gtk-decoration-layout");
  g_auto(GStrv) sides = g_strsplit(layout == nullptr ? "" : layout, ":", 2);
  const gchar* left = sides[0];
  const gchar* right = left == nullptr ? nullptr : sides[1];

  FlValue* controls = fl_value_new_map();
  fl_value_set_string_take(controls, "look", fl_value_new_string("round"));
  fl_value_set_string_take(controls, "left", buttons_of(left));
  fl_value_set_string_take(controls, "right", buttons_of(right));
  fl_value_set_string_take(
      controls, "maximized",
      fl_value_new_bool((state & GDK_WINDOW_STATE_MAXIMIZED) != 0));
  fl_value_set_string_take(
      controls, "active",
      fl_value_new_bool((state & GDK_WINDOW_STATE_FOCUSED) != 0));
  return controls;
}

static void tell(WindowBar* self) {
  if (self->channel == nullptr) return;
  g_autoptr(FlValue) value = controls(self);
  fl_method_channel_invoke_method(self->channel, "controls", value, nullptr,
                                  nullptr, nullptr);
}

static gboolean window_state_cb(WindowBar* self, GdkEventWindowState* event) {
  tell(self);
  return FALSE;
}

static void pressed_cb(WindowBar* self, gint count, gdouble x, gdouble y,
                       GtkGesture* gesture) {
  GdkEventSequence* sequence =
      gtk_gesture_single_get_current_sequence(GTK_GESTURE_SINGLE(gesture));
  const GdkEvent* event = gtk_gesture_get_last_event(gesture, sequence);
  if (event == nullptr) return;
  g_clear_pointer(&self->press, gdk_event_free);
  self->press = gdk_event_copy(event);
  self->clicks = count;
}

// Whether the press still goes on. A busy app asks for the drag after the
// release, and the window would then follow a pointer that holds nothing.
static bool is_held(const GdkEvent* press) {
  guint button = 0;
  if (!gdk_event_get_button(press, &button)) return true;
  GdkModifierType state = static_cast<GdkModifierType>(0);
  gdk_window_get_device_position(gdk_event_get_window(press),
                                 gdk_event_get_device(press), nullptr, nullptr,
                                 &state);
  return (state & GDK_BUTTON1_MASK) != 0;
}

static void drag(WindowBar* self) {
  if (self->press == nullptr || !is_held(self->press)) return;
  // The system keeps the rest of the press, so Flutter has to hear that it lost
  // it.
  GtkWidget* pressed = gtk_get_event_widget(self->press);
  if (pressed != nullptr) {
    GdkEvent* lost = gdk_event_new(GDK_GRAB_BROKEN);
    lost->grab_broken.window =
        GDK_WINDOW(g_object_ref(gtk_widget_get_window(pressed)));
    lost->grab_broken.send_event = TRUE;
    gtk_widget_event(pressed, lost);
    gdk_event_free(lost);
  }

  guint button = GDK_BUTTON_PRIMARY;
  gdk_event_get_button(self->press, &button);
  gdouble x = 0, y = 0;
  gdk_event_get_root_coords(self->press, &x, &y);
  gtk_window_begin_move_drag(self->window, button, static_cast<gint>(x),
                             static_cast<gint>(y),
                             gdk_event_get_time(self->press));
  g_clear_pointer(&self->press, gdk_event_free);
}

static void maximize(WindowBar* self) {
  if ((window_state(self) & GDK_WINDOW_STATE_MAXIMIZED) != 0) {
    gtk_window_unmaximize(self->window);
  } else {
    gtk_window_maximize(self->window);
  }
}

// Does what the person chose for a click on a title bar.
static void act(WindowBar* self, const gchar* click) {
  g_autofree gchar* action = setting(self, click);
  if (action == nullptr) return;
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (g_str_has_prefix(action, "toggle-maximize")) {
    maximize(self);
  } else if (g_str_equal(action, "minimize")) {
    gtk_window_iconify(self->window);
  } else if (g_str_equal(action, "lower")) {
    gdk_window_lower(window);
  } else if (g_str_equal(action, "menu") && self->press != nullptr) {
    gdk_window_show_window_menu(window, self->press);
  }
}

static void click(WindowBar* self) {
  if (self->clicks == 0 || self->clicks % 2 != 0) return;
  // A busy app tells of both clicks after the second one, and they make one
  // double click.
  self->clicks = 0;
  act(self, "gtk-titlebar-double-click");
}

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  WindowBar* self = WINDOW_BAR(user_data);
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlValue) result = nullptr;
  if (g_str_equal(method, "controls")) {
    result = controls(self);
  } else if (g_str_equal(method, "drag")) {
    drag(self);
  } else if (g_str_equal(method, "click")) {
    click(self);
  } else if (g_str_equal(method, "menu")) {
    act(self, "gtk-titlebar-right-click");
  } else if (g_str_equal(method, "minimize")) {
    gtk_window_iconify(self->window);
  } else if (g_str_equal(method, "maximize")) {
    maximize(self);
  } else if (g_str_equal(method, "close")) {
    gtk_window_close(self->window);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, result, nullptr);
}

// Lets go of the window while it is still there.
static void let_go(WindowBar* self) {
  g_clear_object(&self->channel);
  g_clear_object(&self->presses);
  g_clear_pointer(&self->press, gdk_event_free);
}

static void window_bar_dispose(GObject* object) {
  let_go(WINDOW_BAR(object));
  G_OBJECT_CLASS(window_bar_parent_class)->dispose(object);
}

static void window_bar_class_init(WindowBarClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = window_bar_dispose;
}

static void window_bar_init(WindowBar* self) {}

WindowBar* window_bar_new(GtkWindow* window, gboolean replaces) {
  WindowBar* self = WINDOW_BAR(g_object_new(window_bar_get_type(), nullptr));
  // The window owns the bar.
  self->window = window;
  self->replaces = replaces;
  gtk_window_set_title(window, "Typewriter");
  g_signal_connect_object(window, "destroy", G_CALLBACK(let_go), self,
                          G_CONNECT_SWAPPED);
  if (!replaces) return self;

  // A title bar that is never shown takes no room, while GTK still draws the
  // shadow and the edges that resize the window.
  gtk_window_set_titlebar(window, gtk_event_box_new());

  self->presses = gtk_gesture_multi_press_new(GTK_WIDGET(window));
  gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(self->presses), 0);
  gtk_event_controller_set_propagation_phase(
      GTK_EVENT_CONTROLLER(self->presses), GTK_PHASE_CAPTURE);
  g_signal_connect_object(self->presses, "pressed", G_CALLBACK(pressed_cb),
                          self, G_CONNECT_SWAPPED);

  g_signal_connect_object(window, "window-state-event",
                          G_CALLBACK(window_state_cb), self, G_CONNECT_SWAPPED);
  g_signal_connect_object(gtk_widget_get_settings(GTK_WIDGET(window)),
                          "notify::gtk-decoration-layout", G_CALLBACK(tell),
                          self, G_CONNECT_SWAPPED);
  return self;
}

void window_bar_attach(WindowBar* self, FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "typewriter/window_bar", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->channel, method_call_cb, self,
                                            nullptr);
}
