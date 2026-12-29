#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaView.h"

/* A list between two bars, as in TextMate's file browser: constraints stack
   a header, a divider, a scroll view, a divider and a button bar, and the
   bars are stack views. The scroll view takes the height the window has to
   spare; the bars keep their natural heights, and a separator in
   a bar is a line, whatever frame AppKit gave it. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Bar : NSStackView
@end
@implementation Bar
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

static NSBox *separator(void)
{
  NSBox *box=[[[NSBox alloc] initWithFrame:NSMakeRect(0,0,10,1)] autorelease];
  [box setBoxType:NSBoxSeparator];
  return box;
}

static Bar *bar(NSArray *views)
{
  Bar *stack=[[[Bar alloc] initWithFrame:NSZeroRect] autorelease];
  for (NSView *view in views) [stack addArrangedSubview:view];
  [stack setOrientation:NSUserInterfaceLayoutOrientationHorizontal];
  [stack setAlignment:NSLayoutAttributeCenterY];
  [stack setDistribution:NSStackViewDistributionFill];
  [stack setSpacing:4];
  [stack setEdgeInsets:NSEdgeInsetsMake(2,4,2,4)];
  return stack;
}

static NSButton *button(NSString *title)
{
  NSButton *button=[[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
  [button setTitle:title];
  return button;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,300,500)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];

  NSPopUpButton *folder=[[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES] autorelease];
  [folder addItemWithTitle:@"proj"];
  [folder setContentHuggingPriority:50 forOrientation:NSLayoutConstraintOrientationHorizontal];
  // A separator that AppKit gave a wide frame is still a line.
  NSBox *headerSeparator=separator();
  [headerSeparator setFrame:NSMakeRect(0,0,120,28)];
  Bar *header=bar(@[folder, headerSeparator, button(@"<"), button(@">")]);
  NSView *spacer=[[NSView new] autorelease];
  [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
  Bar *actions=bar(@[button(@"+"), separator(), spacer, button(@"R"), button(@"S")]);

  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSZeroRect] autorelease];
  NSOutlineView *outline=[[[NSOutlineView alloc] initWithFrame:NSZeroRect] autorelease];
  NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
  [outline addTableColumn:column]; [outline setOutlineTableColumn:column]; [outline setHeaderView:nil];
  [scroll setDocumentView:outline]; [scroll setHasVerticalScroller:YES];

  NSDictionary *views=@{@"header":header, @"headerDivider":separator(), @"files":scroll,
    @"actionsDivider":separator(), @"actions":actions};
  for (NSView *view in [views allValues]) {
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [content addSubview:view];
  }
  [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|[files(==header,==headerDivider,==actionsDivider,==actions)]|"
    options:0 metrics:nil views:views]];
  [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|[header][headerDivider(==1)][files][actionsDivider(==1)][actions]|"
    options:NSLayoutFormatAlignAllLeading metrics:nil views:views]];
  [window makeKeyAndOrderFront:nil]; pump(1);

  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GTK4AdwaitaControls *peers=host->_nativeControls;
  GtkWidget *nativeHeader=[peers widgetForView:header], *nativeActions=[peers widgetForView:actions];
  GtkWidget *nativeFiles=[peers widgetForView:scroll];
  CHECK(nativeHeader && nativeActions && nativeFiles, @"the bars and the list are native");
  int headerHeight=gtk_widget_get_height(nativeHeader), actionsHeight=gtk_widget_get_height(nativeActions);
  int filesHeight=gtk_widget_get_height(nativeFiles);
  printf("header %d files %d actions %d\n",headerHeight,filesHeight,actionsHeight);
  CHECK(actionsHeight<80, @"the button bar keeps its natural height");
  CHECK(headerHeight<80, @"the header keeps its natural height");
  CHECK(filesHeight>300, @"the list takes the height to spare");
  int separatorWidth=gtk_widget_get_width([peers widgetForView:headerSeparator]);
  int folderWidth=gtk_widget_get_width([peers widgetForView:folder]);
  printf("separator %d folder %d\n",separatorWidth,folderWidth);
  CHECK(separatorWidth<=2, @"a separator in a stack view is a line");
  CHECK(folderWidth>150, @"the view that hugs least takes the bar's spare width");

  printf("bars tests passed\n");
  [window close];
  [pool release];
  return 0;
}
