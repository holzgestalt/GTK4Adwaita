#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* Clicks in the rows of a native list reach AppKit, as TextMate's Go to
   File close buttons need: the views a row shows are the delegate's, not
   in the table or the window. A button GTK shows sends its action; a button
   that draws itself or tracks the mouse itself, which AppKit draws, and an
   island get the click at their size; and all find their row with
   -rowForView:. */

#define CHECK(value, message) NSCAssert((value), (message))

// A button that draws itself, as TextMate's rollover close button.
@interface DrawnButton : NSButton
@end
@implementation DrawnButton
- (void)drawRect:(NSRect)rect { [[NSColor redColor] set]; NSRectFill([self bounds]); }
@end

// A button that tracks the mouse itself, as TextMate's rollover close
// button: AppKit draws it, at the size of its image.
@interface RolloverButton : NSButton
@end
@implementation RolloverButton
- (void)mouseDown:(NSEvent *)event { [super mouseDown:event]; }
@end

@interface Delegate : NSObject <NSTableViewDelegate, NSTableViewDataSource>
{
@public
  NSTableView *table;
  NSInteger openedRow, closedRow, menuRow, rolloverRow;
}
@end
@implementation Delegate
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return 20; }
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  NSTableCellView *cell=[tableView makeViewWithIdentifier:column.identifier owner:self];
  if (!cell) {
    cell=[[[NSTableCellView alloc] initWithFrame:NSZeroRect] autorelease];
    cell.identifier=column.identifier;
    NSTextField *title=[NSTextField labelWithString:@""];
    NSButton *open=[NSButton buttonWithTitle:@"Open" target:self action:@selector(open:)];
    DrawnButton *close=[[[DrawnButton alloc] initWithFrame:NSZeroRect] autorelease];
    close.target=self; close.action=@selector(close:);
    // A button with a context menu is an island: AppKit draws it and takes
    // its clicks.
    NSButton *more=[NSButton buttonWithTitle:@"More" target:self action:@selector(more:)];
    more.menu=[[[NSMenu alloc] initWithTitle:@""] autorelease];
    RolloverButton *rollover=[[[RolloverButton alloc] initWithFrame:NSZeroRect] autorelease];
    rollover.buttonType=NSButtonTypeMomentaryChange; rollover.bordered=NO; rollover.title=@"";
    NSImage *image=[[[NSImage alloc] initWithSize:NSMakeSize(16,16)] autorelease];
    [image lockFocus]; [[NSColor blackColor] set]; NSRectFill(NSMakeRect(4,4,8,8)); [image unlockFocus];
    rollover.image=image; rollover.imagePosition=NSImageOnly;
    rollover.target=self; rollover.action=@selector(rollover:);
    for (NSView *view in @[title,open,close,more,rollover]) { view.translatesAutoresizingMaskIntoConstraints=NO; [cell addSubview:view]; }
    NSDictionary *views=@{@"title":title,@"open":open,@"close":close,@"more":more,@"rollover":rollover};
    [cell addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-(4)-[title]-(>=8)-[more]-(8)-[open]-(8)-[close(16)]-(4)-[rollover(==16)]-(4)-|"
      options:NSLayoutFormatAlignAllCenterY metrics:nil views:views]];
    [close.heightAnchor constraintEqualToConstant:16].active=YES;
    [title.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor].active=YES;
    cell.textField=title;
  }
  cell.textField.stringValue=[NSString stringWithFormat:@"Item %ld",(long)row];
  return cell;
}
- (void)open:(id)sender { openedRow=[table rowForView:sender]; }
- (void)close:(id)sender { closedRow=[table rowForView:sender]; }
- (void)more:(id)sender { menuRow=[table rowForView:sender]; }
- (void)rollover:(id)sender { rolloverRow=[table rowForView:sender]; }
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
static GtkWidget *find(GtkWidget *widget, BOOL (^match)(GtkWidget *))
{
  if (match(widget)) return widget;
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child)) {
    GtkWidget *found=find(child,match);
    if (found) return found;
  }
  return NULL;
}
// The row widget showing a title.
static GtkWidget *rowShowing(GtkWidget *list, NSString *title)
{
  GtkWidget *label=find(list,^BOOL(GtkWidget *w){
    return GTK_IS_LABEL(w) && [title isEqualToString:[NSString stringWithUTF8String:gtk_label_get_text(GTK_LABEL(w))]];
  });
  GtkWidget *row=label;
  while (row && gtk_widget_get_parent(row)!=list) row=gtk_widget_get_parent(row);
  return row;
}

