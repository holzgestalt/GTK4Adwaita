#import <AppKit/AppKit.h>
#include <gtk/gtk.h>
/* Custom AppKit drawing lives inside a GTK scene node. No child X window. */
BOOL GTK4AdwaitaCanWrapView(NSView *view);
GtkWidget *GTK4AdwaitaCustomViewNew(NSView *view, CGFloat scale);
/* AppKit's modifier flags for GDK's. Ctrl is the Command key, as in GNOME
 * applications, GNUstep's Wayland backend and the theme's menus, which show
 * a Command key equivalent as Ctrl: Ctrl+N is a menu's Command-N. Super is
 * one as well, for a Mac keyboard's Command key. */
NSUInteger GTK4AdwaitaModifierFlags(GdkModifierType state);
BOOL GTK4AdwaitaIsCustomView(GtkWidget *widget);
/* A view a scene can't show natively, and its subviews, drawn by AppKit. Its
 * input goes through AppKit's event queue, which hit-tests its subviews. */
// The height of the theme's native inputs, in points.
#define GTK4AdwaitaInputHeight 24
GtkWidget *GTK4AdwaitaIslandViewNew(NSView *view, CGFloat scale);
/* Refresh cached measurements and, after geometry readback, dirty layout. */
void GTK4AdwaitaUpdateIsland(GtkWidget *widget, BOOL placed);
void GTK4AdwaitaCustomViewInvalidate(GtkWidget *widget, NSRect rect);
void GTK4AdwaitaCustomViewSetScale(GtkWidget *widget,CGFloat scale);
/* GTK4_ADWAITA_SHOW_STACKS=1 outlines every stack view in green: the GTK box
 * of a native one, and in an island each one AppKit lays out and draws. */
BOOL GTK4AdwaitaOutlineStacks(void);
void GTK4AdwaitaOutlineStackWidget(GtkWidget *widget);
/* Window fallback content is composed and hit-tested by GTK, never by an
 * overlapping backend X window. The host owns the source decoration view. */
GtkWidget *GTK4AdwaitaWindowContentNew(NSView *view, CGFloat scale);
void GTK4AdwaitaWindowContentDetach(GtkWidget *widget);
