#import "GTK4AdwaitaMenu.h"
#import "GTK4AdwaitaWindow.h"
#include <math.h>
#import "GTK4AdwaitaGuard.h"

@interface GTK4MenuSession : NSObject
{
@public
  GtkWidget *popover;
  GSimpleActionGroup *actions;
  NSMutableArray *items;
  NSMutableArray *submenuItems;
  NSMutableArray *submenus;
  NSDictionary *selection;
  BOOL finishing;
  BOOL finished;
  guint submenuCount;
}
- (GMenu *)modelForMenu:(NSMenu *)menu;
- (GMenuItem *)submenuItem:(NSMenuItem *)item label:(NSString *)label extra:(GMenu *)extra;
- (GMenuItem *)nativeItem:(NSMenuItem *)item inMenu:(NSMenu *)menu;
- (void)activateItemAtIndex:(NSUInteger)index;
@end

static gboolean finishMenu(gpointer data)
{
  GTK4MenuSession *session = data;
  GtkWidget *popover = session->popover;
  g_signal_handlers_disconnect_by_data(popover, session);
  if (gtk_widget_get_parent(popover)) gtk_widget_unparent(popover);
  g_object_unref(popover);

  NSMenu *menu = g_object_get_data(G_OBJECT(session->actions), "appkit-menu");
  if ([[menu delegate] respondsToSelector:@selector(menuDidClose:)])
    [[menu delegate] menuDidClose:menu];
  NSMenu *selectedMenu = [session->selection objectForKey:@"menu"];
  NSMenuItem *item = [session->selection objectForKey:@"item"];
  @try {
    if (item) {
      NSInteger index = [selectedMenu indexOfItem:item];
      if (index >= 0 && index < [selectedMenu numberOfItems])
        [selectedMenu performActionForItemAtIndex:index];
    }
  } @finally { session->finished = YES; }
  return G_SOURCE_REMOVE;
}
GTK4_GUARDED_SOURCE(finishMenu)

static void releaseMenu(gpointer data) { [(id)data release]; }

static void nativeMenuClosed(GtkWidget *popover, gpointer data)
{
  GTK4MenuSession *session = data;
  if (session->finishing) return;
  session->finishing = YES;
  // The action can arrive after ::closed. Dispatch after the popup grab is
  // released, so an AppKit action can open a window or run a modal loop.
  g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, finishMenuGuarded, session, releaseMenu);
}

static void nativeMenuActivated(GSimpleAction *action, GVariant *parameter, gpointer data)
{
  NSUInteger index = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(action), "menu-index"));
  [(GTK4MenuSession *)data activateItemAtIndex:index];
}

// A submenu GTK shows. It is filled when it opens, as AppKit fills a menu:
// a delegate that fills its menus, as TextMate's Bundles menu does, makes
// new submenus each time, and filling them all up front would make every
// menu of the tree, for each window, on each change of the main menu.
@interface GTK4LazySubmenu : NSObject
{
@public
  NSMenu *menu;
  GMenu *model;
  GMenu *extra;
  NSArray *signature;
  GTK4MenuSession *session;
}
@end
@implementation GTK4LazySubmenu
- (void)dealloc
{
  [menu release];
  g_object_unref(model);
  if (extra) g_object_unref(extra);
  [signature release];
  [super dealloc];
}
@end

// What a menu shows at its own level: its submenus are filled apart, but a
// new submenu has to get a model of its own.
static NSArray *shallowSignature(NSMenu *menu)
{
  NSMutableArray *signature = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray]) {
    BOOL hidden = [item respondsToSelector:@selector(isHidden)] && [(id)item isHidden];
    [signature addObject:@[[item title] ?: @"", [item keyEquivalent] ?: @"",
      @([item keyEquivalentModifierMask]), @([item state]), @(hidden), @([item isSeparatorItem]),
      [item hasSubmenu] ? [NSValue valueWithNonretainedObject:[item submenu]] : [NSNull null]]];
  }
  return signature;
}

