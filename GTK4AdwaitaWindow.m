#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaImages.h"
#import "GTK4AdwaitaMenu.h"
#import "GTK4AdwaitaTable.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaClip.h"
#import "GTK4AdwaitaCustomView.h"
#import <GNUstepGUI/GSToolbarView.h>

// Keep the AppKit view attached for toolbar ownership and validation.
@interface GSWindowDecorationView (GTK4AdwaitaToolbarPrivate)
- (void)addToolbarView:(GSToolbarView *)view;
- (void)removeToolbarView:(GSToolbarView *)view;
- (void)adjustToolbarView:(GSToolbarView *)view;
@end
@interface NSToolbar (GTK4AdwaitaPrivate)
- (GSToolbarView *)_toolbarView;
@end
@interface GSToolbarView (GTK4AdwaitaPrivate)
- (CGFloat)_heightFromLayout;
@end
#include <adwaita.h>
#include <gdk/wayland/gdkwayland.h>
#include <math.h>
#import "GTK4AdwaitaGuard.h"

BOOL GTK4AdwaitaWindowsAvailable(void)
{
  if (g_strcmp0(g_getenv("GTK_CSD"), "0") == 0) return NO;
  if (g_getenv("GTK4_NATIVE_WINDOWS") && !strcmp(g_getenv("GTK4_NATIVE_WINDOWS"), "0")) return NO;
  if (![GSCurrentServer() isKindOfClass:NSClassFromString(@"WaylandServer")]
      || !GDK_IS_WAYLAND_DISPLAY(gdk_display_get_default())) return NO;
  return YES;
}
int GTK4AdwaitaDisplayScale(void)
{
  GdkDisplay *display = gdk_display_get_default();
  if (!display) return 1;
  GListModel *monitors = gdk_display_get_monitors(display);
  GdkMonitor *monitor = g_list_model_get_item(monitors, 0);
  int scale = monitor ? gdk_monitor_get_scale_factor(monitor) : 1;
  if (monitor) g_object_unref(monitor);
  return MAX(1, scale);
}
GtkWindow *GTK4AdwaitaHostForWindow(NSWindow *window)
{
  NSView *view = [window contentView];
  while ([view superview]) view = [view superview];
  if ([view isKindOfClass:[GTK4AdwaitaWindowDecorationView class]])
    return GTK_WINDOW(((GTK4AdwaitaWindowDecorationView *)view)->_host);
  return NULL;
}
GtkWidget *GTK4AdwaitaWindowContent(GtkWindow *host)
{
  AdwToolbarView *toolbar = ADW_TOOLBAR_VIEW(adw_window_get_content(ADW_WINDOW(host)));
  return adw_toolbar_view_get_content(toolbar);
}
GtkWidget *GTK4AdwaitaWidgetForView(NSView *source)
{
  NSView *view=source.window.contentView;
  while(view.superview) view=view.superview;
  if([view isKindOfClass:[GTK4AdwaitaWindowDecorationView class]])
    {
      GtkWidget *widget=[((GTK4AdwaitaWindowDecorationView *)view)->_nativeControls widgetForView:source];
      GtkWidget *scroller=widget?g_object_get_data(G_OBJECT(widget),"appkit-scroll-widget"):NULL;
      return scroller?:widget;
    }
  return NULL;
}
static CGFloat nativeTitleHeight(void)
{
  static CGFloat height;
  if (!height) {
    GtkWidget *host = adw_window_new();
    g_object_ref_sink(host);
    GtkWidget *bar = adw_header_bar_new();
    AdwToolbarView *toolbar = ADW_TOOLBAR_VIEW(adw_toolbar_view_new());
    adw_toolbar_view_add_top_bar(toolbar, bar);
    adw_window_set_content(ADW_WINDOW(host), GTK_WIDGET(toolbar));
    gtk_widget_realize(host);
    int minimum, natural;
    gtk_widget_measure(bar, GTK_ORIENTATION_VERTICAL, -1, &minimum, &natural, NULL, NULL);
    height = MAX(1, natural);
    gtk_window_destroy(GTK_WINDOW(host));
    g_object_unref(host);
  }
  return height;
}
static BOOL hostedStyle(NSUInteger style)
{
  return (style & NSTitledWindowMask) && !(style & (NSIconWindowMask | NSMiniWindowMask));
}
static gboolean hostClose(GtkWindow *host, gpointer data)
{
  GTK4AdwaitaWindowDecorationView *view = [(id)data retain];
  NSWindow *owner = [view window];
  if (![NSApp modalWindow] || [NSApp modalWindow] == owner || [owner worksWhenModal])
    [owner performClose:nil];
  [view release];
  return TRUE; // AppKit decides whether an edited document may close.
}
static BOOL nativeContentContainsWidget(GTK4AdwaitaWindowDecorationView *view,GtkWidget *widget)
{
  if(!widget) return NO;
  if(view->_nativeContent && gtk_widget_is_ancestor(widget,view->_nativeContent)) return YES;
  for(GtkWidget *ancestor=widget;ancestor;ancestor=gtk_widget_get_parent(ancestor))
    if(g_object_get_data(G_OBJECT(ancestor),"appkit-native-scene")) return YES;
  return NO;
}
static BOOL nativeToolbarHasFocus(GTK4AdwaitaWindowDecorationView *view)
{
  GtkWidget *focus = gtk_root_get_focus(GTK_ROOT(view->_host));
  return focus && ((view->_nativeToolbar && gtk_widget_is_ancestor(focus, view->_nativeToolbar))
    || (view->_nativeToolbarSearch && gtk_widget_is_ancestor(focus, view->_nativeToolbarSearch))
    || (view->_nativeToolbarSearchRows && gtk_widget_is_ancestor(focus, view->_nativeToolbarSearchRows))
    || focus==view->_appKitContent
    || nativeContentContainsWidget(view,focus));
}
static void toolbarItemReleased(gpointer item) { [(id)item release]; }
static void toolbarClicked(GtkButton *button, gpointer data)
{
  NSToolbarItem *item = [(id)data retain];
  NSControl *control = (id)[item view];
  if ([control isKindOfClass:[NSButton class]]) {
    NSMenu *menu = [control menu];
    if (menu) {
      GTK4AdwaitaShowMenuAtWidget(menu, GTK_WIDGET(button), NULL);
    } else [(NSButton *)control performClick:nil];
    [item release]; return;
  }
  NSToolbar *toolbar = [item toolbar];
  id delegate = [toolbar delegate];
  if ([delegate respondsToSelector:@selector(toolbarSelectableItemIdentifiers:)]
      && [[delegate toolbarSelectableItemIdentifiers:toolbar] containsObject:[item itemIdentifier]])
    [toolbar setSelectedItemIdentifier:[item itemIdentifier]];
  [NSApp sendAction:[item action] to:[item target] from:item];
  [item release];
}
static void toolbarSearchChanged(GtkEditable *entry, gpointer data)
{
  NSSearchField *field = (id)[[(NSToolbarItem *)data view] retain];
  NSString *text = [NSString stringWithUTF8String:gtk_editable_get_text(GTK_EDITABLE(entry))];
  if (![[field stringValue] isEqual:text]) {
    BOOL wasSearching = [[field stringValue] length] > 0, searching = [text length] > 0;
    [field setStringValue:text];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:field];
    [field sendAction:[field action] to:[field target]];
    id delegate = [field delegate];
    if (searching && !wasSearching && [delegate respondsToSelector:@selector(searchFieldDidStartSearching:)])
      [delegate searchFieldDidStartSearching:field];
    if (!searching && wasSearching && [delegate respondsToSelector:@selector(searchFieldDidEndSearching:)])
      [delegate searchFieldDidEndSearching:field];
  }
  [field release];
}
static void toolbarSearchIconReleased(GtkEntry *entry, GtkEntryIconPosition icon, gpointer data)
{
  if (icon == GTK_ENTRY_ICON_SECONDARY) {
    gtk_editable_set_text(GTK_EDITABLE(entry), "");
    return;
  }
  NSSearchField *field = (id)[(NSToolbarItem *)data view];
  NSMenu *template = [(NSSearchFieldCell *)[field cell] searchMenuTemplate];
  if (!template) return;
  NSMenu *menu = [[NSMenu alloc] initWithTitle:[template title]];
  [menu setAutoenablesItems:[template autoenablesItems]];
  [menu setDelegate:[template delegate]];
  for (NSMenuItem *item in [template itemArray]) {
    // These template tags are placeholders for the AppKit recent-search picker.
    NSInteger tag = [item tag];
    if (tag < NSSearchFieldRecentsTitleMenuItemTag || tag > NSSearchFieldNoRecentsMenuItemTag)
      [menu addItem:[[item copy] autorelease]];
  }
  GdkRectangle rect;
  gtk_entry_get_icon_area(entry, GTK_ENTRY_ICON_PRIMARY, &rect);
  GTK4AdwaitaShowMenuAtWidget(menu, GTK_WIDGET(entry), &rect);
  [menu release];
}
static void toolbarSegmentClicked(GtkButton *button, gpointer data)
{
  NSToolbarItem *item = [(id)data retain];
  NSSegmentedControl *control = (id)[item view];
  NSInteger segment = GPOINTER_TO_INT(g_object_get_data(G_OBJECT(button), "appkit-segment"));
  if ([control trackingMode] == NSSegmentSwitchTrackingSelectAny)
    [control setSelected:![control isSelectedForSegment:segment] forSegment:segment];
  else [control setSelectedSegment:segment];
  [control sendAction:[control action] to:[control target]];
  [item release];
}
static int nativeToolbarIconSize(void)
{
  // GTK measurements are logical pixels. Only the backing texture is scaled.
  GtkWidget *image = gtk_image_new_from_icon_name("image-missing");
  g_object_ref_sink(image);
  gtk_image_set_icon_size(GTK_IMAGE(image), GTK_ICON_SIZE_NORMAL);
  int minimum, natural;
  gtk_widget_measure(image, GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, NULL, NULL);
  g_object_unref(image);
  return MAX(1, natural);
}
static GtkWidget *toolbarImage(NSImage *image, int scale, int iconSize)
{
  // Replace standard template bitmaps with semantically equivalent GTK
  // symbolic sources. Unknown names and missing theme icons keep their artwork.
  const char *symbol=GTK4AdwaitaSymbolicIconForImage(image);
  if(symbol) {
    GtkWidget *widget=gtk_image_new_from_icon_name(symbol);
    gtk_image_set_pixel_size(GTK_IMAGE(widget),iconSize);
    return widget;
  }
  NSSize size = [image size];
  if (size.width <= 0 || size.height <= 0) return NULL;
  // Render the source at GTK's destination density. TIFFRepresentation can
  // freeze a PDF at its original (often 16-point) resolution before GTK scales it.
  NSCachedImageRep *canvas = [[NSCachedImageRep alloc]
    initWithSize:NSMakeSize(iconSize, iconSize)
    pixelsWide:iconSize * MAX(1, scale) pixelsHigh:iconSize * MAX(1, scale)
    depth:[[NSScreen mainScreen] depth] separate:YES alpha:YES];
  NSBitmapImageRep *rep = nil;
  [[[canvas window] contentView] lockFocus];
  @try {
    NSRect bounds = NSMakeRect(0, 0, iconSize, iconSize);
    NSRectFillUsingOperation(bounds, NSCompositeClear);
    [[NSColor blackColor] set];
    CGFloat fit = MIN(iconSize / size.width, iconSize / size.height);
    NSRect target = NSMakeRect((iconSize - size.width * fit) / 2,
      (iconSize - size.height * fit) / 2, size.width * fit, size.height * fit);
    [image drawInRect:target fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1];
    rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:bounds] autorelease];
  } @finally {
    [[[canvas window] contentView] unlockFocus];
    [canvas release];
  }
  NSData *png = [rep representationUsingType:NSPNGFileType properties:[NSDictionary dictionary]];
  if (!png) return NULL;
  GBytes *bytes = g_bytes_new([png bytes], [png length]);
  GdkTexture *texture = gdk_texture_new_from_bytes(bytes, NULL);
  g_bytes_unref(bytes);
  if (!texture) return NULL;
  GtkWidget *widget = gtk_image_new_from_paintable(GDK_PAINTABLE(texture));
  gtk_image_set_pixel_size(GTK_IMAGE(widget), iconSize);
  g_object_unref(texture);
  return widget;
}
static void hostActive(GObject *host, GParamSpec *spec, gpointer data)
{
  GTK4AdwaitaWindowDecorationView *view = data;
  if (!view->_windowNumber || !gtk_window_is_active(GTK_WINDOW(host))) return;
  NSWindow *owner = [view window];
  if ([NSApp modalWindow] && [NSApp modalWindow] != owner && ![owner worksWhenModal]) return;
  if ([owner isMiniaturized]) [owner deminiaturize:nil];
  [owner makeKeyWindow];
}

