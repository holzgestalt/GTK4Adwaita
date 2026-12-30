#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* A table built in code as TextMate's choosers: no header, one column, and
   a delegate that makes and fills its cell views, with an icon, a title and
   a detail line laid out by constraints, and no data source value. The
   table is a native GTK list: each row shows the delegate's view with its
   own values, its icon at the image's size, and scrolling and selecting
   go through GTK. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Cell : NSTableCellView
@property (retain) NSTextField *detail;
@end
@implementation Cell
- (id)init
{
  if ((self = [super initWithFrame:NSZeroRect])) {
    NSImageView *icon=[[NSImageView new] autorelease];
    NSTextField *title=[NSTextField labelWithString:@""], *detail=[NSTextField labelWithString:@""];
    for (NSView *view in @[icon,title,detail]) {
      view.translatesAutoresizingMaskIntoConstraints=NO; [self addSubview:view];
    }
    [icon setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [icon setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSDictionary *views=@{@"icon":icon,@"title":title,@"detail":detail};
    [self addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-(4)-[icon]-(4)-[title]-(8)-|" options:0 metrics:nil views:views]];
    [self addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:[title]-(2)-[detail]-(5)-|" options:NSLayoutFormatAlignAllLeading metrics:nil views:views]];
    [icon.centerYAnchor constraintEqualToAnchor:self.centerYAnchor].active=YES;
    self.imageView=icon; self.textField=title; self.detail=detail;
  }
  return self;
}
- (void)dealloc { [_detail release]; [super dealloc]; }
// As TextMate's cells, the view fills its fields from its object.
- (void)setObjectValue:(id)value
{
  [super setObjectValue:value];
  self.textField.stringValue=value?[value objectAtIndex:0]:@"";
  self.detail.stringValue=value?[value objectAtIndex:1]:@"";
  NSImage *image=nil;
  if (value) {
    // A 15 point image with a 30 pixel representation, shown at 32 points.
    image=[[[NSImage alloc] initWithSize:NSMakeSize(15,15)] autorelease];
    NSBitmapImageRep *rep=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:30 pixelsHigh:30
      bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
      bytesPerRow:0 bitsPerPixel:0] autorelease];
    memset([rep bitmapData],0xff,[rep bytesPerRow]*30);
    [rep setSize:NSMakeSize(15,15)];
    [image addRepresentation:rep];
    image=[[image copy] autorelease];
    [image setSize:NSMakeSize(32,32)];
  }
  self.imageView.image=image;
}
@end

@interface Delegate : NSObject <NSTableViewDelegate, NSTableViewDataSource>
{
@public
  NSArray *items;
}
@end
@implementation Delegate
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return items.count; }
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  Cell *cell=[table makeViewWithIdentifier:column.identifier owner:self];
  if (!cell) { cell=[[Cell new] autorelease]; cell.identifier=column.identifier; }
  cell.objectValue=items[row];
  return cell;
}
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

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,320,400)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];

  NSMutableArray *items=[NSMutableArray array];
  for (int i=0;i<200;i++) [items addObject:@[[NSString stringWithFormat:@"Item %d",i],[NSString stringWithFormat:@"Bundle %d",i%7]]];
  Delegate *delegate=[[Delegate new] autorelease];
  delegate->items=items;

  NSTableView *table=[[[NSTableView alloc] initWithFrame:NSZeroRect] autorelease];
  NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
  [table addTableColumn:column];
  [table setHeaderView:nil];
  [table setRowHeight:38];
  [table setDelegate:delegate];
  [table setDataSource:delegate];
  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,320,400)] autorelease];
  [scroll setDocumentView:table]; [scroll setHasVerticalScroller:YES];
  [[window contentView] addSubview:scroll];
  [window makeKeyAndOrderFront:nil]; pump(1.5);

  GtkWidget *host=GTK_WIDGET(GTK4AdwaitaHostForWindow(window));
  NSArray *lists=widgets(host,GTK_TYPE_LIST_VIEW);
  CHECK(lists.count==1, @"the table is a native list");
  CHECK([table valueForKey:@"_nativeTableView"]!=nil, @"the table has a native peer, not an AppKit drawing");
  GtkWidget *list=W(lists[0]);

  NSMutableSet *texts=[NSMutableSet set];
  for (NSValue *each in widgets(list,GTK_TYPE_LABEL)) {
    const char *text=gtk_label_get_text(GTK_LABEL(W(each)));
    if (text && *text) [texts addObject:[NSString stringWithUTF8String:text]];
  }
  CHECK([texts containsObject:@"Item 0"] && [texts containsObject:@"Bundle 0"] && [texts containsObject:@"Item 3"],
    @"each row shows the title and detail the delegate's view has");

  NSArray *pictures=widgets(list,GTK_TYPE_PICTURE);
  CHECK(pictures.count>0, @"each row shows its icon");
  GtkWidget *picture=W(pictures[0]);
  GdkPaintable *paintable=gtk_picture_get_paintable(GTK_PICTURE(picture));
  printf("icon %dx%d, paintable %dx%d\n",gtk_widget_get_width(picture),gtk_widget_get_height(picture),
    paintable?gdk_paintable_get_intrinsic_width(paintable):0,paintable?gdk_paintable_get_intrinsic_height(paintable):0);
  CHECK(gtk_widget_get_width(picture)==32 && gtk_widget_get_height(picture)==32, @"an icon is as large as its image");
  CHECK(paintable && gdk_paintable_get_intrinsic_width(paintable)==32,
    @"an icon is drawn at its size, from the representation that fits");

  GtkWidget *scroller=gtk_widget_get_ancestor(list,GTK_TYPE_SCROLLED_WINDOW);
  GtkAdjustment *vertical=gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(scroller));
  CHECK(gtk_adjustment_get_upper(vertical)>=200*38-1, @"the list is as tall as its rows");
  gtk_adjustment_set_value(vertical,1900); pump(.5);
  gtk_adjustment_set_value(vertical,3800); pump(.5);
  CHECK(fabs(gtk_adjustment_get_value(vertical)-3800)<1, @"the list keeps the position GTK scrolled it to");

  [table selectRowIndexes:[NSIndexSet indexSetWithIndex:150] byExtendingSelection:NO];
  [table scrollRowToVisible:150]; pump(.5);
  GtkSelectionModel *selection=gtk_list_view_get_model(GTK_LIST_VIEW(list));
  CHECK(gtk_selection_model_is_selected(selection,150), @"a row AppKit selects is selected in the list");
  double top=gtk_adjustment_get_value(vertical);
  CHECK(150*38>=top-1 && 151*38<=top+gtk_adjustment_get_page_size(vertical)+1, @"the list scrolls to a row AppKit scrolls to");

  printf("delegate rows tests passed\n");
  [window close];
  [pool release];
  return 0;
}