static void fillModel(GTK4MenuSession *session, GMenu *model, NSMenu *menu)
{
  GMenu *section = g_menu_new();
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item respondsToSelector:@selector(isHidden)] && [(id)item isHidden]) continue;
    if ([item isSeparatorItem]) {
      if (g_menu_model_get_n_items(G_MENU_MODEL(section))) {
        g_menu_append_section(model, NULL, G_MENU_MODEL(section));
        g_object_unref(section);
        section = g_menu_new();
      }
      continue;
    }
    GMenuItem *nativeItem = [session nativeItem:item inMenu:menu];
    g_menu_append_item(section, nativeItem);
    g_object_unref(nativeItem);
  }
  if (g_menu_model_get_n_items(G_MENU_MODEL(section)))
    g_menu_append_section(model, NULL, G_MENU_MODEL(section));
  g_object_unref(section);
}

static void fillSubmenu(GTK4LazySubmenu *submenu)
{
  NSMenu *menu = submenu->menu;
  if ([[menu delegate] respondsToSelector:@selector(menuWillOpen:)])
    [[menu delegate] menuWillOpen:menu];
  [menu update];
  NSArray *signature = shallowSignature(menu);
  if (submenu->signature && [signature isEqual:submenu->signature]) return;
  ASSIGN(submenu->signature, signature);
  g_menu_remove_all(submenu->model);
  fillModel(submenu->session, submenu->model, menu);
  if (submenu->extra) g_menu_append_section(submenu->model, NULL, G_MENU_MODEL(submenu->extra));
}

static void nativeSubmenuState(GSimpleAction *action, GVariant *value, gpointer data)
{
  // GTK can ask for an open menu to open again.
  GVariant *state = g_action_get_state(G_ACTION(action));
  BOOL wasOpen = g_variant_get_boolean(state);
  g_variant_unref(state);
  g_simple_action_set_state(action, value);
  if (g_variant_get_boolean(value) && !wasOpen) fillSubmenu(data);
}
static gboolean nativeMenuShortcut(GtkWidget *widget, GVariant *arguments, gpointer data)
{
  GAction *action = data;
  if (!g_action_get_enabled(action)) return FALSE;
  g_action_activate(action, NULL);
  return TRUE;
}

static GdkModifierType modifiersForMask(NSUInteger mask)
{
  GdkModifierType modifiers = 0;
  if (mask & NSCommandKeyMask) modifiers |= GDK_CONTROL_MASK;
  if (mask & NSAlternateKeyMask) modifiers |= GDK_ALT_MASK;
  if (mask & NSControlKeyMask) modifiers |= GDK_CONTROL_MASK;
  if (mask & NSShiftKeyMask) modifiers |= GDK_SHIFT_MASK;
  return modifiers;
}

