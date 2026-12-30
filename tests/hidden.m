#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* AppKit lays out hidden views too, and apps read their frames before they
   show them, as a collapsing panel sizing itself to its hidden content. GTK
   allocates no hidden widget, so the views in a container that is hidden
   from the start take the height GTK measures for them at their width. */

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
static GtkWidget *widgetFor(GtkWidget *widget, NSView *view)
{
  if (g_object_get_data(G_OBJECT(widget),"appkit-view")==view) return widget;
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child)) {
    GtkWidget *found=widgetFor(child,view);
    if (found) return found;
  }
  return NULL;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,320,240)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];

  NSTextField *title=[NSTextField labelWithString:@"Details"];
  NSView *panel=[[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
  NSButton *button=[NSButton buttonWithTitle:@"Apply" target:nil action:NULL];
  for (NSView *view in @[title,panel]) { view.translatesAutoresizingMaskIntoConstraints=NO; [content addSubview:view]; }
  button.translatesAutoresizingMaskIntoConstraints=NO; [panel addSubview:button];
  NSDictionary *views=@{@"title":title,@"panel":panel,@"button":button};
  [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-8-[title]-(>=8)-|" options:0 metrics:nil views:views]];
  [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-8-[panel]-8-|" options:0 metrics:nil views:views]];
  [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|-8-[title]-8-[panel]-(>=8)-|" options:0 metrics:nil views:views]];
  [panel addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|[button]-(>=0)-|" options:0 metrics:nil views:views]];
  [panel addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|[button]|" options:0 metrics:nil views:views]];

  // The panel is hidden from the start: GTK never allocates its button.
  [panel setHidden:YES];
  [window makeKeyAndOrderFront:nil]; pump(1.5);
  GtkWidget *host=GTK_WIDGET(GTK4AdwaitaHostForWindow(window));
  GtkWidget *native=widgetFor(host,button);
  CHECK(native!=NULL && !gtk_widget_get_mapped(native), @"the hidden button is a GTK button that isn't shown");
  int natural=0,minimum=0;
  gtk_widget_measure(native,GTK_ORIENTATION_HORIZONTAL,-1,&minimum,NULL,NULL,NULL);
  gtk_widget_measure(native,GTK_ORIENTATION_VERTICAL,MAX(lround(NSWidth(button.frame)),minimum),NULL,&natural,NULL,NULL);
  printf("hidden: button %s, AppKit's height %.0f, GTK measures %d\n",[NSStringFromRect(button.frame) UTF8String],button.intrinsicContentSize.height,natural);
  CHECK(fabs(button.intrinsicContentSize.height-natural)>=1, @"AppKit and GTK size the button differently");
  CHECK(fabs(NSHeight(button.frame)-natural)<1, @"a hidden view has the height GTK measures for its width");

  [panel setHidden:NO]; pump(1);
  printf("shown: button %s, GTK %d\n",[NSStringFromRect(button.frame) UTF8String],gtk_widget_get_height(native));
  CHECK(gtk_widget_get_mapped(native) && fabs(NSHeight(button.frame)-gtk_widget_get_height(native))<1,
    @"shown, it keeps GTK's height");

  printf("hidden view tests passed\n");
  [pool release];
  return 0;
}