static void hostComputeSize(GdkToplevel *toplevel, GdkToplevelSize *size, gpointer data)
{
  GTK4AdwaitaWindowDecorationView *view = data;
  NSSize requested = view->_requestedHostSize;
  if (requested.width <= 0 || requested.height <= 0) return;

  GdkToplevelState state = gdk_toplevel_get_state(toplevel);
  if (state & (GDK_TOPLEVEL_STATE_MAXIMIZED | GDK_TOPLEVEL_STATE_FULLSCREEN |
               GDK_TOPLEVEL_STATE_TILED)) {
    view->_requestedHostSize = NSZeroSize;
    return;
  }

  // GTK handles the normal min size, decorations and compositor negotiation.
  // Apply an explicit AppKit size to the next allocation of a floating host.
  int width, height;
  gdk_toplevel_size_get_bounds(size, &width, &height);
  GdkSurface *surface = GDK_SURFACE(toplevel);
  int extraWidth = MAX(0, gdk_surface_get_width(surface) - gtk_widget_get_width(view->_host));
  int extraHeight = MAX(0, gdk_surface_get_height(surface) - gtk_widget_get_height(view->_host));
  gdk_toplevel_size_set_size(size, MIN(width, (int)requested.width + extraWidth),
                                 MIN(height, (int)requested.height + extraHeight));
}

static void requestHostSize(GtkWindow *window)
{
  GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
  GdkToplevelLayout *layout = gdk_toplevel_layout_new();
  gdk_toplevel_layout_set_resizable(layout, gtk_window_get_resizable(window));
  gdk_toplevel_present(GDK_TOPLEVEL(surface), layout);
  gdk_toplevel_layout_unref(layout);
}

// Preserve AppKit's Return default-action contract while GTK owns focus.
// GtkCheckButton otherwise consumes Return as its own toggle key binding.
static gboolean controlDefaultKey(GtkEventControllerKey *controller, guint keyval,
  guint keycode, GdkModifierType state, gpointer data)
{
  GTK4AdwaitaWindowDecorationView *view = data;
  if ((keyval != GDK_KEY_Return && keyval != GDK_KEY_KP_Enter)
      || (state & (GDK_CONTROL_MASK | GDK_ALT_MASK | GDK_SUPER_MASK | GDK_META_MASK))) return FALSE;
  GtkWidget *focus = gtk_root_get_focus(GTK_ROOT(view->_host));
  if (!nativeContentContainsWidget(view,focus)) return FALSE;
  // Native text entries retain their own activate signal and editing action.
  for (GtkWidget *widget = focus; widget && widget != view->_nativeContent; widget = gtk_widget_get_parent(widget))
    if (GTK_IS_EDITABLE(widget) || GTK_IS_TEXT_VIEW(widget) || GTK_IS_POPOVER(widget)
        || (widget==focus && g_object_get_data(G_OBJECT(widget),"appkit-custom-wrapper"))) return FALSE;
  GtkWidget *button = gtk_window_get_default_widget(GTK_WINDOW(view->_host));
  return button && gtk_widget_is_sensitive(button) && gtk_widget_get_mapped(button)
    ? gtk_widget_activate(button) : FALSE;
}

/* A Command key a native widget with the focus leaves, as Ctrl+N in a
   search field, is a key equivalent, as AppKit makes every key down first.
   Views AppKit draws take their keys themselves. */
static gboolean keyEquivalentKey(GtkEventControllerKey *controller, guint keyval,
  guint keycode, GdkModifierType state, gpointer data)
{
  GTK4AdwaitaWindowDecorationView *view = data;
  NSWindow *window = [view window];
  NSUInteger flags = GTK4AdwaitaModifierFlags(state) & ~NSAlphaShiftKeyMask;
  gunichar ch = gdk_keyval_to_unicode(keyval);
  if (!window || !(flags & NSCommandKeyMask) || !ch) return FALSE;
  char utf8[8] = {0}; g_unichar_to_utf8(ch, utf8);
  NSString *text = [NSString stringWithUTF8String:utf8];
  NSEvent *event = [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:flags
    timestamp:g_get_monotonic_time() / 1e6 windowNumber:[window windowNumber] context:nil
    characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:keycode];
  return [window performKeyEquivalent:event]
    || [[NSApp mainMenu] performKeyEquivalent:event]
    || [[NSApp servicesMenu] performKeyEquivalent:event];
}

