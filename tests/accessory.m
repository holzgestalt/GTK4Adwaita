#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"

/* A title bar accessory, as TextMate's choosers have: a search field, a
   separator and a row of scope buttons above a list. GTK lays it out as one
   native container, at the size GTK's controls need: the buttons are not
   cut off nor overlap, the search field is a GTK entry, and the content
   starts below the accessory. */

#define CHECK(value, message) NSCAssert((value), (message))

static void pump(NSTimeInterval seconds)
{
  NSDate *until=[NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([until timeIntervalSinceNow]>0) {
    NSEvent *event=[NSApp nextEventMatchingMask:NSAnyEventMask
      untilDate:[NSDate dateWithTimeIntervalSinceNow:.005] inMode:NSDefaultRunLoopMode dequeue:YES];
    if (event) [NSApp sendEvent:event];
    [NSApp updateWindows];
  }
}
static void findAll(GtkWidget *widget, BOOL (^match)(GtkWidget *), NSMutableArray *found)
{
  if (match(widget)) [found addObject:[NSValue valueWithPointer:widget]];
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child))
    findAll(child,match,found);
}
static GtkWidget *find(GtkWidget *widget, BOOL (^match)(GtkWidget *))
{
  NSMutableArray *found=[NSMutableArray array];
  findAll(widget,match,found);
  return found.count?[found[0] pointerValue]:NULL;
}
// The part of a widget that is shown: its bounds within those of every
// ancestor that clips.
static graphene_rect_t shown(GtkWidget *widget, GtkWidget *host)
{
  graphene_rect_t rect;
  if (!gtk_widget_compute_bounds(widget,host,&rect)) return GRAPHENE_RECT_INIT(0,0,0,0);
  for (GtkWidget *a=gtk_widget_get_parent(widget);a && a!=host;a=gtk_widget_get_parent(a)) {
    graphene_rect_t clip;
    if (gtk_widget_get_overflow(a)!=GTK_OVERFLOW_HIDDEN && strcmp(G_OBJECT_TYPE_NAME(a),"GTK4Clip")) continue;
    if (!gtk_widget_compute_bounds(a,host,&clip)) continue;
    if (!graphene_rect_intersection(&rect,&clip,&rect)) return GRAPHENE_RECT_INIT(0,0,0,0);
  }
  return rect;
}

