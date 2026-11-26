#import <AppKit/AppKit.h>
#include <gtk/gtk.h>
/* Custom AppKit drawing lives inside a GTK scene node. No child X window. */
BOOL GTK4AdwaitaCanWrapView(NSView *view);
GtkWidget *GTK4AdwaitaCustomViewNew(NSView *view, CGFloat scale);
BOOL GTK4AdwaitaIsCustomView(GtkWidget *widget);
void GTK4AdwaitaCustomViewInvalidate(GtkWidget *widget, NSRect rect);
void GTK4AdwaitaCustomViewSetScale(GtkWidget *widget,CGFloat scale);
/* Window fallback content is composed and hit-tested by GTK, never by an
 * overlapping backend X window. The host owns the source decoration view. */
GtkWidget *GTK4AdwaitaWindowContentNew(NSView *view, CGFloat scale);
void GTK4AdwaitaWindowContentDetach(GtkWidget *widget);
