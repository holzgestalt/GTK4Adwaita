#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#include <adwaita.h>

/* A toolbar with a segmented control between flexible spaces, as TextMate's
   About window, in a window too narrow for it: the segments show whole and
   centred, as a segmented control has no entry in the overflow menu, and
   the window is wide enough for them. No overflow button shows, as no
   button could go in it. Its title is hidden, as the About window's: the
   header doesn't show it, but the window keeps it for window switchers. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Pages : NSObject <NSToolbarDelegate>
{
@public
  NSSegmentedControl *control;
}
@end
@implementation Pages
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)flag
{
  NSToolbarItem *item=[[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
  [item setView:control];
  return item;
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{ return @[NSToolbarFlexibleSpaceItemIdentifier, @"pages"]; }
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{ return @[NSToolbarFlexibleSpaceItemIdentifier, @"pages", NSToolbarFlexibleSpaceItemIdentifier]; }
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

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,300,200)
    styleMask:NSTitledWindowMask|NSClosableWindowMask|NSMiniaturizableWindowMask|NSResizableWindowMask
    backing:NSBackingStoreBuffered defer:NO];
  Pages *pages=[[Pages new] autorelease];
  pages->control=[NSSegmentedControl segmentedControlWithLabels:@[@"About", @"Changes", @"Bundles", @"Registration", @"Legal", @"Contributions"]
    trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:NULL];
  NSToolbar *toolbar=[[[NSToolbar alloc] initWithIdentifier:@"pages"] autorelease];
  [toolbar setDelegate:pages];
  [toolbar setDisplayMode:NSToolbarDisplayModeIconOnly];
  [window setToolbar:toolbar];
  [window setTitle:@"About TextMate"];
  [window setTitleVisibility:NSWindowTitleHidden];
  [window makeKeyAndOrderFront:nil]; pump(1.5);

  GtkWidget *host=GTK_WIDGET(GTK4AdwaitaHostForWindow(window));
  GtkWidget *toplevel=GTK_WIDGET(gtk_widget_get_root(host));
  NSMutableArray *buttons=[NSMutableArray array];
  collect(toplevel, GTK_TYPE_TOGGLE_BUTTON, buttons);
  GtkWidget *last=NULL, *first=NULL;
  for (NSValue *each in buttons) {
    const char *label=gtk_button_get_label([each pointerValue]);
    if (label && !strcmp(label,"Contributions")) last=[each pointerValue];
    if (label && !strcmp(label,"About")) first=[each pointerValue];
  }
  CHECK(first && last, @"the segments are native toggle buttons");
  GtkWidget *scroller=gtk_widget_get_ancestor(last,GTK_TYPE_SCROLLED_WINDOW);
  graphene_rect_t lastBounds, firstBounds;
  CHECK(gtk_widget_compute_bounds(last,scroller,&lastBounds) && gtk_widget_compute_bounds(first,scroller,&firstBounds),
    @"the segments are placed");
  printf("segments %g..%g in %d, window %d\n",firstBounds.origin.x,lastBounds.origin.x+lastBounds.size.width,
    gtk_widget_get_width(scroller),gtk_widget_get_width(toplevel));
  CHECK(firstBounds.origin.x>=0 && lastBounds.origin.x+lastBounds.size.width<=gtk_widget_get_width(scroller)+.5,
    @"every segment shows whole");
  CHECK(fabs(firstBounds.origin.x-(gtk_widget_get_width(scroller)-lastBounds.origin.x-lastBounds.size.width))<=2,
    @"the segments are centred between the spaces");
  CHECK(gtk_widget_get_width(toplevel)>300, @"the window is wide enough for the segments");
  NSMutableArray *menus=[NSMutableArray array];
  collect(toplevel, GTK_TYPE_MENU_BUTTON, menus);
  for (NSValue *each in menus)
    if (!g_strcmp0(gtk_menu_button_get_icon_name([each pointerValue]),"view-more-symbolic"))
      CHECK(!gtk_widget_get_visible([each pointerValue]), @"no overflow button shows without buttons to hold");

  NSMutableArray *headers=[NSMutableArray array];
  collect(toplevel, ADW_TYPE_HEADER_BAR, headers);
  CHECK([headers count]==1, @"the window has a header bar");
  AdwHeaderBar *header=[[headers firstObject] pointerValue];
  CHECK(!adw_header_bar_get_show_title(header), @"the header doesn't show a hidden title");
  CHECK(!g_strcmp0(gtk_window_get_title(GTK_WINDOW(toplevel)),"About TextMate"), @"the window keeps a hidden title");
  [window setTitleVisibility:NSWindowTitleVisible]; pump(.3);
  CHECK(adw_header_bar_get_show_title(header), @"the header shows the title again");
  CHECK(!adw_header_bar_get_title_widget(header), @"a title shows as the header's own");
  [window setTitle:@""]; pump(.3);
  GtkWidget *empty=adw_header_bar_get_title_widget(header);
  CHECK(ADW_IS_WINDOW_TITLE(empty) && !g_strcmp0(adw_window_title_get_title(ADW_WINDOW_TITLE(empty)),""),
    @"an empty title shows empty, not the application's id");
  [window setTitle:@"About TextMate"]; pump(.3);
  CHECK(!adw_header_bar_get_title_widget(header), @"and a title shows again");

  printf("toolbar tests passed\n");
  [window close];
  [pool release];
  return 0;
}
