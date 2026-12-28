#import <AppKit/AppKit.h>
#include <gtk/gtk.h>

BOOL GTK4TrackNativeMenu(NSMenuView *view, NSEvent *event);
BOOL GTK4ShowNativeMenu(NSMenu *menu, NSRect screenRect, NSWindow *owner);
BOOL GTK4RunNativeMenu(NSMenu *menu, NSRect screenRect, NSWindow *owner);
BOOL GTK4AdwaitaShowMenuAtWidget(NSMenu *menu, GtkWidget *anchor, const GdkRectangle *rect);

// A native GtkPopoverMenuBar showing an NSMenu. SetMenu only rebuilds the
// GTK model when the menu's items change.
id GTK4AdwaitaMainMenuBarNew(void);
GtkWidget *GTK4AdwaitaMainMenuBarWidget(id bar);
void GTK4AdwaitaMainMenuBarSetMenu(id bar, NSMenu *menu);
