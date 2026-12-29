#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* A cell-based table as TextMate's bundle preferences: an editable switch
   column and a text column bound to an array controller, a date column
   with a formatter, and a link button column, with a delegate that
   disables cells and refuses edits. The table is a native GTK column view:
   switch cells are check boxes that edit the bound objects, button cells
   are buttons that send their action from the table, and text cells show
   their formatted string. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Item : NSObject
@property (copy) NSString *name;
@property NSInteger state;
@property BOOL locked;
@property (retain) NSDate *updated;
@end
@implementation Item
@end

@interface Delegate : NSObject <NSTableViewDelegate>
{
@public
  NSArrayController *controller;
  NSInteger clickedRow;
}
@end
@implementation Delegate
- (void)tableView:(NSTableView *)table willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  Item *item = controller.arrangedObjects[row];
  if ([column.identifier isEqual:@"state"]) [cell setEnabled:!item.locked];
  if ([column.identifier isEqual:@"link"]) {
    [cell setEnabled:row != 1];
    [cell setImage:row != 1 ? [NSImage imageNamed:@"NSFollowLinkFreestandingTemplate"] : nil];
  }
}
- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  return ![controller.arrangedObjects[row] locked];
}
- (void)openLink:(NSTableView *)table { clickedRow = table.clickedRow; }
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

static void collect(GtkWidget *widget, GType type, NSMutableArray *found)
{
  if (G_TYPE_CHECK_INSTANCE_TYPE(widget, type)) [found addObject:[NSValue valueWithPointer:widget]];
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child))
    collect(child, type, found);
}
static NSArray *widgets(GtkWidget *root, GType type)
{
  NSMutableArray *found=[NSMutableArray array];
  collect(root, type, found);
  return found;
}
#define W(value) ((GtkWidget *)[(value) pointerValue])