@implementation GTK4MenuSession
- (id)init
{
  self = [super init];
  if (self) {
    items = [NSMutableArray new];
    submenuItems = [NSMutableArray new];
    submenus = [NSMutableArray new];
    actions = g_simple_action_group_new();
  }
  return self;
}
- (void)dealloc
{
  [selection release];
  [items release];
  [submenuItems release];
  [submenus release];
  g_object_unref(actions);
  [super dealloc];
}
- (void)activateItemAtIndex:(NSUInteger)index
{
  if (selection) return;
  selection = [[items objectAtIndex:index] retain];
  gtk_popover_popdown(GTK_POPOVER(popover));
}
- (GMenuItem *)nativeItem:(NSMenuItem *)item inMenu:(NSMenu *)menu
{
  // GMenu labels use '_' as a mnemonic marker; preserve literal underscores.
  NSString *label = [[item title] stringByReplacingOccurrencesOfString:@"_" withString:@"__"];
  GMenuItem *nativeItem;
  if ([item hasSubmenu]) {
    nativeItem = [self submenuItem:item label:label extra:NULL];
  } else {
    NSUInteger index = [items count];
    NSString *name = [NSString stringWithFormat:@"item%lu", (unsigned long)index];
    NSString *detailed = [@"native." stringByAppendingString:name];
    [items addObject:@{@"menu":menu, @"item":item}];
    GSimpleAction *action = [item state] == NSOnState ?
      g_simple_action_new_stateful([name UTF8String], NULL, g_variant_new_boolean(TRUE)) :
      g_simple_action_new([name UTF8String], NULL);
    g_simple_action_set_enabled(action, [item isEnabled]);
    g_object_set_data(G_OBJECT(action), "menu-index", GUINT_TO_POINTER((guint)index));
    g_signal_connect(action, "activate", G_CALLBACK(nativeMenuActivated), self);
    g_action_map_add_action(G_ACTION_MAP(actions), G_ACTION(action));
    nativeItem = g_menu_item_new([label UTF8String], [detailed UTF8String]);
    NSString *key = [item keyEquivalent];
    // Shortcuts are only needed while a popup holds the keyboard grab.
    if ([key length] && !popover) {
      char *accel = gtk_accelerator_name(gdk_unicode_to_keyval(g_utf8_get_char([key UTF8String])),
        modifiersForMask([item keyEquivalentModifierMask]));
      g_menu_item_set_attribute(nativeItem, "accel", "s", accel);
      g_free(accel);
    } else if ([key length]) {
      GdkModifierType modifiers = modifiersForMask([item keyEquivalentModifierMask]);
      gunichar keyval = g_utf8_get_char([key UTF8String]);
      GtkShortcutController *controller = GTK_SHORTCUT_CONTROLLER(gtk_shortcut_controller_new());
      gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(controller), GTK_PHASE_CAPTURE);
      GtkShortcut *shortcut = gtk_shortcut_new(
        gtk_keyval_trigger_new(gdk_unicode_to_keyval(keyval), modifiers),
        gtk_callback_action_new(nativeMenuShortcut, g_object_ref(action), g_object_unref));
      gtk_shortcut_controller_add_shortcut(controller, shortcut);
      gtk_widget_add_controller(popover, GTK_EVENT_CONTROLLER(controller));
      char *accel = gtk_accelerator_name(gdk_unicode_to_keyval(keyval), modifiers);
      g_menu_item_set_attribute(nativeItem, "accel", "s", accel);
      g_free(accel);
    }
    g_object_unref(action);
  }
  return nativeItem;
}
// A submenu item with an empty model, filled when GTK opens it: GTK sets
// the state of its submenu-action then. Extra items go at its end.
- (GMenuItem *)submenuItem:(NSMenuItem *)item label:(NSString *)label extra:(GMenu *)extra
{
  GTK4LazySubmenu *submenu = [[GTK4LazySubmenu new] autorelease];
  submenu->menu = [[item submenu] retain];
  submenu->model = g_menu_new();
  submenu->extra = extra ? g_object_ref(extra) : NULL;
  submenu->session = self;
  [submenus addObject:submenu];
  GMenuItem *nativeItem = g_menu_item_new_submenu([label UTF8String], G_MENU_MODEL(submenu->model));
  if (extra) g_menu_append_section(submenu->model, NULL, G_MENU_MODEL(extra));
  NSString *name = [NSString stringWithFormat:@"submenu%u", submenuCount++];
  [submenuItems addObject:item];
  NSString *detailed = [@"native." stringByAppendingString:name];
  GSimpleAction *openAction = g_simple_action_new_stateful([name UTF8String], NULL,
    g_variant_new_boolean(FALSE));
  g_simple_action_set_enabled(openAction, [item isEnabled]);
  g_signal_connect(openAction, "change-state", G_CALLBACK(nativeSubmenuState), submenu);
  g_action_map_add_action(G_ACTION_MAP(actions), G_ACTION(openAction));
  g_menu_item_set_attribute(nativeItem, "submenu-action", "s", [detailed UTF8String]);
  g_object_unref(openAction);
  return nativeItem;
}
// The menu's own items; its submenus are filled when they open.
- (GMenu *)modelForMenu:(NSMenu *)menu
{
  [menu update];
  GMenu *model = g_menu_new();
  fillModel(self, model, menu);
  return model;
}
@end

static gboolean performMenuItem(gpointer data)
{
  NSDictionary *entry = data;
  NSMenu *menu = [entry objectForKey:@"menu"];
  NSInteger index = [menu indexOfItem:[entry objectForKey:@"item"]];
  if (index >= 0 && index < [menu numberOfItems]) [menu performActionForItemAtIndex:index];
  return G_SOURCE_REMOVE;
}
GTK4_GUARDED_SOURCE(performMenuItem)

