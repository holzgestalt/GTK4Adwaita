#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaView.h"

/* A grid view, as in TextMate's preference panes: labels on the trailing
   side of a column of fixed width, controls beside them on their
   baselines, separators across merged rows, and text fields and pop-up
   buttons of equal widths. The grid is a GtkGrid that lays them out. */

#define CHECK(value, message) NSCAssert((value), (message))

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

static NSTextField *label(NSString *text)
{
  NSTextField *field=[NSTextField labelWithString:text];
  [field setAlignment:NSTextAlignmentRight];
  return field;
}

static NSButton *checkBox(NSString *title)
{
  return [NSButton checkboxWithTitle:title target:nil action:NULL];
}

static NSPopUpButton *popUp(NSArray *titles)
{
  NSPopUpButton *button=[[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
  [button addItemsWithTitles:titles];
  return button;
}

static graphene_rect_t bounds(GtkWidget *widget,GtkWidget *relative)
{
  graphene_rect_t rect;
  CHECK(gtk_widget_compute_bounds(widget,relative,&rect),@"the widget has bounds");
  return rect;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,622,300)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];

  NSTextField *locationLabel=label(@"File browser location:");
  NSPopUpButton *location=popUp(@[@"georg", @"Desktop"]);
  NSButton *foldersOnTop=checkBox(@"Folders on top");
  NSTextField *excludeLabel=label(@"Exclude files matching:");
  NSTextField *exclude=[NSTextField textFieldWithString:@"{*.o}"];
  NSTextField *include=[NSTextField textFieldWithString:@"{*,.tm_properties,.htaccess,a,much,longer,pattern}"];
  NSTextField *outputLabel=label(@"Show command output:");
  NSPopUpButton *output=popUp(@[@"Below text view", @"New window"]);
  NSGridView *grid=[NSGridView gridViewWithViews:@[
    @[ locationLabel, location ],
    @[ [NSGridCell emptyContentView], foldersOnTop ],
    @[ ],
    @[ excludeLabel, exclude ],
    @[ label(@"Include files matching:"), include ],
    @[ ],
    @[ outputLabel, output ],
  ]];
  [output.widthAnchor constraintEqualToAnchor:location.widthAnchor].active=YES;
  [exclude.widthAnchor constraintEqualToConstant:360].active=YES;
  [include.widthAnchor constraintEqualToAnchor:exclude.widthAnchor].active=YES;

  grid.rowAlignment=NSGridRowAlignmentFirstBaseline;
  grid.rowSpacing=8;
  [grid rowAtIndex:0].topPadding=20;
  [grid rowAtIndex:grid.numberOfRows-1].bottomPadding=20;
  [grid columnAtIndex:0].xPlacement=NSGridCellPlacementTrailing;
  [grid columnAtIndex:0].leadingPadding=8;
  [grid columnAtIndex:0].width=200;
  [grid columnAtIndex:1].trailingPadding=8;
  [grid columnAtIndex:1].width=400;
  for (NSUInteger row=0;row<grid.numberOfRows;row++)
    [grid cellAtColumnIndex:0 rowIndex:row].yPlacement=NSGridCellPlacementNone;
  NSMutableArray *separators=[NSMutableArray array];
  for (NSNumber *index in @[@2, @5]) {
    NSUInteger row=index.unsignedIntegerValue;
    NSBox *separator=[[[NSBox alloc] initWithFrame:NSZeroRect] autorelease];
    separator.boxType=NSBoxSeparator;
    [separators addObject:separator];
    [grid mergeCellsInHorizontalRange:NSMakeRange(0,2) verticalRange:NSMakeRange(row,1)];
    [grid cellAtColumnIndex:0 rowIndex:row].contentView=separator;
    [grid cellAtColumnIndex:0 rowIndex:row].xPlacement=NSGridCellPlacementFill;
    [grid cellAtColumnIndex:0 rowIndex:row].yPlacement=NSGridCellPlacementCenter;
    [grid rowAtIndex:row].topPadding=12;
    [grid rowAtIndex:row].bottomPadding=12;
    [grid rowAtIndex:row].rowAlignment=NSGridRowAlignmentNone;
  }

  NSSize fitting=grid.fittingSize;
  printf("fitting %g x %g\n",fitting.width,fitting.height);
  CHECK(fitting.width==622, @"the grid's fitting width is its columns'");
  grid.translatesAutoresizingMaskIntoConstraints=NO;
  [content addSubview:grid];
  [NSLayoutConstraint activateConstraints:@[
    [grid.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
    [grid.topAnchor constraintEqualToAnchor:content.topAnchor],
    [grid.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
    [grid.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
  ]];
  [window setContentSize:fitting];
  [window makeKeyAndOrderFront:nil]; pump(1);

  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GTK4AdwaitaControls *peers=host->_nativeControls;
  GtkWidget *nativeGrid=[peers widgetForView:grid];
  CHECK(nativeGrid && GTK_IS_GRID(nativeGrid), @"the grid is a GtkGrid");
  GtkWidget *nativeLocationLabel=[peers widgetForView:locationLabel];
  GtkWidget *nativeLocation=[peers widgetForView:location];
  GtkWidget *nativeFolders=[peers widgetForView:foldersOnTop];
  GtkWidget *nativeExclude=[peers widgetForView:exclude], *nativeInclude=[peers widgetForView:include];
  GtkWidget *nativeOutput=[peers widgetForView:output];
  GtkWidget *nativeSeparator=[peers widgetForView:separators[0]];
  CHECK(nativeLocationLabel && nativeLocation && nativeFolders && nativeExclude && nativeInclude
    && nativeOutput && nativeSeparator, @"the grid's views are native");
  CHECK(gtk_widget_get_parent(nativeLocation)==nativeGrid, @"the grid holds its views");

  graphene_rect_t labelRect=bounds(nativeLocationLabel,nativeGrid), locationRect=bounds(nativeLocation,nativeGrid);
  graphene_rect_t foldersRect=bounds(nativeFolders,nativeGrid), separatorRect=bounds(nativeSeparator,nativeGrid);
  graphene_rect_t excludeRect=bounds(nativeExclude,nativeGrid), includeRect=bounds(nativeInclude,nativeGrid);
  graphene_rect_t outputRect=bounds(nativeOutput,nativeGrid);
  int gridWidth=gtk_widget_get_width(nativeGrid);
  printf("grid %d label %g+%g location %g folders %g separator %g+%g exclude %g include %g location %g output %g\n",
    gridWidth,labelRect.origin.x,labelRect.size.width,locationRect.origin.x,foldersRect.origin.x,
    separatorRect.origin.x,separatorRect.size.width,excludeRect.size.width,includeRect.size.width,
    locationRect.size.width,outputRect.size.width);
  CHECK(fabs(labelRect.origin.x+labelRect.size.width-208)<=1, @"a label ends at its column's trailing edge");
  CHECK(locationRect.origin.x>=208 && fabs(locationRect.origin.x-foldersRect.origin.x)<=1,
    @"the controls line up in the second column");
  CHECK(separatorRect.origin.x<=9 && separatorRect.size.width>=gridWidth-17 && separatorRect.size.height<=2,
    @"a separator spans its merged row");
  CHECK(fabs(excludeRect.size.width-360)<=1 && fabs(includeRect.size.width-360)<=1,
    @"text fields of equal widths share the width that is set");
  CHECK(fabs(outputRect.size.width-locationRect.size.width)<=1, @"pop-up buttons of equal widths share one");
  int labelBaseline=gtk_widget_get_baseline(nativeLocationLabel), locationBaseline=gtk_widget_get_baseline(nativeLocation);
  printf("baselines %g %g\n",labelRect.origin.y+labelBaseline,locationRect.origin.y+locationBaseline);
  CHECK(labelBaseline>=0 && locationBaseline>=0
    && fabs(labelRect.origin.y+labelBaseline-locationRect.origin.y-locationBaseline)<=1,
    @"a row lines up its baselines");
  CHECK(labelRect.origin.y>=20, @"the first row lies below its top padding");

  printf("grid tests passed\n");
  [window close];
  [pool release];
  return 0;
}
