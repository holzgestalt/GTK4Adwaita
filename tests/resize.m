#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaView.h"

/* Views that a window's growth moves and resizes through their autoresizing
   masks, in the panes of a split view and outside one, are where AppKit puts
   them after the window grows in both directions. */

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
// The view's frame in the window's content view, from its top left corner.
static NSRect appKitRect(NSView *view)
{
  NSView *content=[[view window] contentView];
  NSRect rect=[view convertRect:[view bounds] toView:content];
  if(![content isFlipped]) rect.origin.y=NSHeight([content bounds])-NSMaxY(rect);
  return rect;
}
static int failures;
static void compare(GTK4AdwaitaControls *peers, NSView *view, NSView *reference, const char *name)
{
  GtkWidget *widget=[peers widgetForView:view], *within=[peers widgetForView:reference];
  CHECK(widget && within, @"the views are native");
  graphene_rect_t rect;
  CHECK(gtk_widget_compute_bounds(widget,within,&rect), @"native widget has bounds");
  NSRect expected=appKitRect(view), origin=appKitRect(reference);
  expected.origin.x-=NSMinX(origin); expected.origin.y-=NSMinY(origin);
  BOOL same=fabs(rect.origin.x-NSMinX(expected))<=2 && fabs(rect.origin.y-NSMinY(expected))<=2
    && fabs(rect.size.width-NSWidth(expected))<=2 && fabs(rect.size.height-NSHeight(expected))<=2;
  printf("%-14s %s GTK %.0f,%.0f %.0fx%.0f AppKit %.0f,%.0f %.0fx%.0f\n",name,same?"ok  ":"FAIL",
    rect.origin.x,rect.origin.y,rect.size.width,rect.size.height,
    NSMinX(expected),NSMinY(expected),NSWidth(expected),NSHeight(expected));
  if(!same) failures++;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,600,400)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];

  // Outside a split view: a field along the top and a button at the bottom right.
  NSTextField *top=[[[NSTextField alloc] initWithFrame:NSMakeRect(10,366,580,24)] autorelease];
  [top setAutoresizingMask:NSViewWidthSizable|NSViewMinYMargin];
  [content addSubview:top];

  // As in Glyphs' font window: an outer split view with an inspector, whose
  // main pane holds, in a plain container, the split view of the sidebar
  // and the font view.
  NSSplitView *outer=[[[NSSplitView alloc] initWithFrame:NSMakeRect(0,0,600,356)] autorelease];
  [outer setVertical:YES];
  [outer setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable];
  NSView *main=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,480,356)] autorelease];
  NSView *inspector=[[[NSView alloc] initWithFrame:NSMakeRect(481,0,119,356)] autorelease];
  [outer addSubview:main]; [outer addSubview:inspector];
  [content addSubview:outer];
  NSTextField *note=[[[NSTextField alloc] initWithFrame:NSMakeRect(5,322,109,24)] autorelease];
  [note setAutoresizingMask:NSViewWidthSizable|NSViewMinYMargin];
  [inspector addSubview:note];
  NSView *holder=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,480,356)] autorelease];
  [holder setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable];
  [main addSubview:holder];
  NSSplitView *split=[[[NSSplitView alloc] initWithFrame:NSMakeRect(0,0,480,356)] autorelease];
  [split setVertical:YES];
  [split setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable];
  NSView *left=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,200,356)] autorelease];
  NSView *right=[[[NSView alloc] initWithFrame:NSMakeRect(201,0,279,356)] autorelease];
  [split addSubview:left]; [split addSubview:right];
  [holder addSubview:split];

  // In the panes: a search field at the top of the left one; in the right
  // one a field that fills it and a bar with a button along its bottom.
  NSSearchField *search=[[[NSSearchField alloc] initWithFrame:NSMakeRect(10,322,180,24)] autorelease];
  [search setAutoresizingMask:NSViewWidthSizable|NSViewMinYMargin];
  [left addSubview:search];
  NSTextField *body=[[[NSTextField alloc] initWithFrame:NSMakeRect(10,40,259,306)] autorelease];
  [body setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable];
  [right addSubview:body];
  NSButton *button=[[[NSButton alloc] initWithFrame:NSMakeRect(179,8,90,24)] autorelease];
  [button setTitle:@"Button"];
  [button setAutoresizingMask:NSViewMinXMargin|NSViewMaxYMargin];
  [right addSubview:button];

  [window makeKeyAndOrderFront:nil]; pump(1);
  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GTK4AdwaitaControls *peers=host->_nativeControls;

  printf("at 600x400\n");
  compare(peers,search,outer,"search"); compare(peers,body,outer,"body"); compare(peers,button,outer,"button"); compare(peers,note,outer,"note");
  CHECK(failures==0, @"the first layout matches AppKit");

  NSRect frame=[window frame];
  frame.size.width+=200; frame.size.height+=150; frame.origin.y-=150;
  [window setFrame:frame display:YES]; pump(1);
  printf("grown by 200x150\n");
  compare(peers,search,outer,"search"); compare(peers,body,outer,"body"); compare(peers,button,outer,"button"); compare(peers,note,outer,"note");
  CHECK(failures==0, @"after growing, the panes' views are where AppKit put them");

  frame.size.width-=120; frame.size.height-=100; frame.origin.y+=100;
  [window setFrame:frame display:YES]; pump(1);
  printf("shrunk by 120x100\n");
  compare(peers,search,outer,"search"); compare(peers,body,outer,"body"); compare(peers,button,outer,"button"); compare(peers,note,outer,"note");
  CHECK(failures==0, @"after shrinking, the panes' views are where AppKit put them");

  printf("resize tests passed\n");
  [pool release];
  return 0;
}
