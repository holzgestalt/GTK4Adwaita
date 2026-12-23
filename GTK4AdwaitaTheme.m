#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSClassicTheme.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import <GNUstepGUI/GSNativeView.h>
#import "GTK4Renderer.h"
#include <locale.h>
#import "GTK4AdwaitaMenu.h"
#import "GTK4AdwaitaFilePanel.h"
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaTable.h"
#import "GTK4AdwaitaImages.h"
#import "GTK4AdwaitaView.h"
#import "GTK4AdwaitaSnapshot.h"
#include <adwaita.h>
#include <gdk/wayland/gdkwayland.h>

@interface GTK4AdwaitaTheme : GSClassicTheme
{
  GTK4Renderer _renderer;
  BOOL _available;
  BOOL _backendInitializationPending;
  NSColorList *_nativeColors;
  NSTimer *_desktopTimer;
  CGFloat _desktopScale;
}
- (void)initializeNativeBackend;
@end

static cairo_status_t appendPNG(void *closure, const unsigned char *data, unsigned int size)
{
  [(NSMutableData *)closure appendBytes:data length:size];
  return CAIRO_STATUS_SUCCESS;
}

typedef struct { BOOL finished; NSInteger choice; } GTK4AdwaitaAlertResult;

static void alertChosen(GObject *source, GAsyncResult *result, gpointer data)
{
  GTK4AdwaitaAlertResult *state = data;
  const char *response = adw_alert_dialog_choose_finish(ADW_ALERT_DIALOG(source), result);
  if (response) state->choice = g_ascii_strtoll(response, NULL, 10);
  state->finished = YES;
}

static NSString *responseID(NSInteger value)
{
  return [NSString stringWithFormat:@"%ld", (long)value];
}

static GtkWidget *mappedAlertHost(NSWindow *window)
{
  GtkWindow *host = GTK4AdwaitaHostForWindow(window);
  return host && gtk_widget_get_mapped(GTK_WIDGET(host)) ? GTK_WIDGET(host) : NULL;
}

static GtkWidget *alertParent(void)
{
  GtkWidget *parent = mappedAlertHost([NSApp keyWindow]) ?: mappedAlertHost([NSApp mainWindow]);
  if (parent) return parent;
  for (NSWindow *window in [NSApp windows]) {
    parent = mappedAlertHost(window);
    if (parent) return parent;
  }
  return NULL;
}