@interface Target : NSObject
{
@public
  NSInteger scope;
}
@end
@implementation Target
- (void)scope:(NSButton *)sender { scope=sender.tag; }
@end

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSPanel *window=[[NSPanel alloc] initWithContentRect:NSMakeRect(100,100,360,420)
    styleMask:NSTitledWindowMask|NSClosableWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  Target *target=[[Target new] autorelease]; target->scope=-1;

  NSSearchField *search=[[[NSSearchField alloc] initWithFrame:NSZeroRect] autorelease];
  NSBox *divider=[[[NSBox alloc] initWithFrame:NSZeroRect] autorelease]; divider.boxType=NSBoxSeparator;
  NSStackView *scopes=[[[NSStackView alloc] initWithFrame:NSZeroRect] autorelease];
  scopes.spacing=4;
  NSArray *titles=@[@"Actions",@"Settings",@"Other"];
  for (NSUInteger i=0;i<titles.count;i++) {
    NSButton *button=[[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    button.bezelStyle=NSBezelStyleRecessed; button.buttonType=NSButtonTypePushOnPushOff;
    button.title=titles[i]; button.tag=i; button.target=target; button.action=@selector(scope:);
    button.showsBorderOnlyWhileMouseInside=YES;
    button.state=i==0?NSControlStateValueOn:NSControlStateValueOff;
    [scopes addArrangedSubview:button];
  }
  NSView *accessory=[[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
  NSDictionary *views=@{@"search":search,@"divider":divider,@"scopes":scopes};
  for (NSView *view in views.allValues) { view.translatesAutoresizingMaskIntoConstraints=NO; [accessory addSubview:view]; }
  [accessory addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-(8)-[search]-(8)-|" options:0 metrics:nil views:views]];
  [accessory addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|[divider]|" options:0 metrics:nil views:views]];
  [accessory addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-(8)-[scopes]-(>=8)-|" options:0 metrics:nil views:views]];
  [accessory addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|-(4)-[search]-(8)-[divider(==1)]-(4)-[scopes]-(4)-|" options:0 metrics:nil views:views]];
  accessory.translatesAutoresizingMaskIntoConstraints=NO;
  NSTitlebarAccessoryViewController *controller=[[[NSTitlebarAccessoryViewController alloc] init] autorelease];
  controller.view=accessory;
  [accessory setFrameSize:accessory.fittingSize];
  [window addTitlebarAccessoryViewController:controller];

  NSTextField *label=[NSTextField labelWithString:@"Content"];
  label.translatesAutoresizingMaskIntoConstraints=NO;
  NSView *content=[window contentView];
  [content addSubview:label];
  [label.topAnchor constraintEqualToAnchor:content.topAnchor].active=YES;
  [label.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:8].active=YES;

  [window makeKeyAndOrderFront:nil];
  [window makeFirstResponder:search];
  pump(1.5);

  GtkWidget *host=GTK_WIDGET(GTK4AdwaitaHostForWindow(window));
  GtkWidget *entry=find(host,^BOOL(GtkWidget *w){ return GTK_IS_SEARCH_ENTRY(w); });
  CHECK(entry!=NULL, @"the accessory's search field is a GTK search entry");

  NSMutableArray *buttons=[NSMutableArray array];
  findAll(host,^BOOL(GtkWidget *w){ return GTK_IS_TOGGLE_BUTTON(w) && g_object_get_data(G_OBJECT(w),"appkit-view"); },buttons);
  CHECK(buttons.count==3, @"the scope buttons are GTK toggle buttons");
  CGFloat previousRight=-1;
  graphene_rect_t entryRect=shown(entry,host);
  for (NSValue *value in buttons) {
    GtkWidget *button=[value pointerValue];
    int minimum,natural;
    gtk_widget_measure(button,GTK_ORIENTATION_VERTICAL,-1,&minimum,&natural,NULL,NULL);
    graphene_rect_t rect=shown(button,host);
    printf("button %.0f,%.0f %.0fx%.0f natural height %d\n",rect.origin.x,rect.origin.y,rect.size.width,rect.size.height,natural);
    CHECK(rect.size.height>=natural, @"a scope button is shown at its full height");
    CHECK(rect.size.width>=gtk_widget_get_width(button), @"a scope button is shown at its full width");
    CHECK(rect.origin.x>=previousRight, @"the scope buttons don't overlap");
    CHECK(rect.origin.y>=entryRect.origin.y+entryRect.size.height, @"the scope buttons are below the search field");
    previousRight=rect.origin.x+rect.size.width;
  }

  // The content starts below the accessory.
  GtkWidget *contentLabel=find(host,^BOOL(GtkWidget *w){
    return GTK_IS_LABEL(w) && !g_strcmp0(gtk_label_get_text(GTK_LABEL(w)),"Content");
  });
  CHECK(contentLabel!=NULL, @"the content is native");
  graphene_rect_t labelRect=shown(contentLabel,host);
  graphene_rect_t lastButton=shown([buttons.lastObject pointerValue],host);
  printf("content label at %.0f, buttons end at %.0f\n",labelRect.origin.y,lastButton.origin.y+lastButton.size.height);
  CHECK(labelRect.size.height>0 && labelRect.origin.y>=lastButton.origin.y+lastButton.size.height,
    @"the content starts below the accessory");

  // A click on a scope button reaches its target.
  g_signal_emit_by_name([buttons[1] pointerValue],"clicked"); pump(.5);
  CHECK(target->scope==1, @"a scope button sends its action");

  printf("accessory tests passed\n");
  [pool release];
  return 0;
}
