#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* An outline view whose delegate makes standard cell views in code, an
   image and a text field, as TextMate's file browser does: the native rows
   show each cell's text and image, not the item's description. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Files : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
{
@public
  NSArray *names;
  NSImage *icon;
}
@end
@implementation Files
- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(id)item { return item ? 0 : names.count; }
- (id)outlineView:(NSOutlineView *)view child:(NSInteger)index ofItem:(id)item { return names[index]; }
- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(id)item { return NO; }
- (id)outlineView:(NSOutlineView *)view objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{ return [NSURL fileURLWithPath:[@"/tmp" stringByAppendingPathComponent:item]]; }
- (NSView *)outlineView:(NSOutlineView *)view viewForTableColumn:(NSTableColumn *)column item:(id)item
{
  NSTableCellView *cell=[[[NSTableCellView alloc] initWithFrame:NSMakeRect(0,0,200,18)] autorelease];
  NSImageView *image=[[[NSImageView alloc] initWithFrame:NSMakeRect(0,1,16,16)] autorelease];
  NSTextField *text=[[[NSTextField alloc] initWithFrame:NSMakeRect(20,0,180,18)] autorelease];
  [text setBezeled:NO]; [text setEditable:NO]; [text setDrawsBackground:NO];
  [text setStringValue:item];
  [image setImage:icon];
  [cell addSubview:image]; [cell addSubview:text];
  [cell setImageView:image]; [cell setTextField:text];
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

// A column view in the theme's own column mode, as for TextMate's file
// browser, whose single column has no prototype views.
static GtkWidget *findListView(GtkWidget *widget)
{
  if (GTK_IS_LIST_VIEW(widget) || GTK_IS_COLUMN_VIEW(widget)) return widget;
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child)) {
    GtkWidget *found=findListView(child);
    if (found) return found;
  }
  return NULL;
}

static void collect(GtkWidget *widget, NSMutableArray *labels, int *images)
{
  if (GTK_IS_LABEL(widget) && gtk_widget_get_visible(widget))
    [labels addObject:[NSString stringWithUTF8String:gtk_label_get_text(GTK_LABEL(widget))]];
  if (GTK_IS_IMAGE(widget) && gtk_widget_get_visible(widget) && gtk_image_get_paintable(GTK_IMAGE(widget)))
    (*images)++;
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child))
    collect(child, labels, images);
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,300,300)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  Files *files=[[Files new] autorelease];
  // The rows come after the list is shown, as in TextMate's file browser.
  files->names=@[];
  files->icon=[[[NSImage alloc] initWithSize:NSMakeSize(16,16)] autorelease];
  [files->icon lockFocus]; [[NSColor blueColor] set]; NSRectFill(NSMakeRect(0,0,16,16)); [files->icon unlockFocus];

  NSOutlineView *outline=[[[NSOutlineView alloc] initWithFrame:NSMakeRect(0,0,300,300)] autorelease];
  NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
  [column setEditable:NO];
  [outline addTableColumn:column]; [outline setOutlineTableColumn:column];
  [outline setHeaderView:nil];
  [outline setDataSource:files]; [outline setDelegate:files];
  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,300,300)] autorelease];
  [scroll setDocumentView:outline]; [scroll setHasVerticalScroller:YES];
  [[window contentView] addSubview:scroll];
  [outline reloadData];
  [window makeKeyAndOrderFront:nil]; pump(1);
  files->names=@[@"docs", @"Makefile", @"notes.txt"];
  [outline reloadData]; pump(1);

  GtkWidget *list=findListView(GTK_WIDGET(GTK4AdwaitaHostForWindow(window)));

  CHECK(list, @"the outline shows as a GTK list");
  NSMutableArray *labels=[NSMutableArray array]; int images=0;
  collect(list, labels, &images);
  for (NSString *name in files->names)
    CHECK([labels containsObject:name], @"a row shows its cell view's text");
  for (NSString *label in labels)
    CHECK(![label hasPrefix:@"file:"], @"no row shows its item's description");
  CHECK(images==3, @"each row shows its cell view's image");
  // Without a header view the rows start at the top.
  GtkWidget *rows=gtk_widget_get_last_child(list), *firstRow=gtk_widget_get_first_child(rows);
  graphene_point_t top;
  CHECK(firstRow && gtk_widget_compute_point(firstRow,list,&GRAPHENE_POINT_INIT(0,0),&top), @"the first row is placed");
  printf("first row at %g, %dx%d\n",top.y,gtk_widget_get_width(firstRow),gtk_widget_get_height(firstRow));
  CHECK(top.y<8, @"no header row above the first row");
  CHECK(gtk_widget_get_height(firstRow)>10 && gtk_widget_get_width(firstRow)>100, @"the rows keep their size");
  // The columns still follow the rows: a longer name widens the column.
  files->names=@[@"docs", @"Makefile", @"notes.txt", @"a much longer file name than the others"];
  [outline reloadData]; pump(1);
  firstRow=gtk_widget_get_first_child(gtk_widget_get_last_child(list));
  printf("after reload %dx%d\n",gtk_widget_get_width(firstRow),gtk_widget_get_height(firstRow));
  CHECK(gtk_widget_get_height(firstRow)>10 && gtk_widget_get_width(firstRow)>100, @"reloaded rows keep their size");

  printf("outline tests passed\n");
  [window close];
  [pool release];
  return 0;
}