// A GtkPopoverMenuBar for a window's menu. It keeps one model while the
// menu's structure is unchanged, so an open menu isn't replaced under the
// pointer.
@interface GTK4MainMenuBar : GTK4MenuSession
{
@public
  GtkWidget *bar;
  NSMenu *shownMenu;
  NSArray *signature;
}
- (void)setMenu:(NSMenu *)menu;
- (void)refreshEnabledStates;
@end

@interface NSMenu (GTK4AdwaitaMenuPrivate)
- (void)_autoenableItem:(id<NSMenuItem>)item;
@end

static void mainMenuBarPressed(GtkGestureClick *gesture, int presses, double x, double y, gpointer data)
{
  [(GTK4MainMenuBar *)data refreshEnabledStates];
}

@implementation GTK4MainMenuBar
- (id)init
{
  if ((self = [super init])) {
    bar = gtk_popover_menu_bar_new_from_model(NULL);
    g_object_ref_sink(bar);
    gtk_widget_insert_action_group(bar, "native", G_ACTION_GROUP(actions));
    GtkGesture *press = gtk_gesture_click_new();
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(press), GTK_PHASE_CAPTURE);
    g_signal_connect(press, "pressed", G_CALLBACK(mainMenuBarPressed), self);
    gtk_widget_add_controller(bar, GTK_EVENT_CONTROLLER(press));
  }
  return self;
}
- (void)dealloc
{
  g_signal_handlers_disconnect_by_data(bar, self);
  g_object_unref(bar);
  [shownMenu release];
  [signature release];
  [super dealloc];
}
- (void)setMenu:(NSMenu *)menu
{
  // The bar shows the menus of the top level; each is filled when it opens.
  NSArray *wanted = shallowSignature(menu);
  if (menu == shownMenu && [wanted isEqual:signature]) return;
  [items removeAllObjects];
  [submenuItems removeAllObjects];
  [submenus removeAllObjects];
  submenuCount = 0;
  g_object_unref(actions);
  actions = g_simple_action_group_new();
  gtk_widget_insert_action_group(bar, "native", G_ACTION_GROUP(actions));
  GMenu *model = g_menu_new();
  // A GTK menu bar shows only submenus. AppKit's horizontal menu moves items
  // like Hide and Quit to the top level; list them at the end of the first menu.
  GMenu *plainItems = g_menu_new();
  NSMenuItem *firstSubmenu = nil;
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item respondsToSelector:@selector(isHidden)] && [(id)item isHidden]) continue;
    if ([item isSeparatorItem]) continue;
    if (![item hasSubmenu]) {
      GMenuItem *nativeItem = [self nativeItem:item inMenu:menu];
      g_menu_append_item(plainItems, nativeItem);
      g_object_unref(nativeItem);
    } else if (!firstSubmenu) firstSubmenu = item;
  }
  BOOL hasPlainItems = g_menu_model_get_n_items(G_MENU_MODEL(plainItems)) > 0;
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item respondsToSelector:@selector(isHidden)] && [(id)item isHidden]) continue;
    if ([item isSeparatorItem] || ![item hasSubmenu]) continue;
    NSString *label = [[item title] stringByReplacingOccurrencesOfString:@"_" withString:@"__"];
    GMenuItem *nativeItem = [self submenuItem:item label:label
      extra:item == firstSubmenu && hasPlainItems ? plainItems : NULL];
    g_menu_append_item(model, nativeItem);
    g_object_unref(nativeItem);
  }
  if (hasPlainItems && !firstSubmenu)
    g_menu_append_submenu(model, [[[NSProcessInfo processInfo] processName] UTF8String], G_MENU_MODEL(plainItems));
  g_object_unref(plainItems);
  gtk_popover_menu_bar_set_menu_model(GTK_POPOVER_MENU_BAR(bar), G_MENU_MODEL(model));
  g_object_unref(model);
  ASSIGN(shownMenu, menu);
  ASSIGN(signature, wanted);
}
- (void)refreshEnabledStates
{
  NSMutableSet *menus = [NSMutableSet set];
  for (NSDictionary *entry in items) [menus addObject:[entry objectForKey:@"menu"]];
  for (NSMenuItem *item in submenuItems) if ([item menu]) [menus addObject:[item menu]];
  // Validate the items only. Updating the menus would ask their delegates to
  // fill them again: a delegate that makes new submenus changes the menu,
  // and the bar would be rebuilt under the menu that is opening. With the
  // change messages off, as -update has them, enabling an item doesn't
  // update its menu.
  for (NSMenu *menu in menus) {
    if (![menu autoenablesItems]) continue;
    BOOL messages = [menu menuChangedMessagesEnabled];
    [menu setMenuChangedMessagesEnabled:NO];
    for (NSMenuItem *item in [menu itemArray]) [menu _autoenableItem:item];
    [menu setMenuChangedMessagesEnabled:messages];
  }
  for (NSUInteger index = 0; index < [items count]; index++) {
    GAction *action = g_action_map_lookup_action(G_ACTION_MAP(actions),
      [[NSString stringWithFormat:@"item%lu", (unsigned long)index] UTF8String]);
    if (action) g_simple_action_set_enabled(G_SIMPLE_ACTION(action),
      [[[items objectAtIndex:index] objectForKey:@"item"] isEnabled]);
  }
  for (NSUInteger index = 0; index < [submenuItems count]; index++) {
    GAction *action = g_action_map_lookup_action(G_ACTION_MAP(actions),
      [[NSString stringWithFormat:@"submenu%lu", (unsigned long)index] UTF8String]);
    if (action) g_simple_action_set_enabled(G_SIMPLE_ACTION(action), [[submenuItems objectAtIndex:index] isEnabled]);
  }
}
// GTK closes the menu itself; run the action once it has.
- (void)activateItemAtIndex:(NSUInteger)index
{
  g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, performMenuItemGuarded,
    [[items objectAtIndex:index] retain], releaseMenu);
}
@end