@implementation GTK4AdwaitaWindowDecorationView
+ (void)offsets:(float *)l :(float *)r :(float *)t :(float *)b forStyleMask:(NSUInteger)style
{
  if (!hostedStyle(style)) {
    [GSBackendWindowDecorationView offsets:l :r :t :b forStyleMask:style];
    return;
  }
  *l = *r = *b = 0;
  *t = nativeTitleHeight() * GTK4AdwaitaDisplayScale();
}
+ (CGFloat)minFrameWidthWithTitle:(NSString *)title styleMask:(NSUInteger)style
{
  return hostedStyle(style) ? 240 * GTK4AdwaitaDisplayScale() : 0;
}
+ (id)newWindowDecorationViewWithFrame:(NSRect)frame window:(NSWindow *)window
{
  if (!hostedStyle([window styleMask]))
    return (id)[[GTK4AdwaitaChildWindowView alloc] initWithFrame:frame window:window];
  return [[self alloc] initWithFrame:frame window:window];
}
- (id)initWithFrame:(NSRect)frame window:(NSWindow *)owner
{
  if ((self = [super initWithFrame:frame window:owner])) {
    _host = adw_window_new();
    g_object_ref_sink(_host);
    // AppKit supplies its own minimum size in synchronizeNativeWindow:.
    gtk_widget_set_size_request(_host, 0, 0);
    gtk_window_set_title(GTK_WINDOW(_host), [[owner title] UTF8String]);
    gtk_window_set_deletable(GTK_WINDOW(_host), ([owner styleMask] & NSClosableWindowMask) != 0);
    gtk_window_set_resizable(GTK_WINDOW(_host), ([owner styleMask] & NSResizableWindowMask) != 0);
    _header = adw_header_bar_new();
    adw_header_bar_set_show_title(ADW_HEADER_BAR(_header), [owner titleVisibility] != NSWindowTitleHidden);
    AdwToolbarView *toolbar = ADW_TOOLBAR_VIEW(adw_toolbar_view_new());
    adw_toolbar_view_add_top_bar(toolbar, _header);
    adw_window_set_content(ADW_WINDOW(_host), GTK_WIDGET(toolbar));
    char *layout = NULL;
    g_object_get(gtk_settings_get_default(), "gtk-decoration-layout", &layout, NULL);
    if (layout) {
      char **sides = g_strsplit(layout, ":", 2);
      GString *filtered = g_string_new("");
      for (int side = 0; sides[side]; side++) {
        if (side) g_string_append_c(filtered, ':');
        char **controls = g_strsplit(sides[side], ",", -1);
        BOOL first = YES;
        for (int i = 0; controls[i]; i++) {
          if (!strcmp(controls[i], "minimize") && !([owner styleMask] & NSMiniaturizableWindowMask)) continue;
          if (!strcmp(controls[i], "maximize") && !([owner styleMask] & NSResizableWindowMask)) continue;
          if (!strcmp(controls[i], "close") && !([owner styleMask] & NSClosableWindowMask)) continue;
          if (!first) g_string_append_c(filtered, ',');
          g_string_append(filtered, controls[i]); first = NO;
        }
        g_strfreev(controls);
      }
      adw_header_bar_set_decoration_layout(ADW_HEADER_BAR(_header), filtered->str);
      g_string_free(filtered, TRUE);
      g_strfreev(sides);
      g_free(layout);
    }
    // GTK composites custom AppKit drawing beneath its live controls.
    _nativeContent = gtk_fixed_new();
    _nativeTables = [[NSHashTable weakObjectsHashTable] retain];
    _nativeControls = [[GTK4AdwaitaControls alloc] initWithHost:self];
    _nativeToolbarSearchRows = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    adw_toolbar_view_add_top_bar(toolbar, _nativeToolbarSearchRows);
    GtkWidget *contentOverlay = gtk_overlay_new();
    _nativeBackground = gtk_box_new(GTK_ORIENTATION_VERTICAL,0);
    gtk_widget_add_css_class(_nativeBackground,"background");
    gtk_overlay_set_child(GTK_OVERLAY(contentOverlay), _nativeBackground);
    CGFloat factor=owner.userSpaceScaleFactor/MAX(1,gtk_widget_get_scale_factor(_host));
    _appKitContent=GTK4AdwaitaWindowContentNew(self,factor);
    _appKitClip=GTK4AdwaitaClipNew(_appKitContent);
    gtk_fixed_put(GTK_FIXED(_nativeContent),_appKitClip,0,0);
    // GtkFixed measures its children's explicit requests. Keep a previous
    // viewport allocation from becoming a minimum for the next window size.
    // The zero-minimum container allocates the fixed layer at GTK's live size.
    GtkWidget *nativeViewport=GTK4AdwaitaClipNewFilling(_nativeContent);
    gtk_overlay_add_overlay(GTK_OVERLAY(contentOverlay), nativeViewport);
    // Native peers follow AppKit's pane allocation without imposing the last
    // allocation as a new minimum size on the entire GTK window.
    gtk_overlay_set_measure_overlay(GTK_OVERLAY(contentOverlay), nativeViewport, FALSE);
    adw_toolbar_view_set_content(toolbar, contentOverlay);
    gtk_widget_add_css_class(_host, "gnustep-native-window");
    GtkEventController *defaultKeys = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(defaultKeys, GTK_PHASE_CAPTURE);
    g_signal_connect(defaultKeys, "key-pressed", G_CALLBACK(controlDefaultKey), self);
    gtk_widget_add_controller(_host, defaultKeys);
    GtkEventController *equivalentKeys = gtk_event_controller_key_new();
    g_signal_connect(equivalentKeys, "key-pressed", G_CALLBACK(keyEquivalentKey), self);
    gtk_widget_add_controller(_host, equivalentKeys);
    g_signal_connect(_host, "close-request", G_CALLBACK(hostClose), self);
    g_signal_connect(_host, "notify::is-active", G_CALLBACK(hostActive), self);
  }
  return self;
}
// Unsupported custom views retain the normal AppKit toolbar below the header.
- (BOOL)canHostToolbar
{
  if (!hasToolbar) return NO;
  for (NSToolbarItem *item in [[window toolbar] items]) {
    NSView *view = [item view];
    if ([view isKindOfClass:[NSPopUpButton class]]) {
      if (![GTK4AdwaitaView supportsView:view]) return NO;
    } else if (view && ![view isKindOfClass:[NSSearchField class]]
               && ![view isKindOfClass:[NSButton class]]
               && ![view isKindOfClass:[NSSegmentedControl class]]) return NO;
  }
  return YES;
}
- (void)updateNativeToolbar
{
  if (!_host || _updatingToolbar) return;
  _updatingToolbar = YES;
  @try {
    NSToolbar *toolbar = [window toolbar];
    BOOL native = [self canHostToolbar];
    NSMutableArray *signature = [NSMutableArray arrayWithObjects:
      [NSNumber numberWithBool:native], [NSNumber numberWithInteger:[toolbar displayMode]],
      [NSNumber numberWithInteger:[toolbar sizeMode]],
      [NSNumber numberWithInt:gtk_widget_get_scale_factor(_host)], nil];
    if (native) for (NSToolbarItem *item in [toolbar items]) {
      NSView *view = [item view];
      BOOL hasSearchOptions = [view isKindOfClass:[NSSearchField class]]
        && [(NSSearchFieldCell *)[(NSSearchField *)view cell] searchMenuTemplate] != nil;
      [signature addObject:[NSArray arrayWithObjects:item, [NSNumber numberWithBool:hasSearchOptions], [item label] ?: @"",
        [item toolTip] ?: @"", [NSValue valueWithPointer:[item image]],
        [NSValue valueWithPointer:[item view]], nil]];
    }
    BOOL toolbarChanged = ![_toolbarSignature isEqual:signature];
    BOOL previousNative = _nativeToolbar != NULL;
    BOOL hadSignature = _toolbarSignature != nil;
    if (toolbarChanged) {
      [_toolbarSignature release]; _toolbarSignature = [signature copy];
      for (GTK4AdwaitaView *bridge in _toolbarSelectionBridges) [bridge invalidate];
      [_toolbarSelectionBridges removeAllObjects];
      if (_nativeToolbar) {
        adw_header_bar_remove(ADW_HEADER_BAR(_header), _nativeToolbar);
        adw_header_bar_remove(ADW_HEADER_BAR(_header), _nativeToolbarSearch);
        GtkWidget *row;
        while ((row = gtk_widget_get_first_child(_nativeToolbarSearchRows)))
          gtk_box_remove(GTK_BOX(_nativeToolbarSearchRows), row);
        _nativeToolbar = _nativeToolbarItems = _nativeToolbarSearch = _nativeToolbarSelections = _toolbarOverflow = NULL;
      }
      if (native) {
        int iconSize = nativeToolbarIconSize();
        // Keep the original flat-icon footprint while insetting its artwork.
        // GTK's image-button class still supplies the surrounding button padding.
        int flatIconSize = [toolbar sizeMode] == NSToolbarSizeModeSmall
          ? iconSize : (int)lround(iconSize * 1.25);
        int flatIconPadding = [toolbar sizeMode] == NSToolbarSizeModeSmall ? 0
          : MAX(0, ((int)lround(iconSize * 1.5) - flatIconSize) / 2);
        _nativeToolbar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
        gtk_widget_set_hexpand(_nativeToolbar, TRUE);
        GTK4AdwaitaSetTooltip(_nativeToolbar, [[window title] UTF8String]);
        _nativeToolbarItems = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
        _nativeToolbarSearch = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
        BOOL pinLeadingActions = NO;
        for (NSToolbarItem *item in [toolbar items])
          if ([[item view] isKindOfClass:[NSPopUpButton class]]) { pinLeadingActions = YES; break; }
        GtkWidget *scroller = gtk_scrolled_window_new();
        gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(scroller), GTK_POLICY_EXTERNAL, GTK_POLICY_NEVER);
        // Request enough room for the actions while keeping the viewport
        // shrinkable. Otherwise the header can allocate it zero width.
        gtk_scrolled_window_set_propagate_natural_width(GTK_SCROLLED_WINDOW(scroller), TRUE);
        gtk_widget_set_hexpand(scroller, TRUE);
        gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), _nativeToolbarItems);
        // Keep selection controls and their leading actions outside overflow.
        if (pinLeadingActions) {
          _nativeToolbarSelections = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
          gtk_box_append(GTK_BOX(_nativeToolbar), _nativeToolbarSelections);
        }
        gtk_box_append(GTK_BOX(_nativeToolbar), scroller);
        _toolbarOverflow = gtk_menu_button_new();
        gtk_menu_button_set_icon_name(GTK_MENU_BUTTON(_toolbarOverflow), "view-more-symbolic");
        GTK4AdwaitaSetTooltip(_toolbarOverflow, "More toolbar actions");
        GtkWidget *popover = gtk_popover_new();
        GtkWidget *overflowItems = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
        gtk_popover_set_child(GTK_POPOVER(popover), overflowItems);
        gtk_menu_button_set_popover(GTK_MENU_BUTTON(_toolbarOverflow), popover);
        gtk_box_append(GTK_BOX(_nativeToolbar), _toolbarOverflow);
        for (NSToolbarItem *item in [toolbar items]) {
          NSString *identifier = [item itemIdentifier];
          GtkWidget *widget;
          if ([identifier isEqual:NSToolbarSpaceItemIdentifier] || [identifier isEqual:NSToolbarFlexibleSpaceItemIdentifier]) {
            widget = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
            gtk_widget_set_size_request(widget, 12, -1);
            gtk_widget_set_hexpand(widget, [identifier isEqual:NSToolbarFlexibleSpaceItemIdentifier]);
          } else if ([identifier isEqual:NSToolbarSeparatorItemIdentifier]
                     || [identifier isEqual:@"NSToolbarSidebarTrackingSeparatorItemIdentifier"]
                     || (![item view] && ![item image] && ![item action])) {
            widget = gtk_separator_new(GTK_ORIENTATION_VERTICAL);
          } else if ([[item view] isKindOfClass:[NSPopUpButton class]]) {
            pinLeadingActions = NO;
            CGFloat scale = [window userSpaceScaleFactor] / MAX(1,gtk_widget_get_scale_factor(_host));
            GTK4AdwaitaView *bridge = [[GTK4AdwaitaView alloc] initWithView:[item view] scale:scale];
            if (!bridge) continue;
            if (!_toolbarSelectionBridges) _toolbarSelectionBridges = [NSMutableArray new];
            [_toolbarSelectionBridges addObject:bridge];
            widget = [bridge widget];
            [bridge release];
            gtk_box_append(GTK_BOX(_nativeToolbarSelections), widget);
            continue;
          } else if ([[item view] isKindOfClass:[NSSegmentedControl class]]) {
            NSSegmentedControl *control = (id)[item view];
            widget = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
            gtk_widget_add_css_class(widget, "linked");
            for (NSInteger segment = 0; segment < [control segmentCount]; segment++) {
              GtkWidget *part = gtk_toggle_button_new();
              GtkWidget *image = [control imageForSegment:segment] ? toolbarImage([control imageForSegment:segment], gtk_widget_get_scale_factor(_host), iconSize) : NULL;
              if (image) gtk_button_set_child(GTK_BUTTON(part), image);
              else gtk_button_set_label(GTK_BUTTON(part), [[control labelForSegment:segment] UTF8String]);
              GTK4AdwaitaSetTooltip(part, [[control labelForSegment:segment] UTF8String]);
              g_object_set_data(G_OBJECT(part), "appkit-segment", GINT_TO_POINTER(segment));
              g_signal_connect(part, "clicked", G_CALLBACK(toolbarSegmentClicked), item);
              gtk_box_append(GTK_BOX(widget), part);
            }
          } else if ([[item view] isKindOfClass:[NSSearchField class]]) {
            NSSearchField *field = (id)[item view];
            BOOL hasOptions = [(NSSearchFieldCell *)[field cell] searchMenuTemplate] != nil;
            GtkWidget *entry = hasOptions ? gtk_entry_new() : gtk_search_entry_new();
            if (hasOptions) {
              gtk_widget_add_css_class(entry, "search");
              gtk_entry_set_icon_from_icon_name(GTK_ENTRY(entry), GTK_ENTRY_ICON_PRIMARY, "system-search-symbolic");
              gtk_entry_set_icon_activatable(GTK_ENTRY(entry), GTK_ENTRY_ICON_PRIMARY, TRUE);
              gtk_entry_set_icon_tooltip_text(GTK_ENTRY(entry), GTK_ENTRY_ICON_PRIMARY,
                [NSLocalizedString(@"Search Options", @"Search field menu") UTF8String]);
              gtk_entry_set_icon_from_icon_name(GTK_ENTRY(entry), GTK_ENTRY_ICON_SECONDARY, "edit-clear-symbolic");
              gtk_entry_set_icon_activatable(GTK_ENTRY(entry), GTK_ENTRY_ICON_SECONDARY, TRUE);
              gtk_entry_set_icon_tooltip_text(GTK_ENTRY(entry), GTK_ENTRY_ICON_SECONDARY,
                [NSLocalizedString(@"Clear Search", @"Search field clear button") UTF8String]);
              g_signal_connect(entry, "icon-release", G_CALLBACK(toolbarSearchIconReleased), item);
            }
            gtk_widget_set_size_request(entry, 120, -1);
            gtk_editable_set_text(GTK_EDITABLE(entry), [[(NSSearchField *)[item view] stringValue] UTF8String]);
            g_object_set_data_full(G_OBJECT(entry), "appkit-search-item", [item retain], toolbarItemReleased);
            g_signal_connect(entry, hasOptions ? "changed" : "search-changed", G_CALLBACK(toolbarSearchChanged), item);
            widget = entry;
            if ([item isKindOfClass:[NSSearchToolbarItem class]]) {
              GtkWidget *bar = gtk_search_bar_new();
              gtk_search_bar_set_child(GTK_SEARCH_BAR(bar), entry);
              gtk_box_append(GTK_BOX(_nativeToolbarSearchRows), bar);

              widget = gtk_toggle_button_new();
              gtk_button_set_icon_name(GTK_BUTTON(widget), "system-search-symbolic");
              gtk_widget_add_css_class(widget, "flat");
              gtk_accessible_update_property(GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_PROPERTY_LABEL,
                [[item label] length] ? [[item label] UTF8String] : [NSLocalizedString(@"Search", @"Toolbar search") UTF8String], -1);
              g_object_bind_property(widget, "active", bar, "search-mode-enabled", G_BINDING_BIDIRECTIONAL);
              g_object_set_data_full(G_OBJECT(widget), "appkit-search-entry", g_object_ref(entry), g_object_unref);
            }
          } else {
            widget = gtk_button_new();
            gtk_widget_add_css_class(widget, "flat");
            GtkWidget *contents = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
            NSImage *image = [item image];
            if (!image && [[item view] isKindOfClass:[NSButton class]]) image = [(NSButton *)[item view] image];
            BOOL labelOnly = [toolbar displayMode] == NSToolbarDisplayModeLabelOnly;
            GtkWidget *icon = image && !labelOnly ? toolbarImage(image, gtk_widget_get_scale_factor(_host), flatIconSize) : NULL;
            if (icon && !labelOnly) {
              gtk_widget_set_margin_start(icon, flatIconPadding);
              gtk_widget_set_margin_end(icon, flatIconPadding);
              gtk_widget_set_margin_top(icon, flatIconPadding);
              gtk_widget_set_margin_bottom(icon, flatIconPadding);
              gtk_box_append(GTK_BOX(contents), icon);
              if ([toolbar displayMode] != NSToolbarDisplayModeIconAndLabel)
                gtk_widget_add_css_class(widget, "image-button");
            }
            if (!icon || labelOnly || [toolbar displayMode] == NSToolbarDisplayModeIconAndLabel)
              gtk_box_append(GTK_BOX(contents), gtk_label_new([[item label] UTF8String]));
            gtk_button_set_child(GTK_BUTTON(widget), contents);
            g_signal_connect(widget, "clicked", G_CALLBACK(toolbarClicked), item);
          }
          g_object_set_data_full(G_OBJECT(widget), "appkit-toolbar-item", [item retain], toolbarItemReleased);
          GTK4AdwaitaSetTooltip(widget, [([item toolTip] ?: [item label]) UTF8String]);
          GtkWidget *group = [[item view] isKindOfClass:[NSSearchField class]] ? _nativeToolbarSearch
            : pinLeadingActions ? _nativeToolbarSelections : _nativeToolbarItems;
          gtk_box_append(GTK_BOX(group), widget);
          if (group == _nativeToolbarItems && GTK_IS_BUTTON(widget)) {
            GtkWidget *overflowItem = gtk_button_new_with_label([[item label] UTF8String]);
            gtk_widget_add_css_class(overflowItem, "flat");
            g_object_set_data_full(G_OBJECT(overflowItem), "appkit-toolbar-item", [item retain], toolbarItemReleased);
            g_signal_connect(overflowItem, "clicked", G_CALLBACK(toolbarClicked), item);
            g_signal_connect_swapped(overflowItem, "clicked", G_CALLBACK(gtk_popover_popdown), popover);
            gtk_box_append(GTK_BOX(overflowItems), overflowItem);
          }
        }
        // Keep GTK's centered title widget; toolbar controls occupy its start side.
        adw_header_bar_pack_start(ADW_HEADER_BAR(_header), _nativeToolbar);
        adw_header_bar_pack_end(ADW_HEADER_BAR(_header), _nativeToolbarSearch);
      }
    }
    // CSS changes settle on GTK's next frame. Re-measure after GLib has run
    // rather than retaining the pre-change header height until the next reload.
    CGFloat previous = _toolbarExtraHeight;
    int minimum, natural;
    gtk_widget_measure(_header, GTK_ORIENTATION_VERTICAL, -1, &minimum, &natural, NULL, NULL);
    _toolbarExtraHeight = native ? MAX(0, natural - nativeTitleHeight()) : 0;
    CGFloat difference = _toolbarExtraHeight - previous;
    if (toolbarChanged && hadSignature && hasToolbar && previousNative != native)
      difference += (native ? -1 : 1) * [[toolbar _toolbarView] _heightFromLayout];
    if (difference) [self changeWindowHeight:difference];
    // Keep AppKit's content below the search row as GTK reveals it.
    CGFloat searchHeight = native ? gtk_widget_get_height(_nativeToolbarSearchRows)
      * gtk_widget_get_scale_factor(_host) / MAX(0.001, [window userSpaceScaleFactor]) : 0;
    BOOL searchHeightChanged = searchHeight != _toolbarSearchHeight;
    _toolbarSearchHeight = searchHeight;
    if (toolbarChanged || difference || searchHeightChanged) [self layout];
    if (_nativeToolbar && g_get_monotonic_time() >= _toolbarValidationTime) {
      _toolbarValidationTime = g_get_monotonic_time() + 250000;
      for (NSToolbarItem *item in [toolbar items])
        if ([item autovalidates] && [item action]) [item validate];
    }
    for (GTK4AdwaitaView *bridge in _toolbarSelectionBridges) [bridge synchronize];
    if (_nativeToolbar) {
      int minimum, natural;
      gtk_widget_measure(_nativeToolbarItems, GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, NULL, NULL);
      GtkWidget *scroller = gtk_widget_get_ancestor(_nativeToolbarItems, GTK_TYPE_SCROLLED_WINDOW);
      /* A segmented control has no entry in the overflow menu: the toolbar
         asks for the width that shows the last one whole, and the window is
         at least that wide. Buttons after it still overflow. */
      int x = 0, segmentsEnd = 0, spacing = gtk_box_get_spacing(GTK_BOX(_nativeToolbarItems));
      BOOL overflows = NO;
      BOOL segments = NO;
      for (NSToolbarItem *item in [toolbar items])
        if ([[item view] isKindOfClass:[NSSegmentedControl class]]) segments = YES;
      for (GtkWidget *child = gtk_widget_get_first_child(_nativeToolbarItems); child; child = gtk_widget_get_next_sibling(child)) {
        // A button can go in the overflow menu, shown or not.
        if (GTK_IS_BUTTON(child)) overflows = YES;
        if (!segments || !gtk_widget_get_visible(child)) continue;
        int childMinimum;
        gtk_widget_measure(child, GTK_ORIENTATION_HORIZONTAL, -1, &childMinimum, NULL, NULL, NULL);
        x += (x ? spacing : 0) + childMinimum;
        NSToolbarItem *item = g_object_get_data(G_OBJECT(child), "appkit-toolbar-item");
        NSString *identifier = [item itemIdentifier];
        if ([[item view] isKindOfClass:[NSSegmentedControl class]]) segmentsEnd = x;
        // The space after it too, to keep it centred between spaces.
        else if (segmentsEnd && segmentsEnd == x - spacing - childMinimum
            && ([identifier isEqual:NSToolbarFlexibleSpaceItemIdentifier] || [identifier isEqual:NSToolbarSpaceItemIdentifier]))
          segmentsEnd = x;
      }
      int width;
      gtk_widget_get_size_request(scroller, &width, NULL);
      if (width != (segmentsEnd ?: -1)) gtk_widget_set_size_request(scroller, segmentsEnd ?: -1, -1);
      int available = gtk_widget_get_width(scroller);
      if (gtk_widget_get_visible(_toolbarOverflow))
        available += gtk_widget_get_width(_toolbarOverflow) + gtk_box_get_spacing(GTK_BOX(_nativeToolbar));
      gtk_widget_set_visible(_toolbarOverflow, overflows && natural > available && gtk_widget_get_width(_header) > 0);
    }
    if (_toolbarOverflow) {
      GtkWidget *popover = GTK_WIDGET(gtk_menu_button_get_popover(GTK_MENU_BUTTON(_toolbarOverflow)));
      GtkWidget *box = gtk_popover_get_child(GTK_POPOVER(popover));
      for (GtkWidget *widget = gtk_widget_get_first_child(box); widget; widget = gtk_widget_get_next_sibling(widget)) {
        NSToolbarItem *item = g_object_get_data(G_OBJECT(widget), "appkit-toolbar-item");
        gtk_widget_set_sensitive(widget, [item isEnabled]);
      }
    }
    GtkWidget *itemBoxes[] = {_nativeToolbarItems, _nativeToolbarSearch, _nativeToolbarSelections};
    for (int box = 0; box < G_N_ELEMENTS(itemBoxes); box++) {
    if (itemBoxes[box]) for (GtkWidget *widget = gtk_widget_get_first_child(itemBoxes[box]); widget; widget = gtk_widget_get_next_sibling(widget)) {
      NSToolbarItem *item = g_object_get_data(G_OBJECT(widget), "appkit-toolbar-item");
      if ([item action] || [item view]) gtk_widget_set_sensitive(widget, [item isEnabled]);
      if ([[item view] isKindOfClass:[NSControl class]]) gtk_widget_set_sensitive(widget, [(NSControl *)[item view] isEnabled]);
      if ([[item view] isKindOfClass:[NSSegmentedControl class]]) {
        NSSegmentedControl *control = (id)[item view];
        NSInteger segment = 0;
        for (GtkWidget *part = gtk_widget_get_first_child(widget); part; part = gtk_widget_get_next_sibling(part), segment++) {
          gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(part), [control trackingMode] != NSSegmentSwitchTrackingMomentary && [control isSelectedForSegment:segment]);
          gtk_widget_set_sensitive(part, [control isEnabledForSegment:segment]);
        }
      }
      GtkWidget *searchEntry = GTK_IS_EDITABLE(widget) ? widget
        : g_object_get_data(G_OBJECT(widget), "appkit-search-entry");
      if (searchEntry && !nativeToolbarHasFocus(self)) {
        const char *text = [[(NSSearchField *)[item view] stringValue] UTF8String];
        if (strcmp(gtk_editable_get_text(GTK_EDITABLE(searchEntry)), text ?: ""))
          gtk_editable_set_text(GTK_EDITABLE(searchEntry), text ?: "");
      }
    }
    }
  } @finally { _updatingToolbar = NO; }
}
- (void)alignHostedMenuWithNativeToolbar:(BOOL)native
{
  // AppKit can restore the content frame after GTK has already allocated its
  // body. Reconcile the current frames even if the header height is unchanged.
  NSMenuView *menu = nil;
  for (NSView *view in self.subviews) {
    if ([view isKindOfClass:[NSMenuView class]]) {
      menu = (NSMenuView *)view;
      break;
    }
  }
  if (!menu) return;

  CGFloat offset = _hasMenuBodyOffset ? _menuBodyOffset
    : (nativeTitleHeight() + _toolbarExtraHeight)
      * GTK4AdwaitaDisplayScale() / MAX(0.001, [window userSpaceScaleFactor]) + _toolbarSearchHeight;
  NSRect menuFrame = menu.frame;
  menuFrame.origin.y = NSMaxY(self.bounds) - offset - NSHeight(menuFrame);
  BOOL changed = !NSEqualRects(menuFrame, menu.frame);
  if (changed) [menu setFrame:menuFrame];

  CGFloat top = NSMinY(menuFrame);
  GSToolbarView *toolbar = [[window toolbar] _toolbarView];
  if (hasToolbar && !native && toolbar.superview == self) {
    NSRect frame = toolbar.frame;
    frame.origin.y = top - NSHeight(frame);
    if (!NSEqualRects(frame, toolbar.frame)) {
      [toolbar setFrame:frame];
      changed = YES;
    }
    top = NSMinY(frame);
  }
  NSView *accessories = [self titlebarAccessoryArea];
  if (accessories) {
    NSRect frame = accessories.frame;
    frame.origin.y = top - NSHeight(frame);
    if (!NSEqualRects(frame, accessories.frame)) {
      [accessories setFrame:frame];
      changed = YES;
    }
    top = NSMinY(frame);
  }
  NSView *content = [window contentView];
  if (content.superview == self) {
    NSRect frame = content.frame;
    frame.size.height = MAX(0, top - NSMinY(frame));
    if (!NSEqualRects(frame, content.frame)) {
      [content setFrame:frame];
      changed = YES;
    }
  }
  if (changed) GTK4AdwaitaCustomViewInvalidate(_appKitContent, self.bounds);
}

