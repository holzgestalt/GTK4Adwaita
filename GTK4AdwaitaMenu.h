#import <AppKit/AppKit.h>
#include <gtk/gtk.h>

BOOL GTK4TrackNativeMenu(NSMenuView *view, NSEvent *event);
BOOL GTK4ShowNativeMenu(NSMenu *menu, NSRect screenRect, NSWindow *owner);
BOOL GTK4AdwaitaShowMenuAtWidget(NSMenu *menu, GtkWidget *anchor, const GdkRectangle *rect);
