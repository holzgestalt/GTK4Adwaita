/* GTK calls the theme from C frames: signal emission, widget vfuncs and main
   loop sources. An Objective-C exception that unwinds through them skips
   GLib's cleanup and leaves state that points into dead stack frames (a
   signal's emission list, for one), so a later signal emission crashes.
   Code GTK calls catches exceptions at the boundary and reports them as
   AppKit does for an action.

   Import this after every other header: it replaces GLib's g_signal_connect
   macros, so handlers connected with them are guarded. A handler connected
   that way doesn't match g_signal_handlers_disconnect_by_func(); disconnect
   such a handler by data or by id. */
#import <AppKit/NSApplication.h>
#include <gtk/gtk.h>

static inline void GTK4AdwaitaReportException(NSException *exception)
{
  if (NSApp) [NSApp reportException:exception];
  else NSLog(@"GTK4Adwaita: %@: %@", [exception name], [exception reason]);
}

#define GTK4_GUARD(...) \
  @try { __VA_ARGS__ } @catch (NSException *gtk4Exception) { GTK4AdwaitaReportException(gtk4Exception); }

/* GdkEvent is a fundamental type the generic GLib marshaller cannot pass
   through libffi. Let GTK marshal the legacy controller's event signal
   and catch exceptions in the typed callback instead. */
#define GTK4_GUARDED_EVENT(function) \
  static gboolean function##Guarded(GtkEventControllerLegacy *controller, GdkEvent *event, gpointer data) \
  { GTK4_GUARD(return function(controller, event, data);) return FALSE; }
#define GTK4_CONNECT_EVENT(controller, function, data) \
  g_signal_connect_data(controller, "event", G_CALLBACK(function##Guarded), data, NULL, 0)

__attribute__((unused)) static void GTK4AdwaitaGuardedMarshal(GClosure *closure, GValue *result, guint count,
  const GValue *values, gpointer hint, gpointer data)
{
  GTK4_GUARD(g_cclosure_marshal_generic(closure, result, count, values, hint, NULL);)
}

static inline gulong GTK4AdwaitaSignalConnect(gpointer instance, const char *signal,
  GCallback callback, gpointer data, GClosureNotify destroy, GConnectFlags flags)
{
  GClosure *closure = (flags & G_CONNECT_SWAPPED) ? g_cclosure_new_swap(callback, data, destroy)
    : g_cclosure_new(callback, data, destroy);
  g_closure_set_meta_marshal(closure, NULL, GTK4AdwaitaGuardedMarshal);
  return g_signal_connect_closure(instance, signal, closure, (flags & G_CONNECT_AFTER) != 0);
}

#undef g_signal_connect
#undef g_signal_connect_after
#undef g_signal_connect_swapped
#define g_signal_connect(instance, signal, callback, data) \
  GTK4AdwaitaSignalConnect((instance), (signal), (callback), (data), NULL, 0)
#define g_signal_connect_after(instance, signal, callback, data) \
  GTK4AdwaitaSignalConnect((instance), (signal), (callback), (data), NULL, G_CONNECT_AFTER)
#define g_signal_connect_swapped(instance, signal, callback, data) \
  GTK4AdwaitaSignalConnect((instance), (signal), (callback), (data), NULL, G_CONNECT_SWAPPED)

/* Guarded copies of vfuncs and main loop sources, named <function>Guarded. */
#define GTK4_GUARDED_SNAPSHOT(function) \
  static void function##Guarded(GtkWidget *widget, GtkSnapshot *snapshot) \
  { GTK4_GUARD(function(widget, snapshot);) }
#define GTK4_GUARDED_MEASURE(function) \
  static void function##Guarded(GtkWidget *widget, GtkOrientation orientation, int forSize, \
    int *minimum, int *natural, int *minimumBaseline, int *naturalBaseline) \
  { GTK4_GUARD(function(widget, orientation, forSize, minimum, natural, minimumBaseline, naturalBaseline);) }
#define GTK4_GUARDED_ALLOCATE(function) \
  static void function##Guarded(GtkWidget *widget, int width, int height, int baseline) \
  { GTK4_GUARD(function(widget, width, height, baseline);) }
#define GTK4_GUARDED_SOURCE(function) \
  static gboolean function##Guarded(gpointer data) \
  { @try { return function(data); } \
    @catch (NSException *gtk4Exception) { GTK4AdwaitaReportException(gtk4Exception); } \
    return G_SOURCE_REMOVE; }
