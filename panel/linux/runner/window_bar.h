#ifndef WINDOW_BAR_H_
#define WINDOW_BAR_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

G_DECLARE_FINAL_TYPE(WindowBar, window_bar, WINDOW, BAR, GObject)

/**
 * window_bar_new:
 * @window: a window that is not shown yet.
 * @replaces: whether the panel draws the title bar of @window. When not, the
 *   window manager does.
 *
 * Lets the top bar of the panel be the title bar of @window. Flutter hears which
 * buttons to draw there, and says when the window should move.
 */
WindowBar* window_bar_new(GtkWindow* window, gboolean replaces);

/** Connects the bar to the panel in @view, which fills the window. */
void window_bar_attach(WindowBar* self, FlView* view);

#endif  // WINDOW_BAR_H_
