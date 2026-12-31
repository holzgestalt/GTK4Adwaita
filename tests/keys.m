#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaCustomView.h"

/* Keys typed in a view the application draws, as TextMate's text view: it
   hands key events to its input context, which sends back the commands the
   keys stand for. Backspace and Delete arrive as AppKit sends them, so they
   delete. */

#define CHECK(value, message) NSCAssert((value), (message))

/* As TextMate's text view, it adopts NSTextInputClient in a class
   extension, which clang leaves out for the GNUstep runtime. */
@interface KeyView : NSView
{
@public
  NSMutableArray *commands;
  NSMutableString *typed;
  NSUInteger keyDowns, flagChanges, lastFlags, currentMismatches;
}
@end
@interface KeyView () <NSTextInputClient>
@end
@implementation KeyView
- (id)initWithFrame:(NSRect)frame
{
  if ((self=[super initWithFrame:frame])) { commands=[NSMutableArray new]; typed=[NSMutableString new]; }
  return self;
}
- (void)dealloc { [commands release]; [typed release]; [super dealloc]; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)rect { [[NSColor whiteColor] set]; NSRectFill(rect); }
- (void)keyDown:(NSEvent *)event
{
  keyDowns++;
  if ([NSApp currentEvent]!=event) currentMismatches++;
  [[self inputContext] handleEvent:event];
}
- (void)flagsChanged:(NSEvent *)event { flagChanges++; lastFlags=[event modifierFlags]; }
- (void)doCommandBySelector:(SEL)selector { [commands addObject:NSStringFromSelector(selector)]; }
- (void)insertText:(id)string replacementRange:(NSRange)range { [typed appendString:[string description]]; }
- (void)insertText:(id)string { [self insertText:string replacementRange:NSMakeRange(NSNotFound,0)]; }
- (void)setMarkedText:(id)string selectedRange:(NSRange)selected replacementRange:(NSRange)range {}
- (void)unmarkText {}
- (NSRange)selectedRange { return NSMakeRange(0,0); }
- (NSRange)markedRange { return NSMakeRange(NSNotFound,0); }
- (BOOL)hasMarkedText { return NO; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual { return nil; }
- (NSArray *)validAttributesForMarkedText { return @[]; }
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual { return NSZeroRect; }
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return 0; }
@end

@interface MenuTarget : NSObject
{
@public
  NSUInteger news;
}
@end
@implementation MenuTarget
- (void)newDocument:(id)sender { news++; }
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

static GtkEventController *keyController(GtkWidget *widget)
{
  GListModel *controllers=gtk_widget_observe_controllers(widget);
  GtkEventController *found=NULL;
  for (guint i=0;i<g_list_model_get_n_items(controllers) && !found;i++) {
    GtkEventController *controller=g_list_model_get_item(controllers,i);
    if (GTK_IS_EVENT_CONTROLLER_KEY(controller)) found=controller;
    g_object_unref(controller);
  }
  g_object_unref(controllers);
  return found;
}

