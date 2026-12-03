#import "GTK4AdwaitaMenu.h"
#import "GTK4AdwaitaWindow.h"
#include <math.h>

@interface GTK4MenuSession : NSObject
{
@public
  GtkWidget *popover;
  GSimpleActionGroup *actions;
  NSMutableArray *items;
  NSDictionary *selection;
  BOOL finishing;
  guint submenuCount;
}
- (GMenu *)modelForMenu:(NSMenu *)menu;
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
  if (item) {
    NSInteger index = [selectedMenu indexOfItem:item];
    if (index >= 0 && index < [selectedMenu numberOfItems])
      [selectedMenu performActionForItemAtIndex:index];
  }
  return G_SOURCE_REMOVE;
}

static void releaseMenu(gpointer data) { [(id)data release]; }

static void nativeMenuClosed(GtkWidget *popover, gpointer data)
{
  GTK4MenuSession *session = data;
  if (session->finishing) return;
  session->finishing = YES;
  // The action can arrive after ::closed. Dispatch after the popup grab is
  // released, so an AppKit action can open a window or run a modal loop.
  g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, finishMenu, session, releaseMenu);
}

static void nativeMenuActivated(GSimpleAction *action, GVariant *parameter, gpointer data)
{
  GTK4MenuSession *session = data;
  if (session->selection) return;
  NSUInteger index = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(action), "menu-index"));
  session->selection = [[session->items objectAtIndex:index] retain];
  gtk_popover_popdown(GTK_POPOVER(session->popover));
}

static void nativeSubmenuState(GSimpleAction *action, GVariant *value, gpointer data)
{
  g_simple_action_set_state(action, value);
}
static gboolean nativeMenuShortcut(GtkWidget *widget, GVariant *arguments, gpointer data)
{
  GAction *action = data;
  if (!g_action_get_enabled(action)) return FALSE;
  g_action_activate(action, NULL);
  return TRUE;
}

@implementation GTK4MenuSession
- (id)init
{
  self = [super init];
  if (self) {
    items = [NSMutableArray new];
    actions = g_simple_action_group_new();
  }
  return self;
}
- (void)dealloc
{
  [selection release];
  [items release];
  g_object_unref(actions);
  [super dealloc];
}
- (GMenu *)modelForMenu:(NSMenu *)menu
{
  [menu update];
  GMenu *model = g_menu_new();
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
    // GMenu labels use '_' as a mnemonic marker; preserve literal underscores.
    NSString *label = [[item title] stringByReplacingOccurrencesOfString:@"_" withString:@"__"];
    GMenuItem *nativeItem;
    if ([item hasSubmenu]) {
      GMenu *submenu = [self modelForMenu:[item submenu]];
      nativeItem = g_menu_item_new_submenu([label UTF8String], G_MENU_MODEL(submenu));
      g_object_unref(submenu);
      NSString *name = [NSString stringWithFormat:@"submenu%u", submenuCount++];
      NSString *detailed = [@"native." stringByAppendingString:name];
      GSimpleAction *openAction = g_simple_action_new_stateful([name UTF8String], NULL,
        g_variant_new_boolean(FALSE));
      g_simple_action_set_enabled(openAction, [item isEnabled]);
      g_signal_connect(openAction, "change-state", G_CALLBACK(nativeSubmenuState), NULL);
      g_action_map_add_action(G_ACTION_MAP(actions), G_ACTION(openAction));
      g_menu_item_set_attribute(nativeItem, "submenu-action", "s", [detailed UTF8String]);
      g_object_unref(openAction);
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
      if ([key length]) {
        NSUInteger mask = [item keyEquivalentModifierMask];
        GdkModifierType modifiers = 0;
        if (mask & NSCommandKeyMask) modifiers |= GDK_CONTROL_MASK;
        if (mask & NSAlternateKeyMask) modifiers |= GDK_ALT_MASK;
        if (mask & NSControlKeyMask) modifiers |= GDK_CONTROL_MASK;
        if (mask & NSShiftKeyMask) modifiers |= GDK_SHIFT_MASK;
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
    g_menu_append_item(section, nativeItem);
    g_object_unref(nativeItem);
  }
  if (g_menu_model_get_n_items(G_MENU_MODEL(section)))
    g_menu_append_section(model, NULL, G_MENU_MODEL(section));
  g_object_unref(section);
  return model;
}
@end

// GMenu can't hold an AppKit view: AppKit shows menus that have one.
static BOOL menuHasItemView(NSMenu *menu)
{
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item respondsToSelector:@selector(view)] && [(id)item view]) return YES;
    if ([item hasSubmenu] && menuHasItemView([item submenu])) return YES;
  }
  return NO;
}

BOOL GTK4AdwaitaShowMenuAtWidget(NSMenu *menu, GtkWidget *anchor, const GdkRectangle *rect)
{
  if (!menu || !anchor || !gtk_widget_get_mapped(anchor)) return NO;
  if (menuHasItemView(menu)) return NO;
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
  return YES;
}

static BOOL GTK4ShowMenuInWindow(NSMenu *menu, NSRect rect, NSWindow *owner)
{
  GtkWindow *host = GTK4AdwaitaHostForWindow(owner);
  if (!host) return NO;
  GtkWidget *anchor = GTK4AdwaitaWindowContent(host);
  graphene_rect_t body;
  if (!gtk_widget_compute_bounds(anchor, GTK_WIDGET(host), &body)) return NO;
  // Window-base coordinates include AppKit's view scaling. Convert those
  // backing units to GTK logical units and reverse the vertical axis.
  CGFloat factor = 1.0 / GTK4AdwaitaDisplayScale();
  GdkRectangle pointing = {
    lround(NSMinX(rect) * factor - body.origin.x),
    lround(gtk_widget_get_height(GTK_WIDGET(host)) - NSMaxY(rect) * factor - body.origin.y),
    MAX(1, lround(NSWidth(rect) * factor)),
    MAX(1, lround(NSHeight(rect) * factor))
  };
  return GTK4AdwaitaShowMenuAtWidget(menu, anchor, &pointing);
}

BOOL GTK4ShowNativeMenu(NSMenu *menu, NSRect rect, NSWindow *owner)
{
  if (!owner) return NO;
  return GTK4ShowMenuInWindow(menu, [owner convertRectFromScreen:rect], owner);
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
    return GTK4ShowMenuInWindow([item submenu], rect, [view window]);
  }
  NSPoint point = [event locationInWindow];
  return GTK4ShowMenuInWindow(menu, NSMakeRect(point.x, point.y, 1, 1), [event window]);
}
