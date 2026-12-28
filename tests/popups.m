#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaView.h"
#import "GTK4AdwaitaCustomView.h"

/* Pop-ups as an application's status bar has them (TextMate's): menus filled
   when they are about to open, an empty pop-up, and an action pop-up showing
   a gear of its own whose menu has submenus. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Filler : NSObject
{
@public
  NSUInteger opened, cellOpened;
}
@end
@implementation Filler
- (void)willPopUp:(NSNotification *)notification
{
  opened++;
  NSPopUpButton *popup=[notification object];
  [[popup menu] removeAllItems];
  [popup addItemsWithTitles:@[@"C", @"Objective-C", @"Python"]];
  [popup selectItemAtIndex:1];
}
- (void)cellWillPopUp:(NSNotification *)notification { cellOpened++; }
- (void)fillActions:(NSNotification *)notification
{
  opened++;
  NSPopUpButton *popup=[notification object];
  [[popup menu] removeAllItems];
  NSMenuItem *bundle=[[popup menu] addItemWithTitle:@"Bundle" action:NULL keyEquivalent:@""];
  NSMenu *submenu=[[[NSMenu alloc] initWithTitle:@"Bundle"] autorelease];
  [submenu addItemWithTitle:@"Command" action:@selector(command:) keyEquivalent:@""];
  [bundle setSubmenu:submenu];
}
- (void)command:(id)sender {}
@end

static void pump(double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([end timeIntervalSinceNow] > 0) {
    for (int i=0;i<64 && g_main_context_pending(NULL);i++) g_main_context_iteration(NULL,FALSE);
    NSEvent *event = [NSApp nextEventMatchingMask:NSAnyEventMask
      untilDate:[NSDate dateWithTimeIntervalSinceNow:.005] inMode:NSDefaultRunLoopMode dequeue:YES];
    if (event) [NSApp sendEvent:event];
    [NSApp updateWindows];
  }
}

static GtkWidget *findType(GtkWidget *widget, GType type)
{
  if (G_TYPE_CHECK_INSTANCE_TYPE(widget, type)) return widget;
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child)) {
    GtkWidget *found=findType(child, type);
    if (found) return found;
  }
  return NULL;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,500,120)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];
  Filler *filler=[[Filler new] autorelease];
  NSNotificationCenter *center=[NSNotificationCenter defaultCenter];

  // A grammar pop-up: no items until it opens, its cell showing an item of
  // no title meanwhile.
  NSPopUpButton *grammar=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(10,80,150,24) pullsDown:NO] autorelease];
  [[grammar cell] setMenuItem:[[[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""] autorelease]];
  [content addSubview:grammar];
  [center addObserver:filler selector:@selector(willPopUp:) name:NSPopUpButtonWillPopUpNotification object:grammar];
  [center addObserver:filler selector:@selector(cellWillPopUp:) name:NSPopUpButtonCellWillPopUpNotification object:[grammar cell]];

  // A tab size pull-down.
  NSPopUpButton *tabSize=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(170,80,120,24) pullsDown:YES] autorelease];
  [tabSize addItemsWithTitles:@[@"Tab Size: 4", @"2", @"4"]];
  [content addSubview:tabSize];
  [center addObserver:filler selector:@selector(willPopUp:) name:NSPopUpButtonWillPopUpNotification object:tabSize];

  // An action pop-up: a gear of its own, and a menu of submenus filled when
  // it opens.
  NSPopUpButton *actions=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(300,80,40,24) pullsDown:NO] autorelease];
  NSMenuItem *gear=[[[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""] autorelease];
  [gear setImage:[NSImage imageNamed:NSImageNameActionTemplate]];
  [[actions cell] setUsesItemFromMenu:NO];
  [[actions cell] setMenuItem:gear];
  [actions setBordered:NO];
  [content addSubview:actions];
  [center addObserver:filler selector:@selector(fillActions:) name:NSPopUpButtonWillPopUpNotification object:actions];

  CHECK([GTK4AdwaitaView supportsView:actions], @"an action pop-up is native");
  [window makeKeyAndOrderFront:nil]; pump(1);
  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GTK4AdwaitaControls *peers=host->_nativeControls;

  // The empty pop-up shows its cell's title, not GTK's "(None)".
  GtkWidget *dropDown=[peers widgetForView:grammar];
  CHECK(GTK_IS_DROP_DOWN(dropDown), @"the grammar pop-up is a drop-down");
  GtkStack *stack=GTK_STACK(findType(dropDown, GTK_TYPE_STACK));
  GtkWidget *empty=gtk_stack_get_child_by_name(stack, "empty");
  CHECK(GTK_IS_LABEL(empty) && !strcmp(gtk_label_get_label(GTK_LABEL(empty)), ""),
    @"an empty pop-up shows its cell's title");

  // Opening it tells the observers first, then lists what they put in.
  g_signal_emit_by_name(dropDown, "activate");
  pump(.3);
  CHECK(filler->opened==1 && filler->cellOpened==1, @"the pop-up and its cell tell they will pop up");
  GListModel *model=gtk_drop_down_get_model(GTK_DROP_DOWN(dropDown));
  CHECK(g_list_model_get_n_items(model)==3, @"the drop-down lists the items filled in");
  CHECK(gtk_drop_down_get_selected(GTK_DROP_DOWN(dropDown))==1, @"and selects the one selected");
  GtkWidget *list=findType(dropDown, GTK_TYPE_POPOVER);
  if (list) gtk_popover_popdown(GTK_POPOVER(list));
  pump(.3);

  // Opening it again empties the menu, the selected item with it, and fills
  // it anew; then the user chooses an item. TextMate crashed here when the
  // cell still selected the removed item.
  g_signal_emit_by_name(dropDown, "activate");
  pump(.3);
  CHECK(filler->opened==2 && [[grammar selectedItem] menu]==[grammar menu],
    @"the selected item is one of the filled menu");
  list=findType(dropDown, GTK_TYPE_POPOVER);
  if (list) gtk_popover_popdown(GTK_POPOVER(list));
  gtk_drop_down_set_selected(GTK_DROP_DOWN(dropDown), 2);
  pump(.3);
  CHECK([[grammar titleOfSelectedItem] isEqual:@"Python"] && [[grammar selectedItem] state]==NSOnState
    && [[grammar itemAtIndex:1] state]==NSOffState, @"choosing an item of the filled menu selects it");

  // So does opening the pull-down.
  GtkWidget *menuButton=[peers widgetForView:tabSize];
  CHECK(GTK_IS_MENU_BUTTON(menuButton), @"the pull-down is a menu button");
  gtk_menu_button_popup(GTK_MENU_BUTTON(menuButton));
  pump(.3);
  CHECK(filler->opened==3, @"the pull-down tells it will pop up");
  gtk_menu_button_popdown(GTK_MENU_BUTTON(menuButton));
  pump(.3);

  // The action pop-up is a flat button showing the gear and an arrow, which
  // opens its menu, submenus included, as a GTK menu.
  GtkWidget *button=[peers widgetForView:actions];
  CHECK(GTK_IS_BUTTON(button) && !GTK_IS_MENU_BUTTON(button), @"the action pop-up is a button");
  CHECK(!gtk_button_get_has_frame(GTK_BUTTON(button)), @"a borderless pop-up is flat");
  GtkWidget *child=gtk_button_get_child(GTK_BUTTON(button));
  GtkWidget *picture=gtk_widget_get_first_child(child), *arrow=gtk_widget_get_last_child(child);
  CHECK(GTK_IS_IMAGE(picture) && picture!=arrow, @"the button shows the gear");
  printf("gear icon: %s\n", gtk_image_get_icon_name(GTK_IMAGE(picture)) ?: "(paintable)");
  CHECK(GTK_IS_IMAGE(arrow) && !g_strcmp0(gtk_image_get_icon_name(GTK_IMAGE(arrow)), "pan-down-symbolic"),
    @"and an arrow");
  g_signal_emit_by_name(button, "clicked");
  pump(.3);
  CHECK(filler->opened==4, @"the action pop-up tells it will pop up");
  CHECK([actions numberOfItems]==1 && [[actions itemAtIndex:0] hasSubmenu], @"its menu was filled");
  GtkWidget *popover=findType(button, GTK_TYPE_POPOVER_MENU);
  CHECK(popover && gtk_widget_get_mapped(popover), @"the button opens its menu");
  CHECK([peers widgetForView:actions]==button, @"a filled menu with submenus keeps the button");
  gtk_popover_popdown(GTK_POPOVER(popover));
  pump(.3);

  printf("pop-up tests passed\n");
  [pool release];
  return 0;
}
