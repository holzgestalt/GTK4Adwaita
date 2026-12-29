#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* A cell-based table with a data source and editable text columns, as
   TextMate's variables preferences: the table is a native column view whose
   text cells are editable labels. Editing a cell commits its text to the
   data source; the delegate can refuse an edit; editColumn:row:withEvent:
   select: edits the cell natively, also for a row added just before. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Variables : NSObject <NSTableViewDataSource, NSTableViewDelegate>
{
@public
  NSMutableArray *rows;
  NSInteger edits;
}
@end
@implementation Variables
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return rows.count; }
- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{ return rows[row][column.identifier]; }
- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  NSMutableDictionary *entry = [[rows[row] mutableCopy] autorelease];
  entry[column.identifier] = value;
  rows[row] = entry;
  edits++;
}
- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{ return ![rows[row][@"name"] isEqual:@"LOCKED"]; }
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
/* The editable labels of the column view, by their text. */
static GtkEditableLabel *labelWithText(GtkWidget *list, NSString *text)
{
  NSMutableArray *found=[NSMutableArray array];
  collect(list, GTK_TYPE_EDITABLE_LABEL, found);
  for (NSValue *each in found) {
    GtkEditableLabel *label=[each pointerValue];
    if ([text isEqual:[NSString stringWithUTF8String:gtk_editable_get_text(GTK_EDITABLE(label))]]) return label;
  }
  return NULL;
}
static GtkEditableLabel *editingLabel(GtkWidget *list)
{
  NSMutableArray *found=[NSMutableArray array];
  collect(list, GTK_TYPE_EDITABLE_LABEL, found);
  for (NSValue *each in found)
    if (gtk_editable_label_get_editing([each pointerValue])) return [each pointerValue];
  return NULL;
}

static NSTableColumn *column(NSString *identifier, NSString *title, CGFloat width)
{
  NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:identifier] autorelease];
  [[column headerCell] setStringValue:title];
  [column setEditable:YES];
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

  Variables *variables=[[Variables new] autorelease];
  variables->rows=[NSMutableArray arrayWithObjects:
    [NSMutableDictionary dictionaryWithDictionary:@{@"enabled": @YES, @"name": @"PATH", @"value": @"/usr/bin"}],
    [NSMutableDictionary dictionaryWithDictionary:@{@"enabled": @NO, @"name": @"LOCKED", @"value": @"fixed"}], nil];

  NSTableView *table=[[[NSTableView alloc] initWithFrame:NSZeroRect] autorelease];
  NSTableColumn *enabled=column(@"enabled",@"",16), *name=column(@"name",@"Variable Name",140),
    *value=column(@"value",@"Value",200);
  NSButtonCell *check=[[[NSButtonCell alloc] init] autorelease];
  [check setButtonType:NSSwitchButton]; [check setTitle:@""];
  [enabled setDataCell:check];
  for (NSTableColumn *each in @[enabled, name, value]) [table addTableColumn:each];
  [table setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
  [table setDataSource:variables]; [table setDelegate:variables];
  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,500,300)] autorelease];
  [scroll setDocumentView:table]; [scroll setHasVerticalScroller:YES];
  [[window contentView] addSubview:scroll];
  [window makeKeyAndOrderFront:nil]; pump(1);

  NSMutableArray *lists=[NSMutableArray array];
  collect(GTK_WIDGET(GTK4AdwaitaHostForWindow(window)), GTK_TYPE_COLUMN_VIEW, lists);
  CHECK(lists.count==1 && [table valueForKey:@"_nativeTableView"], @"a table with editable text columns is native");
  GtkWidget *list=[lists[0] pointerValue];
  CHECK(labelWithText(list,@"PATH") && labelWithText(list,@"/usr/bin"), @"editable cells show their values");

  // Editing a cell commits its text to the data source.
  GtkEditableLabel *label=labelWithText(list,@"/usr/bin");
  gtk_editable_label_start_editing(label); pump(.2);
  CHECK(gtk_editable_label_get_editing(label), @"an editable cell edits");
  gtk_editable_set_text(GTK_EDITABLE(label),"/opt/bin");
  gtk_editable_label_stop_editing(label,TRUE); pump(.3);
  CHECK([variables->rows[0][@"value"] isEqual:@"/opt/bin"] && variables->edits==1, @"an edit reaches the data source");
  // Cancelling an edit changes nothing.
  label=labelWithText(list,@"PATH");
  gtk_editable_label_start_editing(label);
  gtk_editable_set_text(GTK_EDITABLE(label),"OTHER");
  gtk_editable_label_stop_editing(label,FALSE); pump(.3);
  CHECK([variables->rows[0][@"name"] isEqual:@"PATH"] && variables->edits==1, @"a cancelled edit changes nothing");
  // The delegate can refuse an edit.
  label=labelWithText(list,@"LOCKED");
  gtk_editable_label_start_editing(label); pump(.2);
  CHECK(!gtk_editable_label_get_editing(label), @"a cell the delegate does not let edit does not edit");

  // A row added and edited from code, as TextMate's add button does.
  [variables->rows addObject:[NSMutableDictionary dictionaryWithDictionary:@{@"enabled": @YES, @"name": @"VARIABLE_NAME", @"value": @"variable value"}]];
  [table reloadData];
  [table selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
  [table editColumn:1 row:2 withEvent:nil select:YES]; pump(.5);
  label=editingLabel(list);
  CHECK(label && [@"VARIABLE_NAME" isEqual:[NSString stringWithUTF8String:gtk_editable_get_text(GTK_EDITABLE(label))]],
    @"editColumn:row:withEvent:select: edits the native cell");
  int start=0, end=0;
  gtk_editable_get_selection_bounds(GTK_EDITABLE(label),&start,&end);
  CHECK(start==0 && end==(int)strlen("VARIABLE_NAME"), @"the edited text is selected");
  CHECK([table editedColumn]==-1 || [table editedColumn]==1, @"no field editor of AppKit edits it");
  gtk_editable_set_text(GTK_EDITABLE(label),"HOME");
  gtk_editable_label_stop_editing(label,TRUE); pump(.3);
  CHECK([variables->rows[2][@"name"] isEqual:@"HOME"], @"the new row's edit reaches the data source");

  printf("editing tests passed\n");
  [window close];
  [pool release];
  return 0;
}