GtkWidget *GTK4AdwaitaMainMenuBarWidget(id bar) { return ((GTK4MainMenuBar *)bar)->bar; }
id GTK4AdwaitaMainMenuBarNew(void) { return [GTK4MainMenuBar new]; }
void GTK4AdwaitaMainMenuBarSetMenu(id bar, NSMenu *menu) { [(GTK4MainMenuBar *)bar setMenu:menu]; }

// GMenu can't hold an AppKit view: AppKit shows menus that have one.
static BOOL menuHasItemView(NSMenu *menu)
{
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item respondsToSelector:@selector(view)] && [(id)item view]) return YES;
    if ([item hasSubmenu] && menuHasItemView([item submenu])) return YES;
  }
  return NO;
}

static GTK4MenuSession *showMenuAtWidget(NSMenu *menu, GtkWidget *anchor, const GdkRectangle *rect);
BOOL GTK4AdwaitaShowMenuAtWidget(NSMenu *menu, GtkWidget *anchor, const GdkRectangle *rect)
{
  return showMenuAtWidget(menu, anchor, rect) != nil;
}
static GTK4MenuSession *showMenuAtWidget(NSMenu *menu, GtkWidget *anchor, const GdkRectangle *rect)
{
  if (!menu || !anchor || !gtk_widget_get_mapped(anchor)) return nil;
  if (menuHasItemView(menu)) return nil;
  if ([[menu delegate] respondsToSelector:@selector(menuWillOpen:)])
    [[menu delegate] menuWillOpen:menu];
  GTK4MenuSession *session = [GTK4MenuSession new];
  g_object_set_data_full(G_OBJECT(session->actions), "appkit-menu", [menu retain], releaseMenu);
  session->popover = gtk_popover_menu_new_from_model_full(NULL, GTK_POPOVER_MENU_NESTED);
  g_object_ref_sink(session->popover);
  gtk_popover_set_has_arrow(GTK_POPOVER(session->popover), FALSE);
  gtk_widget_set_halign(session->popover, GTK_ALIGN_START);
  gtk_widget_set_parent(session->popover, anchor);
  gtk_popover_set_position(GTK_POPOVER(session->popover), GTK_POS_BOTTOM);
  if (rect) gtk_popover_set_pointing_to(GTK_POPOVER(session->popover), rect);
  gtk_widget_insert_action_group(session->popover, "native", G_ACTION_GROUP(session->actions));
  GMenu *model = [session modelForMenu:menu];
  gtk_popover_menu_set_menu_model(GTK_POPOVER_MENU(session->popover), G_MENU_MODEL(model));
  g_object_unref(model);
  g_signal_connect(session->popover, "closed", G_CALLBACK(nativeMenuClosed), session);
  g_signal_connect(session->popover, "unmap", G_CALLBACK(nativeMenuClosed), session);
  gtk_popover_popup(GTK_POPOVER(session->popover));
  if (!gtk_widget_get_mapped(session->popover))
    nativeMenuClosed(session->popover, session);
  return session;
}