- (void)layout
{
  BOOL native = [self canHostToolbar];
  BOOL saved = hasToolbar;
  if (native) hasToolbar = NO;
  [super layout];
  hasToolbar = saved;

  [[[window toolbar] _toolbarView] setHidden:native];
  if (hasMenu) {
    [self alignHostedMenuWithNativeToolbar:native];
  } else {
    NSView *content = [window contentView];
    if (native && content.superview == self) {
      NSRect frame = content.frame;
      frame.size.height = MAX(0, frame.size.height - _toolbarExtraHeight - _toolbarSearchHeight);
      [content setFrame:frame];
    }
    NSView *accessories = [self titlebarAccessoryArea];
    if (native && accessories) {
      NSPoint origin = accessories.frame.origin;
      origin.y -= _toolbarExtraHeight + _toolbarSearchHeight;
      [accessories setFrameOrigin:origin];
    }
  }
}
- (NSRect)contentRectForFrameRect:(NSRect)rect styleMask:(NSUInteger)style
{
  NSRect result = [super contentRectForFrameRect:rect styleMask:style];
  if ([self canHostToolbar]) result.size.height += [[[window toolbar] _toolbarView] _heightFromLayout] - _toolbarExtraHeight;
  return result;
}
- (NSRect)frameRectForContentRect:(NSRect)rect styleMask:(NSUInteger)style
{
  if ([self canHostToolbar]) rect.size.height -= [[[window toolbar] _toolbarView] _heightFromLayout] - _toolbarExtraHeight;
  return [super frameRectForContentRect:rect styleMask:style];
}
- (void)addToolbarView:(GSToolbarView *)view
{
  if (!hasToolbar) {
    hasToolbar = YES;
    if ([self canHostToolbar]) {
      [_toolbarSignature release]; _toolbarSignature = nil;
      [self addSubview:view]; [view setHidden:YES];
      [self updateNativeToolbar]; [self layout];
      return;
    }
    hasToolbar = NO;
  }
  [super addToolbarView:view];
}
- (void)removeToolbarView:(GSToolbarView *)view
{
  if (_nativeToolbar) {
    hasToolbar = NO; [view removeFromSuperviewWithoutNeedingDisplay]; [view setHidden:NO];
    [self updateNativeToolbar]; [self layout];
  } else [super removeToolbarView:view];
}
- (void)adjustToolbarView:(GSToolbarView *)view
{
  if (_nativeToolbar) [self updateNativeToolbar];
  else [super adjustToolbarView:view];
}
- (NSUInteger)backendWindowStyleMask { return NSBorderlessWindowMask; }
- (void)setTitle:(NSString *)title
{
  [super setTitle:title];
  if (_host) {
    NSString *nativeTitle = documentEdited ? [title stringByAppendingString:@" •"] : title;
    gtk_window_set_title(GTK_WINDOW(_host), [nativeTitle UTF8String]);
    [self setSubtitle:[window subtitle]];
    if (_nativeToolbar) GTK4AdwaitaSetTooltip(_nativeToolbar, [nativeTitle UTF8String]);
  }
}
- (void)setSubtitle:(NSString *)subtitle
{
  // A hidden title stays the window's, for window switchers.
  adw_header_bar_set_show_title(ADW_HEADER_BAR(_header), [window titleVisibility] != NSWindowTitleHidden);
  GtkWidget *title = NULL;
  const char *windowTitle = gtk_window_get_title(GTK_WINDOW(_host));
  // A header without a title shows the application's id: an empty title
  // stays empty, as on macOS.
  if ([subtitle length] || !windowTitle || !*windowTitle)
    title = adw_window_title_new(windowTitle ?: "", [subtitle length] ? [subtitle UTF8String] : NULL);
  adw_header_bar_set_title_widget(ADW_HEADER_BAR(_header), title);
}
- (void)setDocumentEdited:(BOOL)edited
{
  [super setDocumentEdited:edited];
  NSString *title = [window title];
  if (edited) title = [title stringByAppendingString:@" •"];
  gtk_window_set_title(GTK_WINDOW(_host), [title UTF8String]);
  [self setSubtitle:[window subtitle]];
}
- (void)setWindowNumber:(int)number
{
  if (_windowNumber && !number) {
    [_hostTimer invalidate];
    _hostTimer = nil;
    _wantedVisible = NO;
    _awaitingHostSize = NO;
    _lastHostSize = NSZeroSize;
    _requestedHostSize = NSZeroSize;
    _hasMenuBodyOffset = NO;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(_host));
    if (surface) g_signal_handlers_disconnect_by_func(surface, G_CALLBACK(hostComputeSize), self);
    gtk_widget_set_visible(_host, FALSE);
  }
  [super setWindowNumber:number];
  if (number && !_windowNumber && _host) {
    _windowNumber = number;
    gtk_widget_realize(_host);
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(_host));
    g_signal_connect_data(surface, "compute-size", G_CALLBACK(hostComputeSize), self, NULL, G_CONNECT_AFTER);
    _hostTimer = [NSTimer timerWithTimeInterval:0.01 target:self
      selector:@selector(synchronizeNativeWindow:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_hostTimer forMode:NSRunLoopCommonModes];
    [[NSRunLoop mainRunLoop] addTimer:_hostTimer forMode:NSModalPanelRunLoopMode];
    [[NSRunLoop mainRunLoop] addTimer:_hostTimer forMode:NSEventTrackingRunLoopMode];
    [self placeNativeWindow:[window frame]];
  }
  _windowNumber = number;
}

