#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* An NSBrowser with a passive delegate, as TextMate's bundle editor: it
   shows as GTK lists, one a loaded column. Its rows have the cells' titles
   and images, a branch an arrow, a dimmed title the dim style. A click on
   a row goes through AppKit: the browser loads the next column and sends
   its action. A selection made in code shows in the lists, scrolled to.
   A column is as wide as its titles. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Bundles : NSObject
{
@public
  NSArray *names;
  NSInteger actions;
}
@end
@implementation Bundles
- (NSInteger)browser:(NSBrowser *)browser numberOfRowsInColumn:(NSInteger)column
{
  return column == 0 ? [names count] : 3;
}
- (void)browser:(NSBrowser *)browser willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column
{
  if (column == 0) {
    NSColor *color = row == 0 ? [NSColor tertiaryLabelColor] : [NSColor controlTextColor];
    [cell setAttributedStringValue:[[[NSAttributedString alloc] initWithString:names[row]
      attributes:@{NSForegroundColorAttributeName: color}] autorelease]];
    [cell setLeaf:NO];
  } else {
    [cell setStringValue:[NSString stringWithFormat:@"%@ %ld",
      [[browser selectedCellInColumn:0] stringValue], (long)row]];
    [cell setLeaf:YES];
  }
  [cell setLoaded:YES];
}
- (void)selected:(id)sender { actions++; }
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

static NSArray *lists(GtkWidget *toplevel)
{
  NSMutableArray *found=[NSMutableArray array];
  collect(toplevel, GTK_TYPE_LIST_BOX, found);
  return found;
}

static GtkWidget *rowLabel(GtkListBoxRow *row)
{
  NSMutableArray *labels=[NSMutableArray array];
  collect(GTK_WIDGET(row), GTK_TYPE_LABEL, labels);
  return [labels count] ? [[labels firstObject] pointerValue] : NULL;
}

static BOOL hasArrow(GtkListBoxRow *row)
{
  NSMutableArray *images=[NSMutableArray array];
  collect(GTK_WIDGET(row), GTK_TYPE_IMAGE, images);
  for (NSValue *each in images)
    if (!g_strcmp0(gtk_image_get_icon_name([each pointerValue]),"go-next-symbolic")) return YES;
  return NO;
}

/* What a click on a row does: the list's gestures see the press before
   the list selects the row, and the release after. */
