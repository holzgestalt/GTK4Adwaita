#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import <GNUstepGUI/GSTheme.h>
#import "GTK4AdwaitaMenu.h"
#import "GTK4AdwaitaWindow.h"
#include <adwaita.h>
#include <gdk/wayland/gdkwayland.h>

@interface SmokeTarget : NSObject <NSToolbarDelegate>
@property(nonatomic, assign) BOOL selected;
- (void)select:(id)sender;
@end

@implementation SmokeTarget
- (void)select:(id)sender { self.selected = YES; }
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  return @[@"Open Project", @"Build Target",
           @"Build Diagnostics", @"Inspect Resources"];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  return [self toolbarDefaultItemIdentifiers:toolbar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
 willBeInsertedIntoToolbar:(BOOL)willInsert
{
  NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
  [item setLabel:identifier];
  [item setTarget:self];
  [item setAction:@selector(select:)];
  return item;
}
@end

static void pumpEvents(void)
{
  while (g_main_context_iteration(NULL, FALSE)) {}
  [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                          beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}

static GtkButton *findButton(GtkWidget *widget, const char *label)
{
  if (GTK_IS_BUTTON(widget) && g_strcmp0(gtk_button_get_label(GTK_BUTTON(widget)), label) == 0)
    return GTK_BUTTON(widget);
  for (GtkWidget *child = gtk_widget_get_first_child(widget); child;
       child = gtk_widget_get_next_sibling(child)) {
    GtkButton *button = findButton(child, label);
    if (button) return button;
  }
  return NULL;
}

static gboolean discardChanges(gpointer data)
{
  AdwDialog *visible = adw_window_get_visible_dialog(ADW_WINDOW(data));
  if (!visible) return G_SOURCE_CONTINUE;
  NSCAssert(ADW_IS_ALERT_DIALOG(visible), @"save confirmation uses Libadwaita");
  GtkButton *discard = findButton(GTK_WIDGET(visible), "Discard");
  NSCAssert(discard != NULL, @"save confirmation includes the discard response");
  g_signal_emit_by_name(discard, "clicked");
  return G_SOURCE_REMOVE;
}

static gboolean dismissAlert(gpointer data)
{
  AdwDialog *visible = adw_window_get_visible_dialog(ADW_WINDOW(data));
  if (!visible) return G_SOURCE_CONTINUE;
  NSCAssert(ADW_IS_ALERT_DIALOG(visible), @"general alerts use Libadwaita");
  adw_dialog_close(visible);
  return G_SOURCE_REMOVE;
}

static gboolean dontSave(gpointer data)
{
  AdwDialog *visible = adw_window_get_visible_dialog(ADW_WINDOW(data));
  if (!visible) return G_SOURCE_CONTINUE;
  NSCAssert(ADW_IS_ALERT_DIALOG(visible), @"alert sheets use Libadwaita");
  GtkButton *button = findButton(GTK_WIDGET(visible), "Don’t Save");
  NSCAssert(button != NULL, @"the alert sheet has the alert's buttons");
  g_signal_emit_by_name(button, "clicked");
  return G_SOURCE_REMOVE;
}

static void checkMenuLayout(NSWindow *window, GTK4AdwaitaWindowDecorationView *decoration)
{
  NSMenuView *menuView = nil;
  for (NSView *child in decoration.subviews)
    if ([child isKindOfClass:[NSMenuView class]]) {
      menuView = (NSMenuView *)child;
      break;
    }
  NSCAssert(menuView != nil && NSHeight(menuView.frame) > 0, @"AppKit attached the menubar");
  graphene_rect_t body;
  NSCAssert(gtk_widget_compute_bounds(decoration->_nativeContent, decoration->_host, &body),
            @"GTK allocated a content area");
  CGFloat scale = [window userSpaceScaleFactor] / gtk_widget_get_scale_factor(decoration->_host);
  CGFloat menuTop = (NSMaxY(decoration.bounds) - NSMaxY(menuView.frame)) * scale;
  NSCAssert(fabs(menuTop - body.origin.y) < 1,
            @"Menu starts at GTK content edge (AppKit %.1f, GTK %.1f)", menuTop, body.origin.y);
  NSCAssert(fabs(NSMaxY([(NSView *)[window contentView] frame]) - NSMinY(menuView.frame)) < 1,
            @"AppKit content starts below the menu without a gap or overlap");
}

// A menu filled when it opens, as TextMate's Bundles menu: each time it is
// asked, it makes new submenus that are filled when they open.
@interface SubmenuFiller : NSObject
{
@public
  int asked;
}
@end
@implementation SubmenuFiller
- (void)menuNeedsUpdate:(NSMenu *)menu
{
  asked++;
  if ([[menu title] isEqual:@"Bundles"]) {
    [menu removeAllItems];
    NSMenu *bundle = [[[NSMenu alloc] initWithTitle:@"C"] autorelease];
    [bundle setDelegate:self];
    [[menu addItemWithTitle:@"C" action:NULL keyEquivalent:@""] setSubmenu:bundle];
  } else {
    [menu removeAllItems];
    [menu addItemWithTitle:@"Run" action:@selector(run:) keyEquivalent:@""];
  }
}
- (void)run:(id)sender {}
@end

@interface NSObject (SmokeMenuBar)
- (void)refreshEnabledStates;
@end

static void checkNativeMenuBar(NSWindow *window, GTK4AdwaitaWindowDecorationView *decoration,
                               SmokeTarget *target)
{
  NSMenuView *menuView = nil;
  for (NSView *child in decoration.subviews)
    if ([child isKindOfClass:[NSMenuView class]]) menuView = (NSMenuView *)child;
  NSCAssert([menuView isHidden], @"AppKit keeps its menu strip but does not draw it");
  NSCAssert(decoration->_mainMenuBar, @"the window has a native menu bar");
  GtkWidget *bar = GTK4AdwaitaMainMenuBarWidget(decoration->_mainMenuBar);
  NSCAssert(GTK_IS_POPOVER_MENU_BAR(bar) && gtk_widget_get_mapped(bar), @"GTK shows the menu bar");
  graphene_rect_t body, strip;
  NSCAssert(gtk_widget_compute_bounds(decoration->_nativeContent, decoration->_host, &body)
            && gtk_widget_compute_bounds(bar, decoration->_host, &strip), @"GTK allocated the menu bar");
  CGFloat scale = [window userSpaceScaleFactor] / gtk_widget_get_scale_factor(decoration->_host);
  NSCAssert(fabs(strip.origin.y - body.origin.y) < 1 && fabs(strip.size.height - NSHeight(menuView.frame) * scale) < 1
            && fabs(strip.size.width - body.size.width) < 1,
            @"the GTK menu bar covers AppKit's menu strip (GTK %.1f+%.1f, AppKit %.1f+%.1f)",
            strip.origin.y, strip.size.height, body.origin.y, NSHeight(menuView.frame) * scale);
  // A menu's items are there once GTK has opened it.
  NSCAssert(gtk_widget_activate_action(bar, "native.submenu0", NULL), @"GTK opens the first menu");
  target.selected = NO;
  NSCAssert(gtk_widget_activate_action(bar, "native.item0", NULL), @"GTK dispatched the menu bar action");
  for (int i = 0; i < 100 && !target.selected; i++) pumpEvents();
  NSCAssert(target.selected, @"menu bar selection reached the AppKit target");

  GMenuModel *model = gtk_popover_menu_bar_get_menu_model(GTK_POPOVER_MENU_BAR(bar));
  NSMenu *menubar = [window menu];
  NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
  [edit addItemWithTitle:@"Undo" action:NULL keyEquivalent:@"z"];
  [[menubar addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""] setSubmenu:edit];
  [edit release];
  [[GSTheme theme] updateAllWindowsWithMenu:menubar];
  for (int i = 0; i < 20; i++) pumpEvents();
  GMenuModel *changed = gtk_popover_menu_bar_get_menu_model(GTK_POPOVER_MENU_BAR(bar));
  NSCAssert(changed != model && g_menu_model_get_n_items(changed) == 2, @"the menu bar follows menu changes");
  [menubar removeItemAtIndex:1];

  // Plain top-level items, like AppKit's Hide and Quit, join the first menu.
  [[menubar addItemWithTitle:@"Quit" action:@selector(select:) keyEquivalent:@"q"] setTarget:target];
  [[GSTheme theme] updateAllWindowsWithMenu:menubar];
  for (int i = 0; i < 20; i++) pumpEvents();
  model = gtk_popover_menu_bar_get_menu_model(GTK_POPOVER_MENU_BAR(bar));
  GMenuModel *first = g_menu_model_get_item_link(model, 0, G_MENU_LINK_SUBMENU);
  NSCAssert(gtk_widget_activate_action(bar, "native.submenu0", NULL), @"GTK opens the first menu");
  NSCAssert(g_menu_model_get_n_items(model) == 1 && first && g_menu_model_get_n_items(first) == 2,
            @"Quit is a section at the end of the first menu");
  GMenuModel *quitSection = g_menu_model_get_item_link(first, 1, G_MENU_LINK_SECTION);
  char *quit = NULL;
  NSCAssert(quitSection && g_menu_model_get_item_attribute(quitSection, 0, "action", "s", &quit), @"Quit has an action");
  g_object_unref(quitSection);
  g_object_unref(first);
  target.selected = NO;
  NSCAssert(gtk_widget_activate_action(bar, quit, NULL), @"GTK dispatched Quit");
  g_free(quit);
  for (int i = 0; i < 100 && !target.selected; i++) pumpEvents();
  NSCAssert(target.selected, @"Quit reached the AppKit target");
  [menubar removeItemAtIndex:1];
  [[GSTheme theme] updateAllWindowsWithMenu:menubar];
  for (int i = 0; i < 20; i++) pumpEvents();

  // Each menu is filled when GTK opens it, as AppKit fills a menu: building
  // the bar fills none, so a delegate that makes new submenus each time, as
  // TextMate's Bundles menu, makes them only for the menu that opens.
  SubmenuFiller *filler = [[SubmenuFiller new] autorelease];
  NSMenu *bundles = [[[NSMenu alloc] initWithTitle:@"Bundles"] autorelease];
  [bundles setDelegate:filler];
  [[menubar addItemWithTitle:@"Bundles" action:NULL keyEquivalent:@""] setSubmenu:bundles];
  [[GSTheme theme] updateAllWindowsWithMenu:menubar];
  for (int i = 0; i < 20; i++) pumpEvents();
  model = gtk_popover_menu_bar_get_menu_model(GTK_POPOVER_MENU_BAR(bar));
  NSCAssert(filler->asked == 0 && [bundles numberOfItems] == 0, @"building the bar fills no menu (asked %d)", filler->asked);
  for (int i = 0; i < 20; i++) pumpEvents();
  NSCAssert(gtk_popover_menu_bar_get_menu_model(GTK_POPOVER_MENU_BAR(bar)) == model && filler->asked == 0,
            @"the event loop keeps the bar and fills nothing");

  // Open Bundles as a click does: GTK shows the bar item's popover.
  GtkWidget *bundlesItem = NULL;
  for (GtkWidget *child = gtk_widget_get_first_child(bar); child; child = gtk_widget_get_next_sibling(child))
    bundlesItem = child;
  NSCAssert(bundlesItem && g_signal_lookup("activate", G_OBJECT_TYPE(bundlesItem)), @"the bar has a Bundles item");
  g_signal_emit_by_name(bundlesItem, "activate");
  for (int i = 0; i < 20; i++) pumpEvents();
  GMenuModel *opened = g_menu_model_get_item_link(model, 1, G_MENU_LINK_SUBMENU);
  NSCAssert(filler->asked == 1 && [bundles numberOfItems] == 1 && opened && g_menu_model_get_n_items(opened) == 1,
            @"opening Bundles fills it (asked %d, %d items)", filler->asked, opened ? g_menu_model_get_n_items(opened) : -1);
  GMenuModel *section = g_menu_model_get_item_link(opened, 0, G_MENU_LINK_SECTION);
  GMenuModel *c = section ? g_menu_model_get_item_link(section, 0, G_MENU_LINK_SUBMENU) : NULL;
  NSCAssert(c && g_menu_model_get_n_items(c) == 0 && [[[bundles itemAtIndex:0] submenu] numberOfItems] == 0,
            @"and not the submenus it made");
  char *action = NULL;
  NSCAssert(g_menu_model_get_item_attribute(section, 0, "submenu-action", "s", &action), @"C opens through an action");
  NSCAssert(gtk_widget_activate_action(bar, action, NULL), @"GTK opens C");
  g_free(action);
  for (int i = 0; i < 20; i++) pumpEvents();
  NSCAssert(filler->asked == 2 && g_menu_model_get_n_items(c) == 1, @"opening C fills it");
  [decoration->_mainMenuBar refreshEnabledStates];
  for (int i = 0; i < 20; i++) pumpEvents();
  NSCAssert(gtk_popover_menu_bar_get_menu_model(GTK_POPOVER_MENU_BAR(bar)) == model && filler->asked == 2,
            @"a press keeps the bar's menus (asked %d)", filler->asked);
  g_object_unref(c); g_object_unref(section); g_object_unref(opened);
  [menubar removeItemAtIndex:1];
  [[GSTheme theme] updateAllWindowsWithMenu:menubar];
  for (int i = 0; i < 20; i++) pumpEvents();
}

static void checkToolbarOverflow(NSWindow *window, GTK4AdwaitaWindowDecorationView *decoration,
                                 SmokeTarget *target)
{
  NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"SmokeToolbar"];
  [toolbar setDelegate:target];
  [window setToolbar:toolbar];
  [toolbar release];

  const int widths[] = {950, 310, 950};
  for (NSUInteger index = 0; index < sizeof(widths) / sizeof(widths[0]); index++) {
    BOOL overflow = index == 1;
    [window setContentSize:NSMakeSize(widths[index], 280)];
    for (int i = 0; i < 140; i++) {
      pumpEvents();
      if (decoration->_toolbarOverflow && gtk_widget_get_width(decoration->_host) == widths[index]
          && gtk_widget_get_visible(decoration->_toolbarOverflow) == overflow) break;
    }
    NSCAssert(decoration->_toolbarOverflow && gtk_widget_get_width(decoration->_host) == widths[index],
              @"GTK toolbar was allocated at the requested width");
    GtkWidget *viewport = gtk_widget_get_ancestor(decoration->_nativeToolbarItems, GTK_TYPE_SCROLLED_WINDOW);
    int natural;
    gtk_widget_measure(decoration->_nativeToolbarItems, GTK_ORIENTATION_HORIZONTAL, -1, NULL, &natural, NULL, NULL);
    NSCAssert(gtk_widget_get_visible(decoration->_toolbarOverflow) == overflow,
              @"At width %d, overflow was %d (requested %d, allocated %d, desired %d)",
              widths[index], gtk_widget_get_visible(decoration->_toolbarOverflow), overflow,
              gtk_widget_get_width(viewport), natural);
    if (!overflow)
      NSCAssert(natural > 0 && gtk_widget_get_width(viewport) >= natural, @"All toolbar buttons fit inline");
  }
  [window setToolbar:nil];
}

int main(void)
{
  @autoreleasepool {
    NSCAssert(getenv("DISPLAY") == NULL, @"run with X11 disabled");
    GSTheme *theme = [GSTheme theme];
    NSCAssert([[theme name] isEqualToString:@"GTK4Adwaita"], @"Wayland provider was linked");
    [theme activate];
    [NSApplication sharedApplication];
    NSCAssert([GSCurrentServer() isKindOfClass:NSClassFromString(@"WaylandServer")],
              @"GNUstep connected to Wayland");
    NSCAssert(GDK_IS_WAYLAND_DISPLAY(gdk_display_get_default()), @"GTK connected to Wayland");
    AdwStyleManager *appearance = adw_style_manager_get_default();
    BOOL dark = g_getenv("GTK4_ADWAITA_SMOKE_DARK") != NULL;
    adw_style_manager_set_color_scheme(appearance,
      dark ? ADW_COLOR_SCHEME_FORCE_DARK : ADW_COLOR_SCHEME_FORCE_LIGHT);
    NSCAssert(adw_style_manager_get_dark(appearance) == dark, @"Libadwaita applies the requested appearance");

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(10, 10, 360, 200)
      styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
      backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTitle:@"GTK4Adwaita smoke test"];
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(20, 20, 120, 32)];
    [button setTitle:@"Native control"];
    [[window contentView] addSubview:button];
    SmokeTarget *target = [SmokeTarget new];
    NSMenu *menubar = [[NSMenu alloc] initWithTitle:@"Menubar"];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    [[fileMenu addItemWithTitle:@"Select" action:@selector(select:) keyEquivalent:@""] setTarget:target];
    [[menubar addItemWithTitle:@"File" action:NULL keyEquivalent:@""] setSubmenu:fileMenu];
    [fileMenu release];
    [window setMenu:menubar];
    [menubar release];
    GTK4AdwaitaWindowDecorationView *decoration = (id)[[window contentView] superview];
    NSCAssert([decoration isKindOfClass:[GTK4AdwaitaWindowDecorationView class]],
              @"the window uses the GTK decoration");
    // The first GTK allocation can differ from the AppKit titlebar estimate.
    gtk_widget_set_size_request(decoration->_header, -1, 84);
    [window makeKeyAndOrderFront:nil];

    GtkWindow *host = GTK4AdwaitaHostForWindow(window);
    NSCAssert(ADW_IS_WINDOW(host), @"AppKit window has a Libadwaita host");
    NSCAssert(ADW_IS_TOOLBAR_VIEW(adw_window_get_content(ADW_WINDOW(host))),
              @"Libadwaita owns the toolbar and content layout");
    for (int i = 0; i < 100 && (!gtk_widget_get_mapped(GTK_WIDGET(host))
         || gtk_widget_get_width(GTK_WIDGET(host)) < 1); i++) pumpEvents();
    NSCAssert(gtk_widget_get_mapped(GTK_WIDGET(host)), @"GTK host is mapped");
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(host));
    NSCAssert(gdk_wayland_surface_get_wl_surface(surface) != NULL, @"host owns a Wayland surface");
    NSCAssert(GTK4AdwaitaWidgetForView(button) != NULL, @"native GTK control is hosted");
    GtkWidget *nativeButton = GTK4AdwaitaWidgetForView(button);
    button.borderShape = NSControlBorderShapeCircle;
    [decoration synchronizeNativeWindow:nil];
    NSCAssert(GTK4AdwaitaWidgetForView(button) == nativeButton
      && gtk_widget_has_css_class(nativeButton, "circular"), @"a circle uses the native circular style");
    button.borderShape = NSControlBorderShapeCapsule;
    [decoration synchronizeNativeWindow:nil];
    NSCAssert(gtk_widget_has_css_class(nativeButton, "pill")
      && !gtk_widget_has_css_class(nativeButton, "circular"), @"a capsule uses the native pill style");
    button.borderShape = NSControlBorderShapeAutomatic;
    [decoration synchronizeNativeWindow:nil];
    checkMenuLayout(window, decoration);

    // Restoring a document can replace the AppKit content geometry while the
    // visible Wayland window and its header keep their existing allocation.
    NSView *content = [window contentView];
    NSRect windowFrame = window.frame;
    NSRect contentFrame = content.frame;
    [content setFrameSize:NSMakeSize(NSWidth(contentFrame), NSHeight(contentFrame) + [theme menuHeightForWindow:window])];
    [decoration synchronizeNativeWindow:nil];
    NSCAssert(NSEqualRects(window.frame, windowFrame), @"the menu relayout did not resize the window");
    checkMenuLayout(window, decoration);

    const int widths[] = {430, 310};
    for (NSUInteger resize = 0; resize < sizeof(widths) / sizeof(widths[0]); resize++) {
      int width = widths[resize];
      [window setContentSize:NSMakeSize(width, 240)];
      for (int i = 0; i < 100 && gtk_widget_get_width(GTK_WIDGET(host)) != width; i++) pumpEvents();
      NSCAssert(gtk_widget_get_width(GTK_WIDGET(host)) == width,
                @"GTK width %d follows AppKit request %d (frame %@)",
                gtk_widget_get_width(GTK_WIDGET(host)), width, NSStringFromRect([window frame]));
    }

    gtk_widget_set_size_request(decoration->_header, -1, -1);
    for (int i = 0; i < 100 && gtk_widget_get_height(decoration->_header) >= 84; i++) pumpEvents();
    pumpEvents();
    checkMenuLayout(window, decoration);
    checkNativeMenuBar(window, decoration, target);
    target.selected = NO;

    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Smoke menu"];
    id<NSMenuItem> item = [menu addItemWithTitle:@"Select" action:@selector(select:) keyEquivalent:@""];
    [item setTarget:target];
    GtkWidget *anchor = GTK4AdwaitaWindowContent(host);
    NSRect anchorRect = [window convertRectToScreen:NSMakeRect(32, 72, 20, 15)];
    NSCAssert(GTK4ShowNativeMenu(menu, anchorRect, window), @"native popover opened");
    GtkWidget *popover = gtk_widget_get_last_child(anchor);
    NSCAssert(GTK_IS_POPOVER_MENU(popover), @"popup is attached to the GTK host");
    NSCAssert(gtk_widget_activate_action(popover, "native.item0", NULL), @"GTK dispatched the menu action");
    for (int i = 0; i < 100 && !target.selected; i++) pumpEvents();
    NSCAssert(target.selected, @"menu selection reached the AppKit target");

    NSInteger choice = 0;
    NSArray *saveButtons = @[@"Save", @"Cancel", @"Discard"];
    g_timeout_add(10, discardChanges, host);
    NSCAssert([theme runNativeDocumentSaveAlertWithTitle:@"Save Changes?" message:@"Smoke test"
               buttons:saveButtons result:&choice],
              @"Libadwaita handles the document save alert");
    NSCAssert(choice == NSAlertOtherReturn, @"Discard reached AppKit with the original response code");

    NSArray *alertButtons = @[@"Continue", @"Cancel"];
    g_timeout_add(10, dismissAlert, host);
    NSCAssert([theme runNativeAlertWithTitle:@"Continue?" message:@"Smoke test"
               buttons:alertButtons defaultButton:0 cancelButton:1 result:&choice],
              @"Libadwaita handles general alerts");
    NSCAssert(choice == 1, @"Closing the alert selected the AppKit cancel response");

    // An alert shown as a sheet, as TextMate asks to save a document.
    NSAlert *sheetAlert = [[NSAlert new] autorelease];
    [sheetAlert setMessageText:@"Do you want to save the changes?"];
    [sheetAlert setInformativeText:@"Your changes will be lost if you don’t save them."];
    for (NSString *title in @[@"Save", @"Cancel", @"Don’t Save"]) [sheetAlert addButtonWithTitle:title];
    __block NSModalResponse sheetResponse = 0;
    g_timeout_add(10, dontSave, host);
    [sheetAlert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
      sheetResponse = response;
    }];
    NSCAssert(sheetResponse == NSAlertThirdButtonReturn, @"the sheet's chosen button reached its handler");

    checkToolbarOverflow(window, decoration, target);

    [window orderOut:nil];
    NSCAssert(!gtk_widget_get_mapped(GTK_WIDGET(host)), @"the GTK host follows orderOut");
    [window close];
    [menu release];
    [target release];
    [button release];
    [window release];
    NSLog(@"GTK4Adwaita smoke test passed");
  }
  return 0;
}
