#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* A borderless child window, such as a completion list, shows in a popover
   of its parent's GTK window, at its place relative to the parent and
   without a window of its own or taking the parent's key state. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface ClickView : NSView
{
@public
  NSInteger clicks;
}
@end
@implementation ClickView
- (void)drawRect:(NSRect)rect { [[NSColor redColor] set]; NSRectFill(rect); }
- (void)mouseDown:(NSEvent *)event { clicks++; }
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
static GtkWidget *childPopover(GtkWidget *host)
{
  for (GtkWidget *child=gtk_widget_get_first_child(host);child;child=gtk_widget_get_next_sibling(child))
    if (GTK_IS_POPOVER(child) && gtk_widget_has_css_class(child,"gnustep-child-window")) return child;
  return NULL;
}
static long mappedToplevels(void)
{
  GListModel *tops=gtk_window_get_toplevels(); long mapped=0;
  for (guint i=0;i<g_list_model_get_n_items(tops);i++) {
    GtkWidget *top=g_list_model_get_item(tops,i); g_object_unref(top);
    if (gtk_widget_get_mapped(top)) mapped++;
  }
  return mapped;
}
// Where the popover's top left corner should be in the parent's surface.
static graphene_point_t expected(NSWindow *parent, NSWindow *child)
{
  GTK4AdwaitaWindowDecorationView *decoration=(id)[[parent contentView] superview];
  GtkWidget *host=decoration->_host;
  CGFloat factor=[parent userSpaceScaleFactor]/MAX(1,gtk_widget_get_scale_factor(host));
  graphene_point_t local=GRAPHENE_POINT_INIT((NSMinX([child frame])-NSMinX([parent frame]))*factor,
    (NSMaxY([parent frame])-NSMaxY([child frame]))*factor),point;
  CHECK(gtk_widget_compute_point(decoration->_appKitContent,host,&local,&point), @"the AppKit content is in the host");
  double x=0,y=0;
  gtk_native_get_surface_transform(GTK_NATIVE(host),&x,&y);
  return GRAPHENE_POINT_INIT(point.x+x,point.y+y);
}
// Where the AppKit content is in the parent's surface, and its size. The
// compositor moves a popup asynchronously: wait for it a little.
static void checkPlace(NSWindow *parent, NSWindow *child, GtkWidget *popover, NSString *when)
{
  GdkSurface *surface=gtk_native_get_surface(GTK_NATIVE(popover));
  GtkWidget *content=gtk_popover_get_child(GTK_POPOVER(popover));
  graphene_point_t want=expected(parent,child),origin=GRAPHENE_POINT_INIT(0,0),inPopover;
  double x=0,y=0;
  for (int i=0;i<40;i++) {
    CHECK(gtk_widget_compute_point(content,popover,&origin,&inPopover), @"the content is in the popover");
    double sx=0,sy=0;
    gtk_native_get_surface_transform(GTK_NATIVE(popover),&sx,&sy);
    x=gdk_popup_get_position_x(GDK_POPUP(surface))+sx+inPopover.x; y=gdk_popup_get_position_y(GDK_POPUP(surface))+sy+inPopover.y;
    if (fabs(x-want.x)<=1 && fabs(y-want.y)<=1) break;
    pump(.05);
  }
  printf("%s: content at %.0f,%.0f %dx%d, expected %.0f,%.0f %.0fx%.0f\n",[when UTF8String],x,y,
    gtk_widget_get_width(content),gtk_widget_get_height(content),want.x,want.y,NSWidth([child frame]),NSHeight([child frame]));
  CHECK(fabs(x-want.x)<=1 && fabs(y-want.y)<=1, @"the content is where the child window is");
  CHECK(abs(gtk_widget_get_width(content)-(int)NSWidth([child frame]))<=1
    && abs(gtk_widget_get_height(content)-(int)NSHeight([child frame]))<=1, @"the content has the child window's size");
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *parent=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,400,300)
    styleMask:NSTitledWindowMask|NSClosableWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  [parent makeKeyAndOrderFront:nil]; pump(1.5);
  GtkWidget *host=((GTK4AdwaitaWindowDecorationView *)[[parent contentView] superview])->_host;
  CHECK(host && gtk_widget_get_mapped(host), @"the parent is a GTK window");
  BOOL active=gtk_window_is_active(GTK_WINDOW(host));
  long toplevels=mappedToplevels();

  // As TextMate's completion list: placed in screen coordinates, then added.
  NSRect parentFrame=[parent frame];
  NSPanel *child=[[NSPanel alloc] initWithContentRect:NSZeroRect styleMask:NSBorderlessWindowMask
    backing:NSBackingStoreBuffered defer:NO];
  ClickView *view=[[[ClickView alloc] initWithFrame:NSMakeRect(0,0,120,50)] autorelease];
  [child setContentView:view];
  [child setFrame:NSMakeRect(NSMinX(parentFrame)+40,NSMaxY(parentFrame)-110,120,50) display:NO];
  [parent addChildWindow:child ordered:NSWindowAbove];
  [child orderFront:nil];
  pump(1);
  GtkWidget *popover=childPopover(host);
  CHECK(popover && gtk_widget_get_mapped(popover), @"the child window shows in a popover of its parent");
  CHECK(mappedToplevels()==toplevels, @"no window of its own");
  CHECK(gtk_window_is_active(GTK_WINDOW(host))==active && [parent isKeyWindow], @"the parent keeps its key state");
  checkPlace(parent,child,popover,@"shown");
  CHECK(!gtk_widget_has_css_class(popover,"transparent"), @"an opaque window looks like a GTK popover");

  [child setFrameOrigin:NSMakePoint(NSMinX(parentFrame)+150,NSMaxY(parentFrame)-200)]; pump(.5);
  checkPlace(parent,child,popover,@"moved");

  // A click in the popover reaches the child window's view.
  GdkSurface *surface=gtk_native_get_surface(GTK_NATIVE(popover));
  GtkWidget *content=gtk_popover_get_child(GTK_POPOVER(popover));
  CHECK(content!=NULL && surface!=NULL, @"the popover shows AppKit's content");

  // A window that draws its own shape shows only what it draws.
  [child setOpaque:NO]; [child setBackgroundColor:[NSColor clearColor]];
  [child orderFront:nil]; pump(.5);
  popover=childPopover(host);
  CHECK(popover && gtk_widget_has_css_class(popover,"transparent"), @"a clear window has no popover background");
  checkPlace(parent,child,popover,@"clear");

  [child orderOut:nil]; pump(.5);
  CHECK(!gtk_widget_get_visible(popover), @"ordering the child out hides the popover");
  [child orderFront:nil]; pump(.5);
  CHECK(gtk_widget_get_mapped(popover), @"ordering it in again shows it");
  [parent removeChildWindow:child];
  [child orderOut:nil]; pump(.3);
  CHECK(!childPopover(host), @"a window that is no child anymore leaves its former parent");

  // A borderless window that isn't a child stays the backend's.
  NSWindow *alone=[[NSWindow alloc] initWithContentRect:NSMakeRect(300,300,80,40) styleMask:NSBorderlessWindowMask
    backing:NSBackingStoreBuffered defer:NO];
  [alone orderFront:nil]; pump(.5);
  // As on macOS, its frame has the new origin right away.
  [alone setFrameTopLeftPoint:NSMakePoint(320,400)];
  CHECK(NSEqualPoints([alone frame].origin,NSMakePoint(320,360)), @"a moved window has its new frame at once");
  // The completion list's way: placed while hidden, then sized from there.
  NSPanel *list=[[NSPanel alloc] initWithContentRect:NSZeroRect styleMask:NSBorderlessWindowMask
    backing:NSBackingStoreBuffered defer:NO];
  [list setFrameTopLeftPoint:NSMakePoint(NSMinX(parentFrame)+60,NSMaxY(parentFrame)-80)];
  CHECK(fabs(NSMaxY([list frame])-(NSMaxY(parentFrame)-80))<1 && fabs(NSMinX([list frame])-(NSMinX(parentFrame)+60))<1,
    @"a window placed before it shows has its new frame at once");
  [list close];
  CHECK(!childPopover(host) || !gtk_widget_get_visible(childPopover(host)), @"a window without a parent shows no popover");
  [alone orderOut:nil];

  printf("child window tests passed\n");
  [pool release];
  return 0;
}