static GTK4MenuSession *GTK4ShowMenuInWindow(NSMenu *menu, NSRect rect, NSWindow *owner)
{
  GtkWindow *host = GTK4AdwaitaHostForWindow(owner);
  if (!host) return nil;
  GtkWidget *anchor = GTK4AdwaitaWindowContent(host);
  graphene_rect_t body;
  if (!gtk_widget_compute_bounds(anchor, GTK_WIDGET(host), &body)) return nil;
  // Window-base coordinates include AppKit's view scaling. Convert those
  // backing units to GTK logical units and reverse the vertical axis.
  CGFloat factor = 1.0 / GTK4AdwaitaDisplayScale();
  GdkRectangle pointing = {
    lround(NSMinX(rect) * factor - body.origin.x),
    lround(gtk_widget_get_height(GTK_WIDGET(host)) - NSMaxY(rect) * factor - body.origin.y),
    MAX(1, lround(NSWidth(rect) * factor)),
    MAX(1, lround(NSHeight(rect) * factor))
  };
  return showMenuAtWidget(menu, anchor, &pointing);
}

BOOL GTK4ShowNativeMenu(NSMenu *menu, NSRect rect, NSWindow *owner)
{
  if (!owner) return NO;
  return GTK4ShowMenuInWindow(menu, [owner convertRectFromScreen:rect], owner) != nil;
}

/* As AppKit's -popUpMenuPositioningItem:atLocation:inView: and context
   menus do, return once the menu has closed and the chosen item has sent
   its action: callers read what was chosen then, and an item's target may
   be gone once they return. Inside GLib's own dispatch, as in a GTK signal
   handler, the menu is only shown. */
BOOL GTK4RunNativeMenu(NSMenu *menu, NSRect rect, NSWindow *owner)
{
  if (!owner) return NO;
  GTK4MenuSession *session = GTK4ShowMenuInWindow(menu, [owner convertRectFromScreen:rect], owner);
  if (!session) return NO;
  if (g_main_depth() > 0) return YES;
  [session retain];
  while (!session->finished) {
    for (int i = 0; i < 64 && g_main_context_pending(NULL); i++)
      g_main_context_iteration(NULL, FALSE);
    if (session->finished) break;
    [[NSRunLoop currentRunLoop] runMode:NSEventTrackingRunLoopMode
                            beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  [session release];
  return YES;
}

BOOL GTK4TrackNativeMenu(NSMenuView *view, NSEvent *event)
{
  NSMenu *menu = [view menu];
  if ([menu _ownedByPopUp]) return NO;
  if ([view isHorizontal]) {
    NSPoint point = [view convertPoint:[event locationInWindow] fromView:nil];
    NSInteger index = [view indexOfItemAtPoint:point];
    if (index < 0 || index >= [menu numberOfItems]) return NO;
    NSMenuItem *item = [menu itemAtIndex:index];
    if (![item isEnabled] || ![item hasSubmenu]) return NO;
    NSRect rect = [view convertRect:[view rectOfItemAtIndex:index] toView:nil];
    return GTK4ShowMenuInWindow([item submenu], rect, [view window]) != nil;
  }
  NSPoint point = [event locationInWindow];
  return GTK4ShowMenuInWindow(menu, NSMakeRect(point.x, point.y, 1, 1), [event window]) != nil;
}