static void click(GtkListBox *list, GtkListBoxRow *row)
{
  GListModel *controllers=gtk_widget_observe_controllers(GTK_WIDGET(list));
  NSMutableArray *gestures=[NSMutableArray array];
  for (guint i=0;i<g_list_model_get_n_items(controllers);i++) {
    GtkEventController *controller=g_list_model_get_item(controllers,i);
    if (GTK_IS_GESTURE_CLICK(controller) && gtk_event_controller_get_propagation_phase(controller)==GTK_PHASE_CAPTURE)
      [gestures addObject:[NSValue valueWithPointer:controller]];
    g_object_unref(controller);
  }
  g_object_unref(controllers);
  for (NSValue *each in gestures) g_signal_emit_by_name([each pointerValue],"pressed",1,10.0,10.0);
  gtk_list_box_select_row(list,row);
  for (NSValue *each in gestures) g_signal_emit_by_name([each pointerValue],"released",1,10.0,10.0);
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,600,300)
    styleMask:NSTitledWindowMask|NSClosableWindowMask|NSResizableWindowMask
    backing:NSBackingStoreBuffered defer:NO];
  Bundles *bundles=[[Bundles new] autorelease];
  bundles->names=@[@"Apache", @"C", @"CSS"];
  NSBrowser *browser=[[[NSBrowser alloc] initWithFrame:[[window contentView] bounds]] autorelease];
  [browser setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable];
  [browser setTitled:NO];
  [browser setDefaultColumnWidth:180];
  [browser setDelegate:(id)bundles];
  [browser setTarget:bundles];
  [browser setAction:@selector(selected:)];
  [[window contentView] addSubview:browser];
  [browser loadColumnZero];
  [window makeKeyAndOrderFront:nil]; pump(1.5);

  GtkWidget *toplevel=GTK_WIDGET(gtk_widget_get_root(GTK_WIDGET(GTK4AdwaitaHostForWindow(window))));
  NSArray *found=lists(toplevel);
  CHECK([found count]==1, @"the browser's loaded column is a GTK list");
  GtkListBox *first=[found[0] pointerValue];
  GtkListBoxRow *apache=gtk_list_box_get_row_at_index(first,0), *css=gtk_list_box_get_row_at_index(first,2);
  CHECK(css && !gtk_list_box_get_row_at_index(first,3), @"the list has a row for each cell");
  CHECK(!strcmp(gtk_label_get_text(GTK_LABEL(rowLabel(css))),"CSS"), @"a row shows its cell's title");
  CHECK(hasArrow(css), @"a branch has an arrow");
  CHECK(gtk_widget_is_sensitive(GTK_WIDGET(css)), @"the rows take clicks without a selection");
  CHECK(gtk_widget_has_css_class(rowLabel(apache),"dim-label") && !gtk_widget_has_css_class(rowLabel(css),"dim-label"),
    @"a title in a tertiary colour is dimmed");

  gtk_list_box_select_row(first, gtk_list_box_get_row_at_index(first,1)); pump(.5);
  CHECK([browser selectedRowInColumn:0]==-1 && bundles->actions==0,
    @"a row the list selects itself, as on getting the focus, is no click");
  CHECK(!gtk_list_box_get_selected_row(first), @"and the list shows the browser's selection again");
  click(first, css); pump(.5);
  CHECK([browser selectedRowInColumn:0]==2, @"selecting a row selects the browser's cell");
  CHECK(bundles->actions==1, @"and sends the browser's action");
  found=lists(toplevel);
  CHECK([browser lastColumn]==1 && [found count]==2, @"the browser loads the next column, which shows");
  GtkListBoxRow *item=gtk_list_box_get_row_at_index([found[1] pointerValue],1);
  CHECK(item && !strcmp(gtk_label_get_text(GTK_LABEL(rowLabel(item))),"CSS 1") && !hasArrow(item),
    @"the next column shows its leaves");

  [browser selectRow:1 inColumn:0]; pump(.5);
  found=lists(toplevel);
  CHECK(gtk_list_box_row_get_index(gtk_list_box_get_selected_row([found[0] pointerValue]))==1,
    @"a selection made in code shows");
  item=gtk_list_box_get_row_at_index([found[1] pointerValue],0);
  CHECK([found count]==2 && !strcmp(gtk_label_get_text(GTK_LABEL(rowLabel(item))),"C 0"),
    @"and the column it loads");
  CHECK(bundles->actions==1, @"a selection made in code sends no action");

  [browser loadColumnZero]; pump(.5);
  CHECK([lists(toplevel) count]==1, @"columns the browser drops go");

  NSMutableArray *many=[NSMutableArray arrayWithObject:@"A Bundle With A Name Much Longer Than The Column"];
  for (int i=1;i<40;i++) [many addObject:[NSString stringWithFormat:@"Bundle %d",i]];
  bundles->names=many;
  [browser loadColumnZero];
  [browser selectRow:35 inColumn:0]; pump(.8);
  GtkListBox *column=[lists(toplevel)[0] pointerValue];
  GtkListBoxRow *selected=gtk_list_box_get_selected_row(column);
  GtkWidget *scroller=gtk_widget_get_ancestor(GTK_WIDGET(column),GTK_TYPE_SCROLLED_WINDOW);
  graphene_rect_t bounds;
  CHECK(selected && gtk_list_box_row_get_index(selected)==35, @"a row far down is selected");
  CHECK(gtk_widget_compute_bounds(GTK_WIDGET(selected),scroller,&bounds)
    && bounds.origin.y>=0 && bounds.origin.y+bounds.size.height<=gtk_widget_get_height(scroller)+.5,
    @"the list scrolls to the selected row");
  CHECK(bounds.size.height<=30, @"rows are compact");
  GtkWidget *longest=rowLabel(gtk_list_box_get_row_at_index(column,0));
  int natural=0;
  gtk_widget_measure(longest,GTK_ORIENTATION_HORIZONTAL,-1,NULL,&natural,NULL,NULL);
  CHECK(gtk_widget_get_width(longest)>=natural, @"a column is as wide as its titles");

  printf("browser tests passed\n");
  [window close];
  [pool release];
  return 0;
}