- (BOOL)placeNativeWindow:(NSRect)frame
{
  if (!_host || !_windowNumber) return NO;
  NSRect old = [window frame];
  int scale = GTK4AdwaitaDisplayScale();
  GtkBorder border, padding;
  gtk_style_context_get_border(gtk_widget_get_style_context(_host), &border);
  gtk_style_context_get_padding(gtk_widget_get_style_context(_host), &padding);
  int width = MAX(1, lround(frame.size.width / scale));
  int height = MAX(1, lround(frame.size.height / scale));
  BOOL mapped = gtk_widget_get_mapped(_host);
  BOOL sizeChanged = !NSEqualSizes(old.size, frame.size);
  if (!mapped || sizeChanged) {
    NSSize requested = NSMakeSize(width, height);
    if (!mapped || !NSEqualSizes(_requestedHostSize, requested)) {
      gtk_window_set_default_size(GTK_WINDOW(_host),
        width + border.left + border.right + padding.left + padding.right,
        height + border.top + border.bottom + padding.top + padding.bottom);
      if (mapped) {
        _requestedHostSize = requested;
        _sizeRequestTime = g_get_monotonic_time();
        _nextSizeRequest = _sizeRequestTime + 50 * G_TIME_SPAN_MILLISECOND;
        requestHostSize(GTK_WINDOW(_host));
      }
    }
    if (mapped) {
      _requestedOrigin = frame.origin;
      // Wayland size requests are asynchronous. Only resize the AppKit
      // backing when GTK actually changes the host allocation.
      return YES;
    }
  }
  // Keep AppKit's backing size and virtual frame for layout and coordinate
  // conversion. The compositor decides where the visible GTK surface goes.
  GSDisplayServer *server = GSServerForWindow(window);
  [server placewindow:frame :_windowNumber];
  // A backend that reports the move has updated the frame already.
  if (!NSEqualPoints([window frame].origin, frame.origin) && NSEqualSizes(old.size, frame.size)) {
    NSEvent *event = [NSEvent otherEventWithType:NSAppKitDefined location:frame.origin
      modifierFlags:0 timestamp:0 windowNumber:_windowNumber context:nil
      subtype:GSAppKitWindowMoved data1:frame.origin.x data2:frame.origin.y];
    [window sendEvent:event];
  }
  return YES;
}

