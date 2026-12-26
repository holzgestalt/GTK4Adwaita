#import <Foundation/Foundation.h>
#include <gtk/gtk.h>
#import "GTK4AdwaitaGuard.h"

/* An exception raised in a handler GTK calls stops at the guard: GLib's
   emission returns normally and the object's next emission still works. */
static int calls, swappedCalls, sources;

static void throwingChanged(GtkAdjustment *adjustment, gpointer data)
{
  calls++;
  [NSException raise:NSInvalidArgumentException format:@"handler %d", calls];
}
static void swappedChanged(gpointer data, GtkAdjustment *adjustment)
{
  if (data == (gpointer)&swappedCalls && GTK_IS_ADJUSTMENT(adjustment)) swappedCalls++;
}
static gboolean throwingSource(gpointer data)
{
  sources++;
  [NSException raise:NSInvalidArgumentException format:@"source"];
  return G_SOURCE_CONTINUE;
}
GTK4_GUARDED_SOURCE(throwingSource)

int main(void)
{
  @autoreleasepool {
    GtkAdjustment *adjustment = g_object_ref_sink(gtk_adjustment_new(0, 0, 100, 1, 10, 0));
    g_signal_connect(adjustment, "value-changed", G_CALLBACK(throwingChanged), NULL);
    g_signal_connect_swapped(adjustment, "value-changed", G_CALLBACK(swappedChanged), &swappedCalls);
    for (int i = 1; i <= 3; i++) gtk_adjustment_set_value(adjustment, i);
    // A handler that was skipped by an unwinding exception wouldn't run.
    if (calls != 3 || swappedCalls != 3) {
      fprintf(stderr, "guard: handlers ran %d and %d times, expected 3\n", calls, swappedCalls);
      return 1;
    }
    g_signal_handlers_disconnect_by_data(adjustment, &swappedCalls);
    gtk_adjustment_set_value(adjustment, 10);
    if (swappedCalls != 3) { fprintf(stderr, "guard: disconnect by data failed\n"); return 1; }
    g_object_unref(adjustment);

    // A guarded source that raises is removed, and the loop goes on.
    g_idle_add(throwingSourceGuarded, NULL);
    for (int i = 0; i < 5; i++) g_main_context_iteration(NULL, FALSE);
    if (sources != 1) { fprintf(stderr, "guard: source ran %d times, expected 1\n", sources); return 1; }
    printf("guard: ok\n");
  }
  return 0;
}