static NSTableColumn *column(NSString *identifier, NSString *title, BOOL editable, CGFloat width)
{
  NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:identifier] autorelease];
  [[column headerCell] setStringValue:title];
  [column setEditable:editable];
  [column setWidth:width];
  return column;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,500,300)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];

  NSMutableArray *items=[NSMutableArray array];
  NSArray *names=@[@"C", @"Diff", @"Git"];
  for (NSUInteger i=0;i<names.count;i++) {
    Item *item=[[Item new] autorelease];
    item.name=names[i]; item.state=i==0?NSOnState:NSOffState; item.locked=i==2;
    item.updated=[NSDate dateWithTimeIntervalSince1970:946728000]; // 2000-01-01 12:00 UTC
    [items addObject:item];
  }
  NSArrayController *controller=[[[NSArrayController alloc] init] autorelease];
  [controller setContent:items];
  Delegate *delegate=[[Delegate new] autorelease];
  delegate->controller=controller; delegate->clickedRow=-1;

  NSTableView *table=[[[NSTableView alloc] initWithFrame:NSZeroRect] autorelease];
  NSTableColumn *state=column(@"state",@"",YES,16), *name=column(@"name",@"Bundle",NO,140),
    *link=column(@"link",@"",NO,16), *updated=column(@"updated",@"Updated",NO,90),
    *summary=column(@"summary",@"Description",NO,140);
  NSButtonCell *check=[[[NSButtonCell alloc] init] autorelease];
  [check setButtonType:NSSwitchButton]; [check setAllowsMixedState:YES]; [check setTitle:@""];
  [state setDataCell:check];
  NSButtonCell *button=[[[NSButtonCell alloc] init] autorelease];
  [button setButtonType:NSMomentaryChangeButton]; [button setBordered:NO]; [button setTitle:@""];
  [button setTarget:delegate]; [button setAction:@selector(openLink:)];
  [link setDataCell:button];
  NSDateFormatter *formatter=[[[NSDateFormatter alloc] init] autorelease];
  [formatter setDateFormat:@"yyyy-MM-dd"];
  NSTextFieldCell *date=[[[NSTextFieldCell alloc] initTextCell:@""] autorelease];
  [date setFormatter:formatter]; [date setAlignment:NSTextAlignmentRight];
  [updated setDataCell:date];
  for (NSTableColumn *each in @[state, name, link, updated, summary]) [table addTableColumn:each];
  [table setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
  [table setDelegate:delegate];
  [table bind:NSContentBinding toObject:controller withKeyPath:@"arrangedObjects" options:nil];
  [state bind:NSValueBinding toObject:controller withKeyPath:@"arrangedObjects.state" options:nil];
  [name bind:NSValueBinding toObject:controller withKeyPath:@"arrangedObjects.name" options:nil];
  [updated bind:NSValueBinding toObject:controller withKeyPath:@"arrangedObjects.updated" options:nil];
  [summary bind:NSValueBinding toObject:controller withKeyPath:@"arrangedObjects.name" options:nil];

  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,500,300)] autorelease];
  [scroll setDocumentView:table]; [scroll setHasVerticalScroller:YES];
  [[window contentView] addSubview:scroll];
  [window makeKeyAndOrderFront:nil]; pump(1);

  GtkWidget *host=GTK_WIDGET(GTK4AdwaitaHostForWindow(window));
  NSArray *lists=widgets(host,GTK_TYPE_COLUMN_VIEW);
  CHECK(lists.count==1, @"the cell-based table is a native column view");
  GtkWidget *list=W(lists[0]);
  CHECK([table valueForKey:@"_nativeTableView"]!=nil, @"the table has a native peer, not an AppKit drawing");

  NSArray *checks=widgets(list,GTK_TYPE_CHECK_BUTTON);
  CHECK(checks.count==3, @"each row's switch cell is a check box");
  CHECK(gtk_check_button_get_active(GTK_CHECK_BUTTON(W(checks[0])))
    && !gtk_check_button_get_active(GTK_CHECK_BUTTON(W(checks[1]))), @"the check boxes show the bound states");
  CHECK(!gtk_widget_get_sensitive(W(checks[2])), @"a cell the delegate disables is insensitive");

  NSMutableArray *texts=[NSMutableArray array];
  for (NSValue *label in widgets(list,GTK_TYPE_LABEL))
    if (gtk_widget_get_visible(W(label))) [texts addObject:[NSString stringWithUTF8String:gtk_label_get_text(GTK_LABEL(W(label)))]];
  for (NSString *each in names) CHECK([texts containsObject:each], @"the text column shows the bound names");
  CHECK([texts containsObject:@"2000-01-01"],
    @"a cell's formatter formats its value");
  for (NSString *each in texts) CHECK(![each hasPrefix:@"<"] && ![each hasPrefix:@"2000-01-01 "], @"no row shows a value's description");

  // A click on a check box edits the bound object through the table.
  gtk_widget_activate(W(checks[1])); pump(.5);
  CHECK([items[1] state]==NSOnState, @"checking a box sets the bound value");
  checks=widgets(list,GTK_TYPE_CHECK_BUTTON);
  gtk_widget_activate(W(checks[0])); pump(.5);
  CHECK([items[0] state]==NSOffState, @"unchecking a box clears the bound value");
  // A row the delegate does not let edit keeps its value and its check box.
  checks=widgets(list,GTK_TYPE_CHECK_BUTTON);
  gtk_widget_set_sensitive(W(checks[2]),TRUE);
  gtk_widget_activate(W(checks[2])); pump(.5);
  checks=widgets(list,GTK_TYPE_CHECK_BUTTON);
  CHECK([items[2] state]==NSOffState && !gtk_check_button_get_active(GTK_CHECK_BUTTON(W(checks[2]))),
    @"a refused edit leaves the value and the check box");
  // The model's changes reach the check boxes.
  [items[1] setState:NSMixedState]; [table reloadData]; pump(.5);
  checks=widgets(list,GTK_TYPE_CHECK_BUTTON);
  CHECK(gtk_check_button_get_inconsistent(GTK_CHECK_BUTTON(W(checks[1]))), @"a mixed state is shown");

  // Button cells are buttons; one without an image does nothing.
  NSMutableArray *buttons=[NSMutableArray array];
  for (NSValue *each in widgets(list,GTK_TYPE_BUTTON))
    if (!GTK_IS_CHECK_BUTTON(W(each)) && !GTK_IS_TOGGLE_BUTTON(W(each))
        && gtk_widget_has_css_class(W(each),"flat") && gtk_widget_get_ancestor(W(each),GTK_TYPE_COLUMN_VIEW)
        && !gtk_widget_has_css_class(W(each),"gnustep-disclosure")) [buttons addObject:each];
  printf("check boxes %lu buttons %lu labels %s\n",(unsigned long)checks.count,(unsigned long)buttons.count,[[texts description] UTF8String]);
  CHECK(buttons.count==3, @"each row's button cell is a button");
  CHECK(gtk_widget_get_sensitive(W(buttons[0])) && !gtk_widget_get_sensitive(W(buttons[1])),
    @"a button cell the delegate disables is insensitive");
  for (NSValue *each in buttons)
    CHECK(gtk_widget_get_height(W(each))<=20 && gtk_widget_get_height(gtk_widget_get_parent(W(each)))<=24,
      @"a button cell fits the row, as AppKit's");
  CHECK(gtk_widget_get_height(gtk_widget_get_parent(W(checks[0])))<=24, @"a check box fits the row");
  gtk_widget_activate(W(buttons[2])); pump(.5);
  CHECK(delegate->clickedRow==2, @"a button cell's action comes from the table with its clicked row");

  // The columns fit the viewport, as AppKit's: the last one takes what the
  // others leave, though GTK pads cells and widens narrow columns.
  GtkWidget *scroller=gtk_widget_get_ancestor(list,GTK_TYPE_SCROLLED_WINDOW);
  GtkAdjustment *horizontal=gtk_scrolled_window_get_hadjustment(GTK_SCROLLED_WINDOW(scroller));
  printf("columns %g in %g\n",gtk_adjustment_get_upper(horizontal),gtk_adjustment_get_page_size(horizontal));
  CHECK(gtk_adjustment_get_upper(horizontal)<=gtk_adjustment_get_page_size(horizontal)+.5,
    @"the table does not scroll horizontally");
  GListModel *columns=gtk_column_view_get_columns(GTK_COLUMN_VIEW(list));
  GtkColumnViewColumn *last=g_list_model_get_item(columns,g_list_model_get_n_items(columns)-1);
  CHECK(gtk_column_view_column_get_expand(last), @"the column AppKit resizes fills the table");
  g_object_unref(last);
  [window setContentSize:NSMakeSize(700,300)]; [scroll setFrameSize:NSMakeSize(700,300)]; pump(1);
  printf("wider: columns %g in %g\n",gtk_adjustment_get_upper(horizontal),gtk_adjustment_get_page_size(horizontal));
  CHECK(gtk_adjustment_get_upper(horizontal)<=gtk_adjustment_get_page_size(horizontal)+.5,
    @"a wider table does not scroll horizontally either");

  printf("cells tests passed\n");
  [window close];
  [pool release];
  return 0;
}
