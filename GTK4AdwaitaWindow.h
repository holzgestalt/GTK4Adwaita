#import <GNUstepGUI/GSWindowDecorationView.h>
#include <gtk/gtk.h>

BOOL GTK4AdwaitaWindowsAvailable(void);
int GTK4AdwaitaDisplayScale(void);
GtkWindow *GTK4AdwaitaHostForWindow(NSWindow *window);
GtkWidget *GTK4AdwaitaWidgetForView(NSView *view);
GtkWidget *GTK4AdwaitaWindowContent(GtkWindow *host);

@class GTK4AdwaitaControls;

@interface GTK4AdwaitaWindowDecorationView : GSWindowDecorationView
{
@public
  GtkWidget *_host;
  GtkWidget *_header;
  GtkWidget *_nativeContent;
  GtkWidget *_nativeBackground;
  GtkWidget *_appKitContent;
  GtkWidget *_appKitClip;
  NSHashTable *_nativeTables;
  GTK4AdwaitaControls *_nativeControls;
  NSArray *_nativeRegions;
  GtkWidget *_nativeToolbar;
  GtkWidget *_nativeToolbarItems;
  GtkWidget *_nativeToolbarSearch;
  GtkWidget *_nativeToolbarSearchRows;
  CGFloat _toolbarSearchHeight;
  GtkWidget *_nativeToolbarSelections;
  GtkWidget *_toolbarOverflow;
  id _mainMenuBar;
  NSArray *_toolbarSignature;
  NSMutableArray *_toolbarSelectionBridges;
  CGFloat _toolbarExtraHeight;
  CGFloat _menuBodyOffset;
  BOOL _hasMenuBodyOffset;
  BOOL _updatingToolbar;
  gint64 _toolbarValidationTime;
  NSTimer *_hostTimer;
  int _windowNumber;
  BOOL _placing;
  BOOL _wantedVisible;
  // A newly shown host stays transparent until AppKit has taken the size
  // the compositor gave it and its layout has settled, so its first visible
  // frame shows the final layout.
  BOOL _awaitingHostSize;
  gint64 _shownTime;
  gint64 _layoutChangeFrame, _layoutChangeTime;
  // What the native controls last mirrored: AppKit's view changes, GTK's
  // frame, the body's place and the scale. While all stay, the controls
  // are mirrored again only after a while.
  BOOL _hasMirrored;
  NSUInteger _mirroredChanges;
  gint64 _mirroredFrame, _mirroredTime;
  graphene_rect_t _mirroredBody;
  CGFloat _mirroredFactor;
  NSArray *_shownLayout;
  NSSize _lastHostSize;
  NSSize _requestedHostSize;
  NSPoint _requestedOrigin;
  gint64 _sizeRequestTime;
  gint64 _nextSizeRequest;
  NSSize _nativeMinSize;
}
- (void)synchronizeNativeWindow:(id)sender;
/** Shows menu as a native GTK menu bar over the strip AppKit reserves for
 * its in-window menu, or removes it when menu is nil. */
- (void)setNativeMainMenu:(NSMenu *)menu;
@end

// A borderless window: shown in a popover of its parent's GTK window while
// it is the child window of one.
@interface GTK4AdwaitaChildWindowView : GSBackendWindowDecorationView
{
  GtkWidget *_popover;
  GtkWidget *_content;
  GtkWidget *_parentHost;
  int _number;
}
@end
