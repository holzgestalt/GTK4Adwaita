#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaView.h"
#import "GTK4AdwaitaCustomView.h"

/* Views as in TextMate's preference panes. A subclass of a pop-up button
   that keeps its drawing and tracking is a native pop-up, as the
   encoding pop-up of the Files pane. A wrapping label of several paragraphs
   that constraints pin to its frame, as in the Terminal pane, wraps at its
   width and keeps its height, instead of growing to a word per line. */

#define CHECK(value, message) NSCAssert((value), (message))

@interface EncodingPopUp : NSPopUpButton
@property (nonatomic) NSString *encoding;
@end
@implementation EncodingPopUp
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

static void pin(NSView *view, NSView *superview, NSRect frame)
{
  [view setTranslatesAutoresizingMaskIntoConstraints:NO];
  [superview addSubview:view];
  [superview addConstraints:@[
    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual
      toItem:superview attribute:NSLayoutAttributeLeft multiplier:1 constant:NSMinX(frame)],
    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual
      toItem:superview attribute:NSLayoutAttributeTop multiplier:1 constant:NSHeight([superview frame])-NSMaxY(frame)],
    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual
      toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:NSWidth(frame)],
    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual
      toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:NSHeight(frame)],
  ]];
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,622,300)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];

  EncodingPopUp *encoding=[[[EncodingPopUp alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
  [encoding addItemsWithTitles:@[@"Unicode – UTF-8", @"Western – ISO Latin 1"]];
  pin(encoding,content,NSMakeRect(214,250,168,24));

  NSTextField *label=[NSTextField wrappingLabelWithString:
    @"To use TextMate as editor for subversion, git, and similar you need to install the mate shell "
     "command and add a line like the following to ~/.bashrc:\n\n\texport EDITOR=\"$HOME/bin/mate -w\"\n\n"
     "For more information use the help button down in the corner."];
  pin(label,content,NSMakeRect(18,20,587,84));
  [window makeKeyAndOrderFront:nil]; pump(1);

  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GTK4AdwaitaControls *peers=host->_nativeControls;
  GtkWidget *nativeEncoding=[peers widgetForView:encoding], *nativeLabel=[peers widgetForView:label];
  CHECK(nativeEncoding && nativeLabel, @"the views are native");
  printf("encoding %s label %dx%d window %g\n",G_OBJECT_TYPE_NAME(nativeEncoding),
    gtk_widget_get_width(nativeLabel),gtk_widget_get_height(nativeLabel),NSHeight([window frame]));
  CHECK(!GTK4AdwaitaIsCustomView(nativeEncoding), @"a pop-up button subclass is a native pop-up");
  CHECK(GTK_IS_LABEL(nativeLabel) && gtk_widget_get_height(nativeLabel)<=84+20,
    @"a pinned wrapping label wraps at its width and keeps about its height");
  CHECK(gtk_widget_get_width(nativeLabel)>=586, @"the label keeps its width");
  CHECK(NSHeight([window frame])<500, @"the window keeps about its size");

  printf("panes tests passed\n");
  [window close];
  [pool release];
  return 0;
}
