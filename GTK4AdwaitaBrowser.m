#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "GTK4AdwaitaView.h"
#import "GTK4AdwaitaImages.h"
#import "GTK4AdwaitaMenu.h"
#import "GTK4AdwaitaGuard.h"

/* An NSBrowser shown as GTK lists side by side, one for each column the
   browser has loaded, as GNOME's column views are. AppKit keeps the model:
   its matrices and cells, which the delegate fills, and its selection. A
   click in a list selects the matrix's cell and goes through -doClick:, as
   AppKit's own click does, so the browser loads the next column and sends
   its action. The lists follow the browser's columns and selection, which
   the application also changes in code. */

@interface GTK4AdwaitaBrowserPeer : NSObject
{
@public
  id browserReference;		// Weak: the browser owns the widget.
  GtkWidget *root;		// Scrolls the columns horizontally.
  GtkWidget *box;
  NSMutableArray *columns;	// The GtkListBox of each column.
  NSMutableArray *contents;	// What each column's rows show.
  NSArray *selection;
  NSInteger synchronizing;
  guint64 frames;
  BOOL revealSelection;		// The selected rows still need scrolling to.
  NSInteger interacting;	// A pointer or key event in a list is going on.
}
- (NSBrowser *)browser;
- (void)synchronize;
- (void)reveal;
@end

static NSString *cellTitle(NSCell *cell)
{
  return [cell stringValue] ?: @"";
}