static NSMenuView *hostedMenuView(NSView *decoration)
{
  for (NSView *view in decoration.subviews)
    if ([view isKindOfClass:[NSMenuView class]]) return (NSMenuView *)view;
  return nil;
}
- (void)setNativeMainMenu:(NSMenu *)menu
{
  if (!_host) return;
  if (!menu) {
    if (_mainMenuBar) {
      GtkWidget *bar = GTK4AdwaitaMainMenuBarWidget(_mainMenuBar);
      gtk_overlay_remove_overlay(GTK_OVERLAY(gtk_widget_get_parent(bar)), bar);
      [_mainMenuBar release]; _mainMenuBar = nil;
    }
    return;
  }
  if (!_mainMenuBar) {
    _mainMenuBar = GTK4AdwaitaMainMenuBarNew();
    GtkWidget *bar = GTK4AdwaitaMainMenuBarWidget(_mainMenuBar);
    // AppKit keeps laying out its menu view below the header bar, sized to
    // GTK's menu bar height. The native bar covers that strip.
    gtk_widget_set_valign(bar, GTK_ALIGN_START);
    gtk_widget_set_halign(bar, GTK_ALIGN_FILL);
    AdwToolbarView *toolbar = ADW_TOOLBAR_VIEW(adw_window_get_content(ADW_WINDOW(_host)));
    gtk_overlay_add_overlay(GTK_OVERLAY(adw_toolbar_view_get_content(toolbar)), bar);
  }
  GTK4AdwaitaMainMenuBarSetMenu(_mainMenuBar, menu);
  [hostedMenuView(self) setHidden:YES];
}
- (BOOL)orderNativeWindow:(NSInteger)place relativeTo:(NSInteger)other
{
  if (!_windowNumber || !_host) return NO;
  _wantedVisible = place != NSWindowOut;
  if (_wantedVisible) {
    NSWindow *owner = [window sheetParent] ?: [window parentWindow];
    if (!owner && [NSApp modalWindow] == window && [NSApp mainWindow] != window) owner = [NSApp mainWindow];
    gtk_window_set_transient_for(GTK_WINDOW(_host), GTK4AdwaitaHostForWindow(owner));
    gtk_window_set_modal(GTK_WINDOW(_host), [NSApp modalWindow] == window || [window sheetParent] != nil);
    if (!gtk_widget_get_visible(_host)) {
      // GTK fits a new host to the screen and its decorations, so the
      // compositor's size can differ from AppKit's frame: AppKit would lay
      // out its content twice, visibly. Show the host once they agree.
      _awaitingHostSize = YES;
      _shownTime = g_get_monotonic_time();
      _layoutChangeFrame = -1;
      [_shownLayout release]; _shownLayout = nil;
      gtk_widget_set_opacity(_host, 0);
    }
    if (place == NSWindowAbove)
      gtk_window_present(GTK_WINDOW(_host));
    else
      gtk_widget_set_visible(_host, TRUE);
    [self synchronizeNativeWindow:nil];
  } else {
    _requestedHostSize = NSZeroSize;
    _awaitingHostSize = NO;
    gtk_widget_set_visible(_host, FALSE);
  }
  return YES;
}
- (void)focusAppKitContent
{
  if (!_appKitContent || !gtk_widget_get_mapped(_host)) return;
  if (![window isKeyWindow] && !gtk_window_is_active(GTK_WINDOW(_host))) return;
  if ([NSApp modalWindow] && [NSApp modalWindow] != window && ![window worksWhenModal]) return;
  // A responder inside an island, such as the field editor of a field drawn
  // by AppKit, takes its keys through the island's widget.
  id responder = [window firstResponder];
  if ([responder isKindOfClass:[NSView class]])
    for (NSView *view = [(NSView *)responder superview]; view && view != self; view = [view superview]) {
      id<GSNativeViewPeer> peer = GSNativeViewPeerForView(view);
      if (peer) { [peer focusNativeView:view]; return; }
    }
  gtk_widget_grab_focus(_appKitContent);
}
- (BOOL)miniaturizeNativeWindow
{
  if (!_host) return NO;
  gtk_window_minimize(GTK_WINDOW(_host));
  return YES;
}
- (void)display
{
  [super display];
  GTK4AdwaitaCustomViewInvalidate(_appKitContent,self.bounds);
  [self synchronizeNativeWindow:nil];
}
- (BOOL)focusNativeWindow
{
  if(!gtk_root_get_focus(GTK_ROOT(_host))) gtk_widget_grab_focus(_appKitContent);
  GdkSurface *surface=gtk_native_get_surface(GTK_NATIVE(_host));
  if(surface && gtk_widget_get_mapped(_host)) gdk_toplevel_focus(GDK_TOPLEVEL(surface),GDK_CURRENT_TIME);
  return YES;
}
- (void)displayIfNeeded
{
  [super displayIfNeeded];
  GTK4AdwaitaCustomViewInvalidate(_appKitContent,self.bounds);
  /* Split-view tracking already runs AppKit's autodisplay performer. Commit
   * native geometry at that boundary instead of waiting for the host timer. */
  [self synchronizeNativeWindow:nil];
}
// The frames of the content view and the views near it: while a new window
// is hidden, they tell when its layout has settled.
static void collectLayout(NSView *view, NSMutableArray *out, int depth)
{
  [out addObject:[NSValue valueWithRect:view.frame]];
  if (depth > 0) for (NSView *child in view.subviews) collectLayout(child, out, depth - 1);
}
- (void)synchronizeNativeWindow:(id)sender
{
  // GTK callbacks can request AppKit display while a frame or input gesture
  // still uses this widget tree. Let the host timer synchronize after GTK
  // returns, including any structural changes that require replacing peers.
  if (_placing || !_windowNumber || !_wantedVisible || g_main_depth()>0) return;
  [self retain];
  _placing = YES;
  @try {
    // AppKit display can be requested by a GTK allocation/draw callback.
    // Reentering GLib there can destroy/rebind widgets in the active GTK frame.
    for (int i = 0; g_main_depth()==0 && i < 64 && g_main_context_pending(NULL); i++)
      g_main_context_iteration(NULL, FALSE);
    if (!_windowNumber) return;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(_host));
    if (!surface) return;
    int scale = GTK4AdwaitaDisplayScale();
    NSWindow *parentWindow = [window sheetParent] ?: [window parentWindow];
    if (!parentWindow && [NSApp modalWindow] == window && [NSApp mainWindow] != window) parentWindow = [NSApp mainWindow];
    GtkWindow *parent = GTK4AdwaitaHostForWindow(parentWindow);
    if (gtk_window_get_transient_for(GTK_WINDOW(_host)) != parent)
      gtk_window_set_transient_for(GTK_WINDOW(_host), parent);
    BOOL modal = [NSApp modalWindow] == window || [window sheetParent] != nil;
    if (gtk_window_get_modal(GTK_WINDOW(_host)) != modal)
      gtk_window_set_modal(GTK_WINDOW(_host), modal);
    [self updateNativeToolbar];
    graphene_rect_t body;
    BOOL hasBody = gtk_widget_compute_bounds(_nativeContent, _host, &body);
    BOOL nativeToolbar = [self canHostToolbar];
    if (hasMenu && hasBody && body.size.width > 0 && body.size.height > 0) {
      _menuBodyOffset = body.origin.y * MAX(1, gtk_widget_get_scale_factor(_host))
        / MAX(0.001, [window userSpaceScaleFactor]);
      _hasMenuBodyOffset = YES;
      [self alignHostedMenuWithNativeToolbar:nativeToolbar];
    }
    // Mirroring every control costs as much when nothing changed, so it
    // waits while AppKit's views and GTK's frame stay the same, up to a
    // tenth of a second for what neither reports.
    NSUInteger changes = GSViewChangeCount();
    GdkFrameClock *frameClock = gtk_widget_get_frame_clock(_host);
    gint64 frameCount = frameClock ? gdk_frame_clock_get_frame_counter(frameClock) : -1;
    CGFloat mirrorFactor = [window userSpaceScaleFactor] / MAX(1, gtk_widget_get_scale_factor(_host));
    gint64 mirrorTime = g_get_monotonic_time();
    BOOL unchanged = _hasMirrored && hasBody && changes == _mirroredChanges && frameCount == _mirroredFrame
      && graphene_rect_equal(&body, &_mirroredBody) && fabs(mirrorFactor - _mirroredFactor) < .001
      && mirrorTime - _mirroredTime < 100 * G_TIME_SPAN_MILLISECOND;
    NSMutableArray *nativeRects;
    if (unchanged) {
      nativeRects = [NSMutableArray arrayWithArray:_nativeRegions ?: @[]];
    } else {
      GTK4AdwaitaBeginSupportPass();
      @try {
        nativeRects = [NSMutableArray arrayWithArray:[_nativeControls update]];
        BOOL fallbackNeeded=hasMenu || [self titlebarAccessoryArea] || (hasToolbar && !nativeToolbar)
          || !GSNativeViewPeerForView(window.contentView);
        gtk_widget_set_visible(_appKitClip,fallbackNeeded);
        for (GTK4AdwaitaTable *peer in [_nativeTables allObjects]) {
          if ([peer update] && !NSIsEmptyRect([peer hostRect]))
            [nativeRects addObject:[NSValue valueWithRect:[peer hostRect]]];
        }
      } @finally {
        GTK4AdwaitaEndSupportPass();
      }
      // What mirroring changed itself is mirrored already.
      _hasMirrored = hasBody;
      _mirroredChanges = GSViewChangeCount();
      _mirroredFrame = frameCount;
      _mirroredBody = body;
      _mirroredFactor = mirrorFactor;
      _mirroredTime = mirrorTime;
    }
    if (!gtk_widget_get_mapped(_host)) return;
    NSSize minSize = [window minSize];
    if (!NSEqualSizes(minSize, _nativeMinSize)) {
      GtkWidget *content = GTK4AdwaitaWindowContent(GTK_WINDOW(_host));
      gtk_widget_set_size_request(content, MAX(0, ceil(minSize.width / scale)),
        MAX(0, ceil(minSize.height / scale - nativeTitleHeight() - _toolbarExtraHeight)));
      _nativeMinSize = minSize;
    }
    NSRect frame = [window frame];
    NSSize hostSize = NSMakeSize(gtk_widget_get_width(_host), gtk_widget_get_height(_host));
    NSSize backingSize = NSMakeSize(hostSize.width * scale, hostSize.height * scale);
    // Show the host once AppKit has its size and the layout has stayed the
    // same for a few GTK frames, or after a deadline.
    if (_awaitingHostSize) {
      NSMutableArray *layout = [NSMutableArray array];
      if ([window contentView]) collectLayout([window contentView], layout, 3);
      GdkFrameClock *clock = gtk_widget_get_frame_clock(_host);
      gint64 counter = clock ? gdk_frame_clock_get_frame_counter(clock) : 0;
      if (![layout isEqual:_shownLayout] || !NSEqualSizes(frame.size, backingSize) || backingSize.width <= 0) {
        ASSIGN(_shownLayout, layout);
        _layoutChangeFrame = counter;
        _layoutChangeTime = g_get_monotonic_time();
      }
      // GTK draws frames only while something changes: a layout that stays
      // for two frames, or for a while without any, has settled.
      gint64 now = g_get_monotonic_time();
      if ((_layoutChangeFrame >= 0 && (counter - _layoutChangeFrame >= 2
            || now - _layoutChangeTime > 60 * G_TIME_SPAN_MILLISECOND))
          || now - _shownTime > 700 * G_TIME_SPAN_MILLISECOND) {
        _awaitingHostSize = NO;
        DESTROY(_shownLayout);
      }
    }
    double alpha = _awaitingHostSize ? 0 : [window alphaValue];
    if (fabs(gtk_widget_get_opacity(_host) - alpha) > 0.001)
      gtk_widget_set_opacity(_host, alpha);
    if (_requestedHostSize.width > 0) {
      gint64 now = g_get_monotonic_time();
      BOOL accepted = NSEqualSizes(_requestedHostSize, hostSize);
      BOOL hostChanged = _lastHostSize.width > 0 && !NSEqualSizes(_lastHostSize, backingSize);
      if (accepted || hostChanged ||
          now - _sizeRequestTime >= 300 * G_TIME_SPAN_MILLISECOND) {
        if (accepted) frame.origin = _requestedOrigin;
        _requestedHostSize = NSZeroSize;
        _lastHostSize = NSZeroSize;
      } else if (now >= _nextSizeRequest) {
        // A configure queued before the AppKit request can restore the old
        // size. Retry once GTK has processed it, with a bounded deadline.
        _nextSizeRequest = now + 50 * G_TIME_SPAN_MILLISECOND;
        requestHostSize(GTK_WINDOW(_host));
      }
    }
    if (_requestedHostSize.width <= 0 && backingSize.width > 0 && backingSize.height > 0 &&
        !NSEqualSizes(_lastHostSize, backingSize)) {
      _lastHostSize = backingSize;
      if (!NSEqualSizes(frame.size, backingSize)) {
        frame.size = backingSize;
        [GSServerForWindow(window) placewindow:frame :_windowNumber];
      }
    }
    ASSIGNCOPY(_nativeRegions,nativeRects);
    if (hasBody) {
      CGFloat factor=window.userSpaceScaleFactor/MAX(1,gtk_widget_get_scale_factor(_host));
      GTK4AdwaitaCustomViewSetScale(_appKitContent,factor);
      GtkAllocation allocation={-lround(body.origin.x),-lround(body.origin.y),
        MAX(1,lround(NSWidth(self.bounds)*factor)),MAX(1,lround(NSHeight(self.bounds)*factor))};
      GTK4AdwaitaClipSetAllocation(_appKitClip,allocation);
      GtkAllocation placement={0,0,MAX(1,gtk_widget_get_width(_nativeContent)),MAX(1,gtk_widget_get_height(_nativeContent))};
      GTK4AdwaitaClipPlace(_appKitClip,_nativeContent,placement);
    }
  } @finally {
    _placing = NO;
    [self release];
  }
}
- (void)dealloc
{
  GTK4AdwaitaWindowContentDetach(_appKitContent);
  // A child window's popover belongs to this host while it shows.
  if (_host) {
    GtkWidget *child = gtk_widget_get_first_child(_host);
    while (child) {
      GtkWidget *next = gtk_widget_get_next_sibling(child);
      if (GTK_IS_POPOVER(child)) gtk_widget_unparent(child);
      child = next;
    }
  }
  for (GTK4AdwaitaTable *peer in [_nativeTables allObjects]) [peer invalidate];
  [_nativeTables release]; [_nativeRegions release];
  [_nativeControls release];
  [_hostTimer invalidate];
  [_toolbarSignature release];
  [_shownLayout release];
  [_mainMenuBar release];
  for (GTK4AdwaitaView *bridge in _toolbarSelectionBridges) [bridge invalidate];
  [_toolbarSelectionBridges release];
  if (_host) {
    gtk_window_destroy(GTK_WINDOW(_host));
    g_object_unref(_host);
  }
  [super dealloc];
}
@end