// An AppKit-drawn widget's state, as GTK4AdwaitaCustomView.m declares it.
@interface NSObject (GTK4CustomDrawing)
- (void)mouse:(NSEventType)type x:(double)x y:(double)y controller:(GtkEventController *)controller;
@end
typedef struct { GtkWidget parent; id drawing; } AppKitWidget;

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,320,400)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  Delegate *delegate=[[Delegate new] autorelease];
  delegate->openedRow=delegate->closedRow=delegate->menuRow=delegate->rolloverRow=-2;
  NSTableView *table=[[[NSTableView alloc] initWithFrame:NSZeroRect] autorelease];
  delegate->table=table;
  [table addTableColumn:[[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease]];
  [table setHeaderView:nil];
  [table setRowHeight:30];
  [table setDelegate:delegate];
  [table setDataSource:delegate];
  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,320,400)] autorelease];
  [scroll setDocumentView:table]; [scroll setHasVerticalScroller:YES];
  [[window contentView] addSubview:scroll];
  [window makeKeyAndOrderFront:nil]; pump(1.5);

  GtkWidget *host=GTK_WIDGET(GTK4AdwaitaHostForWindow(window));
  GtkWidget *list=find(host,^BOOL(GtkWidget *w){ return GTK_IS_LIST_VIEW(w); });
  CHECK(list!=NULL, @"the table is a native list");

  GtkWidget *row=rowShowing(list,@"Item 3");
  CHECK(row!=NULL, @"the list shows row 3");
  GtkWidget *open=find(row,^BOOL(GtkWidget *w){ return GTK_IS_BUTTON(w) && g_object_get_data(G_OBJECT(w),"appkit-view"); });
  CHECK(open!=NULL, @"a plain button is a GTK button");
  g_signal_emit_by_name(open,"clicked"); pump(.5);
  printf("open: row %ld\n",(long)delegate->openedRow);
  CHECK(delegate->openedRow==3, @"a GTK button's action finds its row");

  row=rowShowing(list,@"Item 5");
  GtkWidget *drawn=find(row,^BOOL(GtkWidget *w){ return !strcmp(G_OBJECT_TYPE_NAME(w),"GSAppKitWidget"); });
  CHECK(drawn!=NULL, @"a button that draws itself is drawn by AppKit");
  id drawing=((AppKitWidget *)drawn)->drawing;
  GtkEventController *controller=NULL;
  GListModel *controllers=gtk_widget_observe_controllers(drawn);
  for (guint i=0;i<g_list_model_get_n_items(controllers) && !controller;i++) {
    GtkEventController *each=g_list_model_get_item(controllers,i); g_object_unref(each);
    if (GTK_IS_GESTURE_CLICK(each)) controller=each;
  }
  g_object_unref(controllers);
  int width=gtk_widget_get_width(drawn), height=gtk_widget_get_height(drawn);
  printf("drawn button %dx%d\n",width,height);
  [drawing mouse:NSLeftMouseDown x:width/2. y:height/2. controller:controller];
  [drawing mouse:NSLeftMouseUp x:width/2. y:height/2. controller:controller];
  pump(.5);
  printf("close: row %ld\n",(long)delegate->closedRow);
  CHECK(delegate->closedRow==5, @"a click on an AppKit-drawn button reaches it, and its action finds its row");

  // An island's click, at the middle of the island.
  row=rowShowing(list,@"Item 7");
  __block int islands=0;
  GtkWidget *island=find(row,^BOOL(GtkWidget *w){
    if (strcmp(G_OBJECT_TYPE_NAME(w),"GSAppKitWidget")) return NO;
    id view=(id)g_object_get_data(G_OBJECT(w),"appkit-view");
    islands++;
    return [view isKindOfClass:[NSButton class]] && [[view title] isEqual:@"More"];
  });
  printf("AppKit widgets searched %d, island %p\n",islands,island);
  CHECK(island!=NULL, @"a button with a menu is an island");
  drawing=((AppKitWidget *)island)->drawing;
  width=gtk_widget_get_width(island); height=gtk_widget_get_height(island);
  [drawing mouse:NSLeftMouseDown x:width/2. y:height/2. controller:controller];
  [drawing mouse:NSLeftMouseUp x:width/2. y:height/2. controller:controller];
  pump(.5);
  printf("more: row %ld\n",(long)delegate->menuRow);
  CHECK(delegate->menuRow==7, @"a click on an island in a row reaches its view, and its action finds its row");

  row=rowShowing(list,@"Item 8");
  GtkWidget *rollover=find(row,^BOOL(GtkWidget *w){
    return !strcmp(G_OBJECT_TYPE_NAME(w),"GSAppKitWidget")
      && [(id)g_object_get_data(G_OBJECT(w),"appkit-view") isKindOfClass:[RolloverButton class]];
  });
  CHECK(rollover!=NULL, @"a button that tracks the mouse itself is drawn by AppKit");
  printf("rollover %dx%d\n",gtk_widget_get_width(rollover),gtk_widget_get_height(rollover));
  CHECK(gtk_widget_get_width(rollover)==16 && gtk_widget_get_height(rollover)==16, @"an AppKit-drawn button in a row is as large as its image");
  drawing=((AppKitWidget *)rollover)->drawing;
  [drawing mouse:NSLeftMouseDown x:8 y:8 controller:controller];
  [drawing mouse:NSLeftMouseUp x:8 y:8 controller:controller];
  pump(.5);
  CHECK(delegate->rolloverRow==8, @"a click on it reaches it");

  printf("row clicks tests passed\n");
  [window close];
  [pool release];
  return 0;
}