/* TextMate dims the names of disabled bundles with a lighter text colour. */
static BOOL cellDimmed(NSCell *cell)
{
  if (![cell isEnabled]) return YES;
  NSAttributedString *title = [cell attributedStringValue];
  NSColor *color = [title length] ? [title attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
  if (!color) return NO;
  if ([color isEqual:[NSColor tertiaryLabelColor]] || [color isEqual:[NSColor disabledControlTextColor]]
      || [color isEqual:[NSColor secondaryLabelColor]])
    return YES;
  NSColor *rgb = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  return rgb && [rgb alphaComponent] < .75;
}

static NSArray *columnContents(NSBrowser *browser, NSInteger column)
{
  NSMatrix *matrix = [browser matrixInColumn:column];
  NSMutableArray *rows = [NSMutableArray array];
  NSInteger count = matrix ? [matrix numberOfRows] : 0;
  for (NSInteger row = 0; row < count; row++) {
    NSCell *cell = [browser loadedCellAtRow:row column:column];
    if (!cell) { [rows addObject:@[@"", @YES, @NO, [NSNull null]]]; continue; }
    BOOL leaf = [cell respondsToSelector:@selector(isLeaf)] ? [(NSBrowserCell *)cell isLeaf] : YES;
    [rows addObject:@[cellTitle(cell), @(leaf), @(cellDimmed(cell)), [cell image] ?: (id)[NSNull null]]];
  }
  return rows;
}

static GtkWidget *rowWidget(NSArray *content)
{
  GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
  id image = content[3];
  if (image != [NSNull null]) {
    GdkTexture *texture = GTK4AdwaitaTextureForImage(image);
    GtkWidget *icon = texture ? gtk_image_new_from_paintable(GDK_PAINTABLE(texture)) : gtk_image_new();
    gtk_image_set_pixel_size(GTK_IMAGE(icon), 16);
    gtk_box_append(GTK_BOX(row), icon);
  }
  GtkWidget *label = gtk_label_new([content[0] UTF8String]);
  gtk_label_set_xalign(GTK_LABEL(label), 0);
  gtk_label_set_ellipsize(GTK_LABEL(label), PANGO_ELLIPSIZE_END);
  gtk_widget_set_hexpand(label, TRUE);
  if ([content[2] boolValue]) gtk_widget_add_css_class(label, "dim-label");
  gtk_box_append(GTK_BOX(row), label);
  if (![content[1] boolValue]) {
    GtkWidget *more = gtk_image_new_from_icon_name("go-next-symbolic");
    gtk_widget_add_css_class(more, "dim-label");
    gtk_box_append(GTK_BOX(row), more);
  }
  return row;
}

static NSInteger columnOfList(GTK4AdwaitaBrowserPeer *peer, GtkWidget *list)
{
  for (NSUInteger column = 0; column < [peer->columns count]; column++)
    if ([peer->columns[column] pointerValue] == list) return column;
  return -1;
}

static void focusColumn(GTK4AdwaitaBrowserPeer *peer, NSInteger column)
{
  if (column < 0 || column >= (NSInteger)[peer->columns count]) return;
  GtkListBox *list = [peer->columns[column] pointerValue];
  GtkListBoxRow *row = gtk_list_box_get_selected_row(list) ?: gtk_list_box_get_row_at_index(list, 0);
  if (!row) return;
  if (!gtk_list_box_row_is_selected(row)) gtk_list_box_select_row(list, row);
  gtk_widget_grab_focus(GTK_WIDGET(row));
}

static void rowSelected(GtkListBox *list, GtkListBoxRow *row, gpointer data)
{
  GTK4AdwaitaBrowserPeer *peer = data;
  NSBrowser *browser = [peer browser];
  NSInteger column = columnOfList(peer, GTK_WIDGET(list));
  if (peer->synchronizing || !browser || !row || column < 0) return;
  // A list also selects the row it gets the focus on, as when GTK moves
  // the focus out of a column that goes: only the user's selection counts.
  if (!peer->interacting) { [peer synchronize]; return; }
  NSMatrix *matrix = [browser matrixInColumn:column];
  NSInteger index = gtk_list_box_row_get_index(row);
  if (!matrix || index < 0 || index >= [matrix numberOfRows]) return;
  // A list selects the row it gets the focus on, which may be the row the
  // browser has selected already: that is no click.
  if (index == [browser selectedRowInColumn:column] && column == [browser lastColumn] - ([[browser selectedCellInColumn:column] isLeaf] ? 0 : 1))
    return;
  NSWindow *window = [browser window];
  GtkRoot *gtkRoot = gtk_widget_get_root(GTK_WIDGET(list));
  GtkWidget *focus = gtkRoot ? gtk_root_get_focus(gtkRoot) : NULL;
  BOOL focused = focus && gtk_widget_is_ancestor(focus, peer->root);
  // Making the browser first responder moves the GTK focus into it, which
  // selects a row: only when the focus is elsewhere.
  if (!focused && [browser acceptsFirstResponder] && [window firstResponder] != browser) {
    peer->synchronizing++;
    [window makeFirstResponder:browser];
    peer->synchronizing--;
  }
  [matrix selectCellAtRow:index column:0];
  [browser doClick:matrix];
  [peer synchronize];
}

static gboolean endInteraction(gpointer data)
{
  GTK4AdwaitaBrowserPeer *peer = data;
  peer->interacting = 0;
  [peer release];
  return G_SOURCE_REMOVE;
}

/* The selection a list makes while the user presses a button or a key in
   it is the user's. */
static void beginInteraction(GTK4AdwaitaBrowserPeer *peer)
{
  peer->interacting = 1;
}

static void finishInteraction(GTK4AdwaitaBrowserPeer *peer)
{
  g_idle_add(endInteraction, [peer retain]);
}

static void selectionPressed(GtkGestureClick *gesture, int presses, double x, double y, gpointer data)
{
  beginInteraction(data);
}

static void selectionReleased(GtkGestureClick *gesture, int presses, double x, double y, gpointer data)
{
  finishInteraction(data);
}

static void selectionCancelled(GtkGesture *gesture, GdkEventSequence *sequence, gpointer data)
{
  finishInteraction(data);
}

static gboolean selectionKeyPressed(GtkEventControllerKey *controller, guint key, guint code, GdkModifierType state, gpointer data)
{
  beginInteraction(data);
  finishInteraction(data);
  return FALSE;
}

static void listPressed(GtkGestureClick *gesture, int presses, double x, double y, gpointer data)
{
  GTK4AdwaitaBrowserPeer *peer = data;
  GtkWidget *list = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(gesture));
  NSInteger column = columnOfList(peer, list);
  NSBrowser *browser = [peer browser];
  GtkListBoxRow *row = gtk_list_box_get_row_at_y(GTK_LIST_BOX(list), y);
  if (!browser || column < 0 || !row) return;
  if (gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(gesture)) == GDK_BUTTON_SECONDARY) {
    NSCell *cell = [browser loadedCellAtRow:gtk_list_box_row_get_index(row) column:column];
    NSMenu *menu = [cell menu] ?: [browser menu];
    if (menu) {
      GdkRectangle rect = { (int)x, (int)y, 1, 1 };
      GTK4AdwaitaShowMenuAtWidget(menu, list, &rect);
    }
  } else if (presses == 2 && [browser doubleAction]) {
    [browser doDoubleClick:[browser matrixInColumn:column]];
  }
}

static gboolean listKeyPressed(GtkEventControllerKey *controller, guint key, guint code, GdkModifierType state, gpointer data)
{
  GTK4AdwaitaBrowserPeer *peer = data;
  NSInteger column = columnOfList(peer, gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(controller)));
  if (column < 0) return FALSE;
  if (key == GDK_KEY_Right || key == GDK_KEY_KP_Right) { focusColumn(peer, column + 1); return TRUE; }
  if (key == GDK_KEY_Left || key == GDK_KEY_KP_Left) { focusColumn(peer, column - 1); return TRUE; }
  return FALSE;
}