/* A borderless window, such as a completion list, a tooltip or a combo
   box's list, is often a child window that AppKit places in screen
   coordinates next to something in its parent. Wayland doesn't let a
   window choose where it goes, and a window of its own takes the key state
   from its parent. While its parent is a GTK window, it shows in a popover
   of that window instead: GTK places that relative to the parent, and
   without autohide it takes neither the keyboard nor the parent's key
   state. Other borderless windows stay the backend's. */
@implementation GTK4AdwaitaChildWindowView
static void styleChildPopovers(GdkDisplay *display)
{
  static GdkDisplay *styled;
  if (!display || display == styled) return;
  GtkCssProvider *provider = gtk_css_provider_new();
  gtk_css_provider_load_from_string(provider,
    "popover.gnustep-child-window > contents { padding: 0; border: none; min-width: 0; min-height: 0; }"
    "popover.gnustep-child-window.transparent, popover.gnustep-child-window.transparent > contents {"
    " background: none; box-shadow: none; border: none; border-radius: 0; margin: 0; }");
  gtk_style_context_add_provider_for_display(display, GTK_STYLE_PROVIDER(provider),
    GTK_STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
  g_object_unref(provider);
  styled = display;
}
static GTK4AdwaitaWindowDecorationView *hostedDecoration(NSWindow *window)
{
  id decoration = [[window contentView] superview];
  if (![decoration isKindOfClass:[GTK4AdwaitaWindowDecorationView class]]) return nil;
  GTK4AdwaitaWindowDecorationView *hosted = decoration;
  if (!hosted->_host || !hosted->_appKitContent || !gtk_widget_get_mapped(hosted->_host)) return nil;
  return hosted;
}
- (CGFloat)scaleIn:(GTK4AdwaitaWindowDecorationView *)parent
{
  return [window userSpaceScaleFactor] / MAX(1, gtk_widget_get_scale_factor(parent->_host));
}
- (BOOL)showsPopover { return _popover && gtk_widget_get_visible(_popover); }
- (void)removePopover
{
  if (!_popover) return;
  GTK4AdwaitaWindowContentDetach(_content);
  if (gtk_widget_get_parent(_popover)) gtk_widget_unparent(_popover);
  g_object_unref(_popover);
  _popover = _content = NULL;
  _parentHost = NULL;
}
// A window that ignores the mouse lets clicks through to what is below.
// GTK sets a popover's input region when it lays it out: set it after.
- (void)updateInputRegion
{
  GdkSurface *surface = _popover ? gtk_native_get_surface(GTK_NATIVE(_popover)) : NULL;
  if (!surface || ![window ignoresMouseEvents]) return;
  cairo_region_t *none = cairo_region_create();
  gdk_surface_set_input_region(surface, none);
  cairo_region_destroy(none);
}
// The window's frame relative to its parent's, in the parent's GTK window.
- (void)placeIn:(GTK4AdwaitaWindowDecorationView *)parent frame:(NSRect)frame
{
  NSWindow *parentWindow = [parent window];
  NSRect parentFrame = [parentWindow frame];
  CGFloat factor = [self scaleIn:parent];
  graphene_point_t local = GRAPHENE_POINT_INIT((NSMinX(frame) - NSMinX(parentFrame)) * factor,
    (NSMaxY(parentFrame) - NSMaxY(frame)) * factor), point;
  if (!gtk_widget_compute_point(parent->_appKitContent, _parentHost, &local, &point)) point = local;
  int width = MAX(1, lround(NSWidth(frame) * factor)), height = MAX(1, lround(NSHeight(frame) * factor));
  gtk_widget_set_size_request(_content, width, height);
  // Below a line along its top edge, as wide as it: the popover's top left
  // corner is the window's.
  GdkRectangle anchor = { lround(point.x), lround(point.y) - 1, width, 1 };
  gtk_popover_set_pointing_to(GTK_POPOVER(_popover), &anchor);
  // Its parent window doesn't present it when it allocates: GTK lays out a
  // shown popover again when it is presented.
  if (gtk_widget_get_visible(_popover)) {
    gtk_popover_present(GTK_POPOVER(_popover));
    [self updateInputRegion];
  }
}
- (void)showIn:(GTK4AdwaitaWindowDecorationView *)parent
{
  // An opaque window looks like a GTK popover; one that draws its own
  // shape shows only what it draws. GTK keeps a popover's shadow size from
  // when it first shows, so a change takes a new popover.
  BOOL transparent = ![window isOpaque] || [[window backgroundColor] alphaComponent] < 1;
  if (_popover && (_parentHost != parent->_host
      || transparent != gtk_widget_has_css_class(_popover, "transparent")))
    [self removePopover];
  if (!_popover) {
    _parentHost = parent->_host;
    styleChildPopovers(gtk_widget_get_display(_parentHost));
    _popover = gtk_popover_new();
    g_object_ref_sink(_popover);
    gtk_widget_add_css_class(_popover, "gnustep-child-window");
    if (transparent) gtk_widget_add_css_class(_popover, "transparent");
    gtk_popover_set_has_arrow(GTK_POPOVER(_popover), FALSE);
    gtk_popover_set_autohide(GTK_POPOVER(_popover), FALSE);
    gtk_popover_set_position(GTK_POPOVER(_popover), GTK_POS_BOTTOM);
    gtk_widget_set_focusable(_popover, FALSE);
    _content = GTK4AdwaitaWindowContentNew(self, [self scaleIn:parent]);
    gtk_widget_set_focusable(_content, FALSE);
    gtk_popover_set_child(GTK_POPOVER(_popover), _content);
    gtk_widget_set_parent(_popover, _parentHost);
  }
  [self placeIn:parent frame:[window frame]];
  GTK4AdwaitaCustomViewInvalidate(_content, self.bounds);
  if (!gtk_widget_get_visible(_popover)) gtk_popover_popup(GTK_POPOVER(_popover));
  [self updateInputRegion];
}
- (BOOL)orderNativeWindow:(NSInteger)place relativeTo:(NSInteger)other
{
  if (place == NSWindowOut) {
    BOOL shown = [self showsPopover];
    if (shown) gtk_popover_popdown(GTK_POPOVER(_popover));
    // A window that is no child anymore leaves its former parent.
    if (![window parentWindow]) [self removePopover];
    return shown;
  }
  GTK4AdwaitaWindowDecorationView *parent = hostedDecoration([window parentWindow]);
  if (!parent) {
    if ([self showsPopover]) gtk_popover_popdown(GTK_POPOVER(_popover));
    return NO;
  }
  [self showIn:parent];
  return YES;
}
- (BOOL)placeNativeWindow:(NSRect)frame
{
  GTK4AdwaitaWindowDecorationView *parent = [self showsPopover] ? hostedDecoration([window parentWindow]) : nil;
  if (!parent || parent->_host != _parentHost) return NO;
  NSRect old = [window frame];
  [GSServerForWindow(window) placewindow:frame :_number];
  [self placeIn:parent frame:frame];
  if (!NSEqualPoints([window frame].origin, frame.origin) && NSEqualSizes(old.size, frame.size)) {
    NSEvent *event = [NSEvent otherEventWithType:NSAppKitDefined location:frame.origin
      modifierFlags:0 timestamp:0 windowNumber:_number context:nil
      subtype:GSAppKitWindowMoved data1:frame.origin.x data2:frame.origin.y];
    [window sendEvent:event];
  }
  return YES;
}
// A child window doesn't take the keyboard from its parent.
- (BOOL)focusNativeWindow { return [self showsPopover]; }
- (void)setWindowNumber:(int)number
{
  if (!number) [self removePopover];
  _number = number;
  [super setWindowNumber:number];
}
- (void)display
{
  [super display];
  if ([self showsPopover]) GTK4AdwaitaCustomViewInvalidate(_content, self.bounds);
}
- (void)displayIfNeeded
{
  [super displayIfNeeded];
  if ([self showsPopover]) GTK4AdwaitaCustomViewInvalidate(_content, self.bounds);
}
- (void)dealloc
{
  [self removePopover];
  [super dealloc];
}
@end