static NSInteger runAlert(AdwAlertDialog *dialog, NSInteger defaultResponse, NSInteger closeResponse)
{
  NSString *defaultID = responseID(defaultResponse);
  if (adw_alert_dialog_has_response(dialog, [defaultID UTF8String]))
    adw_alert_dialog_set_default_response(dialog, [defaultID UTF8String]);
  adw_alert_dialog_set_close_response(dialog, [responseID(closeResponse) UTF8String]);

  GTK4AdwaitaAlertResult state = { NO, closeResponse };
  adw_alert_dialog_choose(dialog, alertParent(), NULL, alertChosen, &state);
  while (!state.finished) {
    for (int i = 0; i < 64 && g_main_context_pending(NULL); i++)
      g_main_context_iteration(NULL, FALSE);
    [[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode
                            beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  g_object_unref(dialog);
  return state.choice;
}

static AdwAlertDialog *newAlert(NSString *title, NSString *message)
{
  AdwDialog *dialog = adw_alert_dialog_new([title UTF8String], [message UTF8String]);
  return ADW_ALERT_DIALOG(g_object_ref_sink(dialog));
}

static void addResponse(AdwAlertDialog *dialog, NSInteger value, NSString *label,
                        AdwResponseAppearance appearance)
{
  const char *identifier = [responseID(value) UTF8String];
  adw_alert_dialog_add_response(dialog, identifier, [label UTF8String]);
  adw_alert_dialog_set_response_appearance(dialog, identifier, appearance);
}

@interface NSWindow (GTK4AdwaitaMenuPrivate)
- (GSWindowDecorationView *)windowView;
@end

/* A switch or radio image drawn as GTK's check or radio indicator, for the
 * check boxes and radio buttons that AppKit draws itself. */
@interface GTK4AdwaitaIndicatorRep : NSImageRep
{
  GtkWidget *_indicator;   // the renderer's; not retained
  GtkStateFlags _state;
}
- (id)initWithIndicator:(GtkWidget *)indicator state:(GtkStateFlags)state size:(NSSize)size;
@end

@interface GTK4AdwaitaTheme (Indicators)
- (BOOL)paintWidget:(GtkWidget *)widget state:(GtkStateFlags)state
             frame:(NSRect)frame view:(NSView *)view;
@end


/* The Wayland app ID of the application's windows, the same as the GNUstep
 * backend's: the main bundle's CFBundleIdentifier, else the process name, with
 * every character but A-Za-z0-9._- replaced by an underscore. GNOME Shell
 * takes a window's icon from the desktop entry <app ID>.desktop. */
static NSString *applicationID(void)
{
  NSString *name = [[NSBundle mainBundle] bundleIdentifier];
  NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
    @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-"];
  NSMutableString *identifier;
  NSUInteger i;

  if ([name length] == 0) name = [[NSProcessInfo processInfo] processName];
  identifier = [NSMutableString stringWithString:name];
  for (i = 0; i < [identifier length]; i++)
    if (![allowed characterIsMember:[identifier characterAtIndex:i]])
      [identifier replaceCharactersInRange:NSMakeRange(i, 1) withString:@"_"];
  return identifier;
}

@implementation GTK4AdwaitaIndicatorRep
- (id)initWithIndicator:(GtkWidget *)indicator state:(GtkStateFlags)state size:(NSSize)size
{
  if ((self = [super init])) {
    _indicator = indicator; _state = state;
    [self setSize:size];
    [self setAlpha:YES];
    [self setColorSpaceName:NSDeviceRGBColorSpace];
  }
  return self;
}
- (BOOL)draw
{
  GSTheme *theme = [GSTheme theme];
  if (![theme isKindOfClass:[GTK4AdwaitaTheme class]]) return NO;
  NSSize size = [self size];
  return [(GTK4AdwaitaTheme *)theme paintWidget:_indicator state:_state
    frame:NSMakeRect(0, 0, size.width, size.height) view:[NSView focusView]];
}
@end

@implementation GTK4AdwaitaTheme
// GTK marks default actions with its native suggested-action style. The
// inherited GNUstep return-arrow bitmap is not part of the button content.
- (void)setKeyEquivalent:(NSString *)key forButtonCell:(NSButtonCell *)cell
{
  if ([cell image] == [NSImage imageNamed:@"common_ret"]
      || [cell image] == [NSImage imageNamed:@"common_retH"]) {
    [cell setImage:nil];
    if ([cell alternateImage] == [NSImage imageNamed:@"common_retH"]) [cell setAlternateImage:nil];
  }
}

- (id<GSWindowDecorator>)windowDecorator
{
  if (_available && GTK4AdwaitaWindowsAvailable()) return (id)[GTK4AdwaitaWindowDecorationView class];
  return [super windowDecorator];
}

- (BOOL)usesIndividualDocumentSaveAlerts { return _available; }
- (BOOL)runNativeDocumentSaveAlertWithTitle:(NSString *)title message:(NSString *)message
                                  buttons:(NSArray *)buttons result:(NSInteger *)result
{
  if (!_available || ![NSThread isMainThread] || [buttons count] != 3) return NO;
  AdwAlertDialog *dialog = newAlert(title, message);
  adw_alert_dialog_set_prefer_wide_layout(dialog, TRUE);
  addResponse(dialog, NSAlertAlternateReturn, [buttons objectAtIndex:1], ADW_RESPONSE_DEFAULT);
  addResponse(dialog, NSAlertOtherReturn, [buttons objectAtIndex:2], ADW_RESPONSE_DESTRUCTIVE);
  addResponse(dialog, NSAlertDefaultReturn, [buttons objectAtIndex:0], ADW_RESPONSE_SUGGESTED);
  *result = runAlert(dialog, NSAlertDefaultReturn, NSAlertAlternateReturn);
  return YES;
}

- (BOOL)runNativeAlertWithTitle:(NSString *)title message:(NSString *)message
                      buttons:(NSArray *)buttons defaultButton:(NSInteger)defaultButton
                 cancelButton:(NSInteger)cancelButton result:(NSInteger *)result
{
  if (!_available || ![NSThread isMainThread] || ![buttons count]) return NO;
  AdwAlertDialog *dialog = newAlert(title, message);
  for (NSUInteger i = 0; i < [buttons count]; i++) {
    AdwResponseAppearance appearance = (NSInteger)i == defaultButton && defaultButton != cancelButton
      ? ADW_RESPONSE_SUGGESTED : ADW_RESPONSE_DEFAULT;
    addResponse(dialog, i, [buttons objectAtIndex:i], appearance);
  }
  *result = runAlert(dialog, defaultButton, cancelButton);
  return YES;
}

- (NSString *)name { return @"GTK4Adwaita"; }
- (NSDictionary *)infoDictionary
{
  NSMutableDictionary *domain=[NSMutableDictionary dictionaryWithDictionary:@{
    @"NSInterfaceStyleDefault": @"NSWindows95InterfaceStyle",
    @"NSMenuInterfaceStyle": @"NSWindows95InterfaceStyle",
    @"GSSuppressAppIcon": @YES,
    @"GSBackHandlesWindowDecorations": @YES,
    @"GSScrollViewNoInnerBorder": @YES }];
  // Keep AppKit layout and GTK widget metrics in the same scale.
  // Explicit GSScaleFactor values in argument/app/global domains still win.
  if (_available)
    [domain setObject:@(GTK4AdwaitaDisplayScale()) forKey:@"GSScaleFactor"];
  return @{ @"GSThemeDomain": domain };
}
- (Class)openPanelClass { return _available ? [GTK4AdwaitaOpenPanel class] : [super openPanelClass]; }
- (Class)savePanelClass { return _available ? [GTK4AdwaitaSavePanel class] : [super savePanelClass]; }
- (id)initWithBundle:(NSBundle *)bundle
{
  self = [super initWithBundle:bundle];
  if (self) {
    _backendInitializationPending = YES;
    if (GSCurrentServer()) [self initializeNativeBackend];
  }
  return self;
}
// AdwTabBar, dialogs and the window host need GDK's Wayland display.
+ (NSString *)defaultBackendName
{
  return @"wayland";
}
- (void)initializeNativeBackend
{
  if (!_backendInitializationPending || !GSCurrentServer()) return;
  _backendInitializationPending = NO;
  if ([GSCurrentServer() isKindOfClass:NSClassFromString(@"WaylandServer")]) {
    // GTK uses the GLib program name as the Wayland app ID for these windows:
    // the same one as the GNUstep windows, so that they share the icon.
    if (!g_get_prgname())
      g_set_prgname([applicationID() UTF8String]);
    if (!gdk_display_get_default()) gdk_set_allowed_backends("wayland");
    BOOL initialized = gtk_init_check();
    // gtk_init sets every locale category from the environment. GNUstep reads
    // and writes numbers, as in property lists, with C's decimal point: keep
    // LC_NUMERIC at "C", or a German locale saves 0.5 as "0,5" and reads 0.
    setlocale(LC_NUMERIC, "C");
    if (initialized && GDK_IS_WAYLAND_DISPLAY(gdk_display_get_default())) {
      adw_init();
      _available = gtk4_renderer_init(&_renderer);
      GTK4AdwaitaInstallSnapshotHook();
    }
  }
  if (!_available) NSLog(@"GTK4Adwaita: GTK could not connect to the display; using GNUstep drawing.");
}
- (void)displayServerDidConnect
{
  if (_backendInitializationPending) {
    [self initializeNativeBackend];
    // Publish native defaults, including desktop scale, before AppKit creates
    // its first graphics context and loads fonts.
    [self activate];
  }
}

- (void)activate
{
  [super activate];
  if(_available) {
    GTK4AdwaitaInstallTemplateImages();
    [self installIndicatorImages];
  }
  _desktopScale=GSCurrentServer() ? [[NSScreen mainScreen] userSpaceScaleFactor] : 0;
  if (_available && !_desktopTimer) {
    _desktopTimer=[NSTimer timerWithTimeInterval:0.25 target:self
      selector:@selector(synchronizeDesktopScale:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_desktopTimer forMode:NSRunLoopCommonModes];
  }
}
/* AppKit's switch and radio images become GTK's indicators. Each named image
 * keeps its identity, which NSButtonCell compares, and gets the indicator in
 * place of its bitmap. Deactivating the theme reloads the bitmaps. */
- (void)installIndicatorImages
{
  static const struct { NSString *name; BOOL radio; GtkStateFlags state; } images[] = {
    { @"GSSwitch", NO, 0 },
    { @"GSSwitchSelected", NO, GTK_STATE_FLAG_CHECKED },
    { @"GSSwitchMixed", NO, GTK_STATE_FLAG_INCONSISTENT },
    { @"GSRadio", YES, 0 },
    { @"GSRadioSelected", YES, GTK_STATE_FLAG_CHECKED },
  };
  for (NSUInteger i = 0; i < sizeof(images) / sizeof(images[0]); i++) {
    GtkWidget *indicator = images[i].radio ? _renderer.radio : _renderer.check;
    NSImage *image = [NSImage imageNamed:images[i].name];
    if (!indicator || !image) continue;
    int width = 0, height = 0;
    gtk_widget_measure(indicator, GTK_ORIENTATION_HORIZONTAL, -1, NULL, &width, NULL, NULL);
    gtk_widget_measure(indicator, GTK_ORIENTATION_VERTICAL, -1, NULL, &height, NULL, NULL);
    NSSize size = NSMakeSize(MAX(width, 14), MAX(height, 14));
    GTK4AdwaitaIndicatorRep *rep = [[GTK4AdwaitaIndicatorRep alloc]
      initWithIndicator:indicator state:images[i].state size:size];
    for (NSImageRep *old in [[[image representations] copy] autorelease])
      [image removeRepresentation:old];
    [image addRepresentation:rep];
    [image setSize:size];
    [rep release];
  }
}
- (void)synchronizeDesktopScale:(id)sender
{
  if (!GSCurrentServer()) return;
  // GDK must receive Wayland output events even while AppKit owns the loop.
  for (int i=0;i<64 && g_main_context_pending(NULL);i++)
    g_main_context_iteration(NULL,FALSE);
  NSUserDefaults *defs=[NSUserDefaults standardUserDefaults];
  NSMutableDictionary *domain=[[[defs volatileDomainForName:@"GSThemeDomain"] mutableCopy] autorelease];
  NSNumber *factor=[[[self infoDictionary] objectForKey:@"GSThemeDomain"] objectForKey:@"GSScaleFactor"];
  if (!factor || !domain) return;
  if ([[domain objectForKey:@"GSScaleFactor"] isEqual:factor]) return;
  CGFloat oldScale=_desktopScale;
  [domain setObject:factor forKey:@"GSScaleFactor"];
  [defs removeVolatileDomainForName:@"GSThemeDomain"];
  [defs setVolatileDomain:domain forName:@"GSThemeDomain"];
  CGFloat newScale=[[NSScreen mainScreen] userSpaceScaleFactor];
  if (fabs(newScale-oldScale)<0.001) return;
  _desktopScale=newScale;
  for (NSWindow *window in [NSApp windows]) {
    if ([window styleMask] & NSUnscaledWindowMask) continue;
    NSView *content=[window contentView];
    NSSize logicalSize=[content bounds].size;
    NSView *root=[content superview];
    BOOL autoresizes=[root autoresizesSubviews];
    [root setAutoresizesSubviews:NO];
    @try {
      [window setContentSize:logicalSize];
      [root setNeedsDisplay:YES];
      [content setNeedsLayout:YES];
      [content layoutSubtreeIfNeeded];
      [window invalidateCursorRectsForView:content];
    } @finally { [root setAutoresizesSubviews:autoresizes]; }
  }
}
- (void)dealloc
{
  [_desktopTimer invalidate];
  [_nativeColors release];
  gtk4_renderer_clear(&_renderer);
  [super dealloc];
}

// Colors that GTK has no name for keep GNUstep's defaults; no palette is invented.
static void setNativeColors(NSColorList *list, GtkWidget *widget)
{
  const char *gtkNames[] = {"theme_bg_color", "theme_fg_color", "theme_base_color",
    "theme_text_color", "theme_fg_color", "theme_selected_bg_color",
    "theme_selected_fg_color", "insensitive_fg_color", "theme_bg_color",
    "theme_base_color", "theme_selected_bg_color", "theme_base_color",
    "accent_bg_color", "borders", "theme_selected_bg_color",
    "theme_selected_fg_color"};
  NSString *keys[] = {@"windowBackgroundColor", @"controlTextColor", @"textBackgroundColor",
    @"textColor", @"labelColor", @"selectedTextBackgroundColor",
    @"selectedTextColor", @"disabledControlTextColor", @"controlColor",
    @"controlBackgroundColor", @"selectedControlColor", @"_sourceListBackgroundColor",
    @"controlAccentColor", @"separatorColor", @"alternateSelectedControlColor",
    @"alternateSelectedControlTextColor"};
  for (unsigned i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
    GdkRGBA color;
    BOOL found = gtk4_widget_color(widget, gtkNames[i], &color);
    if (!found && [keys[i] isEqualToString:@"controlAccentColor"])
      found = gtk4_widget_color(widget, "theme_selected_bg_color", &color);
    if (found)
      [list setColor:[NSColor colorWithCalibratedRed:color.red
        green:color.green blue:color.blue alpha:color.alpha] forKey:keys[i]];
  }
}

- (NSColorList *)colors
{
  if (!_available) return [super colors];
  if (!_nativeColors) {
    // NSColor adds the missing ones, light or dark to match these.
    NSColorList *base = [super colors];
    _nativeColors = [[NSColorList alloc] initWithName:@"System"];
    for (NSString *key in [base allKeys])
      [_nativeColors setColor:[base colorWithKey:key] forKey:key];
    setNativeColors(_nativeColors, _renderer.window);
  }
  return _nativeColors;
}

- (NSColorList *)colorsForAppearance:(NSAppearance *)appearance
{
  if (!_available) return [super colorsForAppearance:appearance];
  BOOL dark = [[appearance bestMatchFromAppearancesWithNames:
    @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
  NSColorList *list = [[[NSColorList alloc] initWithName:@"System"] autorelease];
  GtkWidget *palette = gtk4_palette_widget(dark);
  setNativeColors(list, palette);
  g_object_unref(palette);
  return list;
}

- (BOOL)paintWidget:(GtkWidget *)widget state:(GtkStateFlags)state
             frame:(NSRect)frame view:(NSView *)view
{
  if (!_available || NSIsEmptyRect(frame)) return NO;
  // GNUstep scales its window view transform using userSpaceScaleFactor;
  // backingScaleFactor alone is currently always 1 on this backend.
  CGFloat factor = MAX([[view window] userSpaceScaleFactor],
                       [[view window] backingScaleFactor]);
  int scale = MAX(1, (int)ceil(factor));
  cairo_surface_t *surface = gtk4_renderer_draw(widget, state,
    (int)ceil(frame.size.width), (int)ceil(frame.size.height), scale);
  if (!surface) return NO;
  NSMutableData *data = [NSMutableData data];
  cairo_status_t status = cairo_surface_write_to_png_stream(surface, appendPNG, data);
  cairo_surface_destroy(surface);
  if (status != CAIRO_STATUS_SUCCESS) return NO;
  NSImage *image = [[NSImage alloc] initWithData:data];
  if (!image) return NO;
  [image setSize:frame.size];
  [image drawInRect:frame fromRect:NSZeroRect operation:NSCompositeSourceOver
          fraction:1.0 respectFlipped:YES hints:nil];
  [image release];
  return YES;
}

- (float)defaultScrollerWidth
{
  if (!_available) return [super defaultScrollerWidth];
  int width = gtk4_renderer_scrollbar_width(&_renderer);
  return width > 0 ? width : [super defaultScrollerWidth];
}

- (NSSize)scrollViewBorderSizeForType:(NSBorderType)type
{
  if(!_available) return [super scrollViewBorderSizeForType:type];
  if(type==NSNoBorder) return NSZeroSize;
  GtkBorder border;
  gtk_style_context_get_border(gtk_widget_get_style_context(_renderer.scroll_frame),&border);
  CGFloat sourceScale=[[NSScreen mainScreen] userSpaceScaleFactor];
  CGFloat metricScale=gtk_widget_get_scale_factor(_renderer.window)/MAX(.001,sourceScale);
  return NSMakeSize(MAX(border.left,border.right)*metricScale,MAX(border.top,border.bottom)*metricScale);
}
- (BOOL)scrollViewUsesNativeScrollers:(NSScrollView *)view
{
  // This also applies before GTK connects or a source view gains its peer.
  return YES;
}
- (void)drawScrollViewRect:(NSRect)rect inView:(NSView *)view
{
  // A live GtkScrolledWindow owns the complete frame, background and bars.
  if (!_available) [super drawScrollViewRect:rect inView:view];
}
- (CGFloat)splitViewDividerThickness:(NSSplitView *)view
{
  if(!_available) return [super splitViewDividerThickness:view];
  GtkWidget *separator=_renderer.split_separator[view.isVertical?0:1];
  if(!separator) return 0;
  int minimum=0,natural=0;
  gtk_widget_measure(separator,view.isVertical?GTK_ORIENTATION_HORIZONTAL:GTK_ORIENTATION_VERTICAL,
    -1,&minimum,&natural,NULL,NULL);
  GtkWindow *host=GTK4AdwaitaHostForWindow(view.window);
  CGFloat nativeScale=gtk_widget_get_scale_factor(host?GTK_WIDGET(host):_renderer.window);
  CGFloat sourceScale=view.window?view.window.userSpaceScaleFactor:[[NSScreen mainScreen] userSpaceScaleFactor];
  return MAX(minimum,natural)*nativeScale/MAX(.001,sourceScale);
}
// GSTabBar shows an AdwTabBar: give it that bar's height, measured with
// one tab.
- (CGFloat)tabBarHeight
{
  if(!_available) return [super tabBarHeight];
  static int height=0;
  if(height==0) {
    AdwTabView *tabs=g_object_ref_sink(adw_tab_view_new());
    GtkWidget *bar=GTK_WIDGET(g_object_ref_sink(adw_tab_bar_new()));
    adw_tab_bar_set_autohide(ADW_TAB_BAR(bar),FALSE);
    adw_tab_bar_set_view(ADW_TAB_BAR(bar),tabs);
    adw_tab_page_set_title(adw_tab_view_append(tabs,gtk_box_new(GTK_ORIENTATION_VERTICAL,0)),"Tab");
    int minimum=0,natural=0;
    gtk_widget_measure(bar,GTK_ORIENTATION_VERTICAL,-1,&minimum,&natural,NULL,NULL);
    adw_tab_bar_set_view(ADW_TAB_BAR(bar),NULL);
    g_object_unref(bar); g_object_unref(tabs);
    height=MAX(minimum,natural);
  }
  if(height<=0) return [super tabBarHeight];
  CGFloat nativeScale=gtk_widget_get_scale_factor(_renderer.window);
  CGFloat sourceScale=[[NSScreen mainScreen] userSpaceScaleFactor];
  return height*nativeScale/MAX(.001,sourceScale);
}
- (BOOL)drawSplitViewDividerInRect:(NSRect)rect inView:(NSSplitView *)view
{
  // A GtkPaned owns the separator of a split it hosts. AppKit draws the
  // divider of any other split, or it would be invisible.
  return _available && GSNativeViewPeerForView(view)!=nil;
}

- (BOOL)prepareScroller:(NSScroller *)scroller geometry:(GTK4ScrollbarGeometry *)geometry
{
  if (!_available) return NO;
  NSRect bounds = [scroller bounds];
  return gtk4_renderer_scrollbar_prepare(&_renderer, NSWidth(bounds) > NSHeight(bounds),
    [scroller doubleValue], [scroller knobProportion], [scroller isEnabled],
    [scroller hitPart] == NSScrollerKnob, ceil(NSWidth(bounds)), ceil(NSHeight(bounds)), geometry);
}

- (BOOL)getScrollerRect:(NSRect *)rect forPart:(NSScrollerPart)part
            inScroller:(NSScroller *)scroller
{
  GTK4ScrollbarGeometry geometry;
  if (![self prepareScroller:scroller geometry:&geometry]) return NO;
  graphene_rect_t r;
  switch (part) {
    case NSScrollerKnob: r = geometry.thumb; break;
    case NSScrollerKnobSlot: r = geometry.trough; break;
    // GTK4 has no stepper arrows. Trough clicks use NSScroller's slot path,
    // which consults scrollerScrollsByPageForScroller: before scrolling.
    default: *rect = NSZeroRect; return YES;
  }
  NSRect bounds = [scroller bounds];
  *rect = NSMakeRect(NSMinX(bounds) + r.origin.x, NSMinY(bounds) + r.origin.y,
                     r.size.width, r.size.height);
  return YES;
}

- (BOOL)drawNativeScroller:(NSScroller *)scroller dirtyRect:(NSRect)rect
{
  // GtkScrolledWindow owns its live scrollbars; AppKit contributes no pixels.
  return _available;
}

- (id<GSNativeTableView>)nativeTableViewForTableView:(NSTableView *)table
{
  return _available ? [GTK4AdwaitaTable peerForTable:table] : nil;
}

- (BOOL)scrollerScrollsByPageForScroller:(NSScroller *)scroller
{
  if (!_available || [[NSUserDefaults standardUserDefaults]
                       objectForKey:@"GSScrollerScrollsByPage"])
    return [super scrollerScrollsByPageForScroller:scroller];
  gboolean warps = FALSE;
  g_object_get(gtk_settings_get_default(), "gtk-primary-button-warps-slider", &warps, NULL);
  return !warps;
}

- (BOOL)handlesButtonStyle:(int)style
{
  if (!_available) return NO;
  switch (style) {
    case NSRoundedBezelStyle:
    case NSRegularSquareBezelStyle:
    case NSThickSquareBezelStyle:
    case NSThickerSquareBezelStyle:
    case NSShadowlessSquareBezelStyle:
    case NSTexturedSquareBezelStyle:
    case NSSmallSquareBezelStyle:
    case NSTexturedRoundedBezelStyle:
    case NSRoundRectBezelStyle:
    case NSRecessedBezelStyle:
    case NSNeXTBezelStyle:
    case NSPushButtonBezelStyle:
      return YES;
    default: return NO;
  }
}

- (void)drawButton:(NSRect)frame in:(NSCell *)cell view:(NSView *)view
             style:(int)style state:(GSThemeControlState)state
{
  // Leave image-only, borderless and specialized bezel types to AppKit.
  if (![self handlesButtonStyle:style]) {
    [super drawButton:frame in:cell view:view style:style state:state];
    return;
  }
  GtkStateFlags flags = GTK_STATE_FLAG_NORMAL;
  if (![cell isEnabled]) flags |= GTK_STATE_FLAG_INSENSITIVE;
  if ([cell isHighlighted]) flags |= GTK_STATE_FLAG_ACTIVE;
  if (state == GSThemeFirstResponderState ||
      state == GSThemeHighlightedFirstResponderState ||
      state == GSThemeSelectedFirstResponderState)
    flags |= GTK_STATE_FLAG_FOCUSED | GTK_STATE_FLAG_FOCUS_VISIBLE;
  NSControlBorderShape shape = NSControlBorderShapeAutomatic;
  if ([view isKindOfClass:[NSButton class]] && [(NSButton *)view cell] == cell)
    shape = [(NSButton *)view borderShape];
  if (shape == NSControlBorderShapeCircle) {
    CGFloat diameter = MIN(NSWidth(frame), NSHeight(frame));
    frame = NSMakeRect(NSMidX(frame) - diameter / 2,
                       NSMidY(frame) - diameter / 2, diameter, diameter);
  }
  if (_renderer.button) GTK4AdwaitaApplyButtonBorderShape(_renderer.button, style, shape);
  if (![self paintWidget:_renderer.button state:flags frame:frame view:view])
    [super drawButton:frame in:cell view:view style:style state:state];
}

- (NSSize)buttonPushInOffsetForCell:(NSCell *)cell
{
  return _available ? NSZeroSize : [super buttonPushInOffsetForCell:cell];
}

- (BOOL)handlesTextFieldCell:(NSTextFieldCell *)cell
{
  // AppKit draws a bezeled field's bezel whether or not it draws its
  // background; only a custom background color needs GNUstep's drawing.
  return _available && [cell isBezeled] && (![cell drawsBackground] ||
    [[cell backgroundColor] isEqual:[NSColor textBackgroundColor]]);
}

- (NSRect)textFieldContentRectForCell:(NSTextFieldCell *)cell frame:(NSRect)frame
{
  if (![self handlesTextFieldCell:cell]) return NSZeroRect;
  GtkBorder insets;
  gtk4_renderer_entry_insets(&_renderer, &insets);
  NSRect content = NSMakeRect(frame.origin.x + insets.left,
    frame.origin.y + insets.bottom,
    MAX(0, frame.size.width - insets.left - insets.right),
    MAX(0, frame.size.height - insets.top - insets.bottom));
  CGFloat lineHeight = ceil([[cell font] defaultLineHeightForFont]);
  if (content.size.height > lineHeight) {
    content.origin.y += floor((content.size.height - lineHeight) / 2);
    content.size.height = lineHeight;
  }
  return content;
}

- (void)drawFocusFrame:(NSRect)frame view:(NSView *)view
{
  // GTK has already rendered the focus treatment with the control background.
  if ([view isKindOfClass:[NSTextField class]] &&
      [self handlesTextFieldCell:[(NSTextField *)view cell]]) return;
  if ([view isKindOfClass:[NSButton class]]) {
    NSButton *button = (NSButton *)view;
    if ([button isBordered] && [self handlesButtonStyle:[[button cell] bezelStyle]])
      return;
  }
  [super drawFocusFrame:frame view:view];
}

- (BOOL)drawTextFieldCell:(NSTextFieldCell *)cell frame:(NSRect)frame view:(NSView *)view
{
  // Labels and explicitly custom-colored fields retain their AppKit drawing.
  if (![self handlesTextFieldCell:cell]) return NO;
  GtkStateFlags flags = [cell isEnabled] ? GTK_STATE_FLAG_NORMAL : GTK_STATE_FLAG_INSENSITIVE;
  NSResponder *responder = [[view window] firstResponder];
  if (responder == view ||
      ([responder isKindOfClass:[NSText class]] && [(NSText *)responder delegate] == view))
    flags |= GTK_STATE_FLAG_FOCUSED | GTK_STATE_FLAG_FOCUS_WITHIN | GTK_STATE_FLAG_FOCUS_VISIBLE;
  return [self paintWidget:_renderer.entry state:flags frame:frame view:view];
}

- (GtkStateFlags)menuFlagsForCell:(NSMenuItemCell *)cell state:(GSThemeControlState)state
{
  if (![cell isEnabled]) return GTK_STATE_FLAG_INSENSITIVE;
  if (state == GSThemeHighlightedState || state == GSThemeSelectedState ||
      state == GSThemeHighlightedFirstResponderState || state == GSThemeSelectedFirstResponderState)
    return GTK_STATE_FLAG_PRELIGHT | GTK_STATE_FLAG_SELECTED;
  return GTK_STATE_FLAG_NORMAL;
}

- (CGFloat)menuBarHeight
{
  return _available ? gtk4_renderer_natural_height(_renderer.menubar) : [super menuBarHeight];
}
- (CGFloat)menuItemHeight
{
  return _available ? gtk4_renderer_natural_height(_renderer.menu_item) : [super menuItemHeight];
}
- (CGFloat)menuSeparatorHeight
{
  return _available ? gtk4_renderer_natural_height(_renderer.menu_separator) : [super menuSeparatorHeight];
}
- (BOOL)drawsBorderForMenuItemCell:(NSMenuItemCell *)cell state:(GSThemeControlState)state
                   isHorizontal:(BOOL)horizontal
{
  return _available ? NO : [super drawsBorderForMenuItemCell:cell state:state isHorizontal:horizontal];
}
- (void)drawBackgroundForMenuView:(NSMenuView *)view withFrame:(NSRect)bounds
                       dirtyRect:(NSRect)dirty horizontal:(BOOL)horizontal
{
  if (_available) {
    gtk_widget_set_state_flags(_renderer.menubar_item, GTK_STATE_FLAG_NORMAL, TRUE);
    gtk_widget_set_state_flags(_renderer.menu_item, GTK_STATE_FLAG_NORMAL, TRUE);
    if ([self paintWidget:horizontal ? _renderer.menubar : _renderer.menu
                   state:GTK_STATE_FLAG_NORMAL frame:bounds view:view]) return;
  }
  [super drawBackgroundForMenuView:view withFrame:bounds dirtyRect:dirty horizontal:horizontal];
}
- (void)drawBorderAndBackgroundForMenuItemCell:(NSMenuItemCell *)cell withFrame:(NSRect)frame
                                      inView:(NSView *)view state:(GSThemeControlState)state
                                isHorizontal:(BOOL)horizontal
{
  if (!_available) {
    [super drawBorderAndBackgroundForMenuItemCell:cell withFrame:frame inView:view
                                          state:state isHorizontal:horizontal];
    return;
  }
  GtkStateFlags flags = [self menuFlagsForCell:cell state:state];
  // The normal menu surface is already drawn by the parent. Native rows may
  // legitimately have no render node when transparent; never add a stock bevel.
  if (!(flags & GTK_STATE_FLAG_PRELIGHT)) return;
  [self paintWidget:horizontal ? _renderer.menubar_item : _renderer.menu_item
              state:flags frame:frame view:view];
}
- (void)drawSeparatorItemForMenuItemCell:(NSMenuItemCell *)cell withFrame:(NSRect)frame
                                inView:(NSView *)view isHorizontal:(BOOL)horizontal
{
  if (!_available || ![self paintWidget:_renderer.menu_separator state:GTK_STATE_FLAG_NORMAL
                                  frame:frame view:view])
    [super drawSeparatorItemForMenuItemCell:cell withFrame:frame inView:view isHorizontal:horizontal];
}
- (NSColor *)colorNamed:(NSString *)name state:(GSThemeControlState)state
{
  if (_available && [name isEqualToString:@"NSMenuItemText"]) {
    GdkRGBA color;
    GtkStateFlags flags = state == GSThemeDisabledState ? GTK_STATE_FLAG_INSENSITIVE :
      ((state == GSThemeHighlightedState || state == GSThemeSelectedState) ?
        GTK_STATE_FLAG_PRELIGHT | GTK_STATE_FLAG_SELECTED : GTK_STATE_FLAG_NORMAL);
    if (gtk4_renderer_foreground(_renderer.menu_item, flags, &color))
      return [NSColor colorWithCalibratedRed:color.red green:color.green blue:color.blue alpha:color.alpha];
  }
  return [super colorNamed:name state:state];
}
// AppKit still lays out its in-window menu; windows with an Adwaita header
// show a native GTK menu bar over it.
- (void)setMenu:(NSMenu *)menu forWindow:(NSWindow *)window
{
  [super setMenu:menu forWindow:window];
  GSWindowDecorationView *view = [window windowView];
  if (_available && [view isKindOfClass:[GTK4AdwaitaWindowDecorationView class]])
    [(GTK4AdwaitaWindowDecorationView *)view setNativeMainMenu:[window menu]];
}
- (BOOL)trackMenuView:(NSMenuView *)view withEvent:(NSEvent *)event
{
  return _available && GTK4TrackNativeMenu(view, event);
}
- (void)rightMouseDisplay:(NSMenu *)menu forEvent:(NSEvent *)event
{
  NSPoint point = [[event window] convertBaseToScreen:[event locationInWindow]];
  if (!_available || !GTK4ShowNativeMenu(menu, NSMakeRect(point.x, point.y, 1, 1), [event window]))
    [super rightMouseDisplay:menu forEvent:event];
}
- (BOOL)displayNativePopUpMenu:(NSMenu *)menu atScreenRect:(NSRect)rect forWindow:(NSWindow *)window
{
  return _available && GTK4ShowNativeMenu(menu, rect, window);
}
@end

Class GSThemeProvider_GTK4Adwaita(void)
{
  return [GTK4AdwaitaTheme class];
}