static gboolean browserTick(GtkWidget *widget, GdkFrameClock *clock, gpointer data)
{
  GTK4AdwaitaBrowserPeer *peer = data;
  // A few times a second is enough to follow changes made in code.
  if (peer->frames++ % 6 == 0) GTK4_GUARD([peer synchronize];)
  else if (peer->revealSelection) [peer reveal];
  return G_SOURCE_CONTINUE;
}

static void releasePeer(gpointer data)
{
  GTK4AdwaitaBrowserPeer *peer = data;
  peer->root = NULL;
  [peer release];
}

@implementation GTK4AdwaitaBrowserPeer
- (NSBrowser *)browser
{
  return objc_loadWeak(&browserReference);
}
- (void)dealloc
{
  objc_storeWeak(&browserReference, nil);
  [columns release];
  [contents release];
  [selection release];
  [super dealloc];
}

- (GtkWidget *)newColumn
{
  GtkWidget *list = gtk_list_box_new();
  gtk_list_box_set_selection_mode(GTK_LIST_BOX(list), GTK_SELECTION_SINGLE);
  gtk_widget_add_css_class(list, "navigation-sidebar");
  gtk_widget_add_css_class(list, "gnustep-browser-column");
  g_signal_connect(list, "row-selected", G_CALLBACK(rowSelected), self);
  GtkGesture *press = gtk_gesture_click_new();
  gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(press), 0);
  g_signal_connect(press, "pressed", G_CALLBACK(listPressed), self);
  gtk_widget_add_controller(list, GTK_EVENT_CONTROLLER(press));
  GtkEventController *keys = gtk_event_controller_key_new();
  g_signal_connect(keys, "key-pressed", G_CALLBACK(listKeyPressed), self);
  gtk_widget_add_controller(list, keys);
  // Before the list's own handling, which selects rows.
  GtkGesture *selecting = gtk_gesture_click_new();
  gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(selecting), GTK_PHASE_CAPTURE);
  g_signal_connect(selecting, "pressed", G_CALLBACK(selectionPressed), self);
  g_signal_connect(selecting, "released", G_CALLBACK(selectionReleased), self);
  g_signal_connect(selecting, "cancel", G_CALLBACK(selectionCancelled), self);
  gtk_widget_add_controller(list, GTK_EVENT_CONTROLLER(selecting));
  GtkEventController *selectingKeys = gtk_event_controller_key_new();
  gtk_event_controller_set_propagation_phase(selectingKeys, GTK_PHASE_CAPTURE);
  g_signal_connect(selectingKeys, "key-pressed", G_CALLBACK(selectionKeyPressed), self);
  gtk_widget_add_controller(list, selectingKeys);

  GtkWidget *scroller = gtk_scrolled_window_new();
  gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
  // A column is at least the browser's column width, and as wide as its titles.
  gtk_scrolled_window_set_propagate_natural_width(GTK_SCROLLED_WINDOW(scroller), TRUE);
  gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), list);
  if ([columns count]) gtk_box_append(GTK_BOX(box), gtk_separator_new(GTK_ORIENTATION_VERTICAL));
  gtk_box_append(GTK_BOX(box), scroller);
  return list;
}

- (void)removeColumnsFrom:(NSUInteger)first
{
  while ([columns count] > first) {
    GtkWidget *scroller = gtk_widget_get_ancestor([[columns lastObject] pointerValue], GTK_TYPE_SCROLLED_WINDOW);
    GtkWidget *separator = gtk_widget_get_prev_sibling(scroller);
    gtk_box_remove(GTK_BOX(box), scroller);
    if (separator) gtk_box_remove(GTK_BOX(box), separator);
    [columns removeLastObject];
    [contents removeLastObject];
  }
}