static void pressWith(GtkWidget *widget, guint keyval, GdkModifierType state)
{
  GtkEventController *keys=keyController(widget);
  gboolean handled=FALSE;
  g_signal_emit_by_name(keys,"key-pressed",keyval,(guint)0,state,&handled);
  g_signal_emit_by_name(keys,"key-released",keyval,(guint)0,state);
  pump(.2);
}
static void press(GtkWidget *widget, guint keyval) { pressWith(widget, keyval, 0); }

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  MenuTarget *target=[[MenuTarget new] autorelease];
  NSMenu *mainMenu=[[[NSMenu alloc] initWithTitle:@"Main"] autorelease];
  NSMenu *fileMenu=[[[NSMenu alloc] initWithTitle:@"File"] autorelease];
  NSMenuItem *newItem=[fileMenu addItemWithTitle:@"New" action:@selector(newDocument:) keyEquivalent:@"n"];
  [newItem setTarget:target];
  [[mainMenu addItemWithTitle:@"File" action:NULL keyEquivalent:@""] setSubmenu:fileMenu];
  [NSApp setMainMenu:mainMenu];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,400,200)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];
  KeyView *text=[[[KeyView alloc] initWithFrame:NSMakeRect(10,50,380,140)] autorelease];
  [content addSubview:text];
  [content addSubview:[NSButton buttonWithTitle:@"OK" target:nil action:NULL]];
  [window makeKeyAndOrderFront:nil]; pump(1);
  [window makeFirstResponder:text];

  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GtkWidget *widget=[host->_nativeControls widgetForView:text];
  CHECK(widget && GTK4AdwaitaIsCustomView(widget) && keyController(widget), @"the text view is drawn by AppKit and takes keys");
  gtk_widget_grab_focus(widget);
  pump(.3);

  press(widget, GDK_KEY_BackSpace);
  printf("Backspace: %s\n", [[text->commands description] UTF8String]);
  CHECK([text->commands isEqual:@[@"deleteBackward:"]], @"Backspace deletes backward");
  [text->commands removeAllObjects];

  press(widget, GDK_KEY_Delete);
  printf("Delete: %s\n", [[text->commands description] UTF8String]);
  CHECK([text->commands isEqual:@[@"deleteForward:"]], @"Delete deletes forward");
  [text->commands removeAllObjects];

  // Keys GDK has no character for type AppKit's function keys.
  [text->commands removeAllObjects];
  press(widget, GDK_KEY_Tab);
  pump(.2);
  CHECK([text->commands isEqual:@[@"insertTab:"]] && [window firstResponder]==text,
    @"Tab in a view that takes text is AppKit's: it inserts a tab");
  [text->commands removeAllObjects];
  pressWith(widget, GDK_KEY_ISO_Left_Tab, GDK_SHIFT_MASK);
  pump(.2);
  CHECK([text->commands isEqual:@[@"insertBacktab:"]] && [window firstResponder]==text,
    @"Shift-Tab inserts a back tab");
  [text->commands removeAllObjects];
  press(widget, GDK_KEY_Home);
  press(widget, GDK_KEY_Page_Down);
  printf("Home, Page Down: %s\n", [[text->commands description] UTF8String]);
  NSArray *expected=@[@"moveToBeginningOfParagraph:", @"scrollPageDown:"];
  CHECK([text->commands isEqual:expected],
    @"Home and Page Down send their commands");

  // Shift alone changes the modifier flags, as in AppKit: it is no key.
  NSUInteger before=text->keyDowns;
  [text->commands removeAllObjects];
  GtkEventController *keys=keyController(widget);
  gboolean handled=FALSE;
  g_signal_emit_by_name(keys,"key-pressed",(guint)GDK_KEY_Shift_L,(guint)50,(GdkModifierType)0,&handled);
  pump(.2);
  CHECK(text->flagChanges==1 && (text->lastFlags & NSShiftKeyMask), @"pressing Shift sets the Shift flag");
  g_signal_emit_by_name(keys,"key-released",(guint)GDK_KEY_Shift_L,(guint)50,(GdkModifierType)GDK_SHIFT_MASK);
  pump(.2);
  CHECK(text->flagChanges==2 && !(text->lastFlags & NSShiftKeyMask), @"releasing it clears it");
  CHECK(text->keyDowns==before && text->commands.count==0, @"Shift alone types no key");

  // Ctrl is the Command key: Ctrl+N is the menu's Command-N.
  g_signal_emit_by_name(keys,"key-pressed",(guint)GDK_KEY_Control_L,(guint)37,(GdkModifierType)0,&handled);
  pump(.2);
  CHECK(text->flagChanges==3 && (text->lastFlags & NSCommandKeyMask) && !(text->lastFlags & NSControlKeyMask),
    @"pressing Ctrl sets the Command flag");
  pressWith(widget, GDK_KEY_n, GDK_CONTROL_MASK);
  printf("Ctrl+N: %lu new, typed '%s'\n", (unsigned long)target->news, [text->typed UTF8String]);
  CHECK(target->news==1, @"Ctrl+N runs the menu item for Command-N");
  CHECK(![text->typed length], @"and types nothing");
  g_signal_emit_by_name(keys,"key-released",(guint)GDK_KEY_Control_L,(guint)37,(GdkModifierType)GDK_CONTROL_MASK);
  pump(.2);

  // A Command key a native widget leaves goes to the menu as well.
  GListModel *hostControllers=gtk_widget_observe_controllers(GTK_WIDGET(gtk_widget_get_root(widget)));
  GtkEventController *bubbling=NULL;
  for (guint i=0;i<g_list_model_get_n_items(hostControllers);i++) {
    GtkEventController *controller=g_list_model_get_item(hostControllers,i);
    if (GTK_IS_EVENT_CONTROLLER_KEY(controller) && gtk_event_controller_get_propagation_phase(controller)==GTK_PHASE_BUBBLE) bubbling=controller;
    g_object_unref(controller);
  }
  g_object_unref(hostControllers);
  CHECK(bubbling, @"the window takes the keys its widgets leave");
  handled=FALSE;
  g_signal_emit_by_name(bubbling,"key-pressed",(guint)GDK_KEY_n,(guint)57,(GdkModifierType)GDK_CONTROL_MASK,&handled);
  CHECK(handled && target->news==2, @"Ctrl+N a native widget leaves runs the menu item");
  handled=FALSE;
  g_signal_emit_by_name(bubbling,"key-pressed",(guint)GDK_KEY_q,(guint)24,(GdkModifierType)GDK_CONTROL_MASK,&handled);
  CHECK(!handled, @"a Command key no menu item has is left to GTK");
  handled=FALSE;
  g_signal_emit_by_name(bubbling,"key-pressed",(guint)GDK_KEY_n,(guint)57,(GdkModifierType)0,&handled);
  CHECK(!handled && target->news==2, @"a key without Ctrl is left to GTK");

  CHECK(text->keyDowns>0 && text->currentMismatches==0, @"a view handles the event that is NSApp's current event");

  printf("key tests passed\n");
  [pool release];
  return 0;
}
