#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTabBar.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#include <adwaita.h>

/* A GSTabBar shows as an AdwTabBar. Closing a tab asks the delegate outside
   GTK's signal, so that it can ask to save the document in a sheet, whose
   modal loop GTK must serve, as TextMate does for an edited tab. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface Closer : NSObject <GSTabBarDelegate>
{
@public
  NSUInteger asked, askedInsideGLib;
}
@end
@implementation Closer
- (BOOL)tabBar:(GSTabBar *)bar shouldCloseItem:(GSTabBarItem *)item
{
  asked++;
  if (g_main_depth()>0) askedInsideGLib++;
  return YES;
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

static GtkWidget *findTabBar(GtkWidget *widget)
{
  if (ADW_IS_TAB_BAR(widget)) return widget;
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child)) {
    GtkWidget *found=findTabBar(child);
    if (found) return found;
  }
  return NULL;
}

// Closes the second tab from GLib's dispatch, as its close button does.
static gboolean closeSecondTab(gpointer data)
{
  AdwTabView *tabs=data;
  adw_tab_view_close_page(tabs,adw_tab_view_get_nth_page(tabs,1));
  return G_SOURCE_REMOVE;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,500,200)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];
  GSTabBar *bar=[[[GSTabBar alloc] initWithFrame:NSMakeRect(0,160,500,40)] autorelease];
  Closer *closer=[[Closer new] autorelease];
  for (NSString *title in @[@"one.txt", @"two.txt", @"three.txt"])
    [bar addItem:[GSTabBarItem itemWithTitle:title]];
  [bar setDelegate:closer];
  [content addSubview:bar];
  [window makeKeyAndOrderFront:nil]; pump(1);

  GtkWidget *tabBar=findTabBar(GTK_WIDGET(GTK4AdwaitaHostForWindow(window)));
  CHECK(tabBar, @"the bar shows as an AdwTabBar");
  AdwTabView *tabs=adw_tab_bar_get_view(ADW_TAB_BAR(tabBar));
  CHECK(tabs && adw_tab_view_get_n_pages(tabs)==3, @"with a tab for each item");

  g_idle_add(closeSecondTab,tabs);
  pump(.5);
  CHECK(closer->asked==1, @"closing a tab asks the delegate");
  CHECK(closer->askedInsideGLib==0, @"outside GTK's signal, so that it can run a modal loop");
  CHECK([bar numberOfItems]==2 && [[[bar itemAtIndex:1] title] isEqual:@"three.txt"], @"the item is closed");
  CHECK(adw_tab_view_get_n_pages(tabs)==2, @"and its tab goes");

  printf("tab bar tests passed\n");
  [window close];
  [pool release];
  return 0;
}