- (void)synchronize
{
  NSBrowser *view = [self browser];
  if (!view || !root || synchronizing) return;
  synchronizing++;
  NSInteger last = [view lastColumn];
  if (last < 0 && [view matrixInColumn:0]) last = 0;
  NSMutableArray *selected = [NSMutableArray array];
  CGFloat scale = [[view window] userSpaceScaleFactor] ?: 1;
  BOOL added = NO;
  [self removeColumnsFrom:MAX(0, last + 1)];
  for (NSInteger column = 0; column <= last; column++) {
    NSArray *rows = columnContents(view, column);
    if (column >= (NSInteger)[columns count]) {
      [columns addObject:[NSValue valueWithPointer:[self newColumn]]];
      [contents addObject:@[]];
      added = YES;
    }
    GtkListBox *list = [columns[column] pointerValue];
    CGFloat width = [view widthOfColumn:column];
    if (!(width > 0)) width = [view minColumnWidth];
    gtk_widget_set_size_request(gtk_widget_get_ancestor(GTK_WIDGET(list), GTK_TYPE_SCROLLED_WINDOW),
      MAX(80, (int)lround(width * scale)), -1);
    if (![contents[column] isEqual:rows]) {
      gtk_list_box_remove_all(list);
      for (NSArray *row in rows) gtk_list_box_append(list, rowWidget(row));
      contents[column] = rows;
    }
    NSInteger row = [view selectedRowInColumn:column];
    [selected addObject:@(row)];
    GtkListBoxRow *wanted = row >= 0 ? gtk_list_box_get_row_at_index(list, row) : NULL;
    if (gtk_list_box_get_selected_row(list) != wanted) {
      if (wanted) gtk_list_box_select_row(list, wanted);
      else gtk_list_box_unselect_all(list);
    }
  }
  if (![selection isEqual:selected] || added) {
    ASSIGN(selection, selected);
    revealSelection = YES;
  }
  if (revealSelection) [self reveal];
  synchronizing--;
}

/* Scrolls to the last column and to the selected row of each column, once
   GTK has placed the rows. */
- (void)reveal
{
  for (NSUInteger column = 0; column < [columns count]; column++) {
    GtkListBoxRow *row = gtk_list_box_get_selected_row([columns[column] pointerValue]);
    if (!row) continue;
    graphene_rect_t bounds;
    GtkWidget *scroller = gtk_widget_get_ancestor(GTK_WIDGET(row), GTK_TYPE_SCROLLED_WINDOW);
    GtkAdjustment *adjustment = gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(scroller));
    if (!gtk_widget_get_mapped(GTK_WIDGET(row)) || gtk_widget_get_height(GTK_WIDGET(row)) <= 0
        || gtk_adjustment_get_page_size(adjustment) <= 0
        || !gtk_widget_compute_bounds(GTK_WIDGET(row), gtk_scrolled_window_get_child(GTK_SCROLLED_WINDOW(scroller)), &bounds))
      return;
    gtk_adjustment_clamp_page(adjustment, bounds.origin.y, bounds.origin.y + bounds.size.height);
  }
  GtkAdjustment *horizontal = gtk_scrolled_window_get_hadjustment(GTK_SCROLLED_WINDOW(root));
  if (gtk_adjustment_get_page_size(horizontal) <= 0) return;
  gtk_adjustment_set_value(horizontal, gtk_adjustment_get_upper(horizontal));
  revealSelection = NO;
}
@end

/* Rows as tall as AppKit's browser rows, with the sidebar's selection. */
static void installStyle(void)
{
  GdkDisplay *display = gdk_display_get_default();
  if (!display || g_object_get_data(G_OBJECT(display), "appkit-browser-style")) return;
  GtkCssProvider *provider = gtk_css_provider_new();
  gtk_css_provider_load_from_string(provider,
    "list.navigation-sidebar.gnustep-browser-column > row { min-height: 22px; padding-top: 1px; padding-bottom: 1px; }");
  gtk_style_context_add_provider_for_display(display, GTK_STYLE_PROVIDER(provider),
    GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  g_object_set_data_full(G_OBJECT(display), "appkit-browser-style", provider, g_object_unref);
}

GtkWidget *GTK4AdwaitaBrowserWidget(NSBrowser *browser)
{
  installStyle();
  GTK4AdwaitaBrowserPeer *peer = [GTK4AdwaitaBrowserPeer new];
  objc_storeWeak(&peer->browserReference, browser);
  peer->columns = [NSMutableArray new];
  peer->contents = [NSMutableArray new];
  peer->root = gtk_scrolled_window_new();
  gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(peer->root), GTK_POLICY_AUTOMATIC, GTK_POLICY_NEVER);
  gtk_widget_add_css_class(peer->root, "view");
  peer->box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
  gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(peer->root), peer->box);
  g_object_set_data_full(G_OBJECT(peer->root), "appkit-browser-peer", peer, releasePeer);
  gtk_widget_add_tick_callback(peer->root, browserTick, peer, NULL);
  [peer synchronize];
  return peer->root;
}

@implementation NSBrowser (GTK4AdwaitaNative)
- (GtkWidget *)gtk4NativeWidget
{
  return GTK4AdwaitaBrowserWidget(self);
}
@end
