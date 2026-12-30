#import <AppKit/AppKit.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaControls.h"
#import "GTK4AdwaitaView.h"

/* Rows tied by first baselines, as in TextMate's bundle editor: a label
   and, on its baseline, a text field or a pop-up button, the next row
   below. GTK buttons don't report a baseline: their text is centred, and
   the theme lines up that text with the label's. */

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
  field.translatesAutoresizingMaskIntoConstraints=NO;
  return field;
}

static NSPopUpButton *popUp(NSArray *titles)
{
  NSPopUpButton *button=[[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
  [button addItemsWithTitles:titles];
  button.translatesAutoresizingMaskIntoConstraints=NO;
  return button;
}

static GtkWidget *firstLabel(GtkWidget *widget)
{
  if (GTK_IS_LABEL(widget)) return widget;
  for (GtkWidget *child=gtk_widget_get_first_child(widget); child; child=gtk_widget_get_next_sibling(child))
    if (gtk_widget_get_mapped(child) && gtk_widget_get_height(child)>0) {
      GtkWidget *found=firstLabel(child);
      if (found) return found;
    }
  return NULL;
}

// Where the text of a widget sits, in the window: the baseline of its label,
// or of an entry's text.
static double textBaseline(GtkWidget *widget,GtkWidget *window)
{
  GtkWidget *text=GTK_IS_ENTRY(widget) ? GTK_WIDGET(gtk_editable_get_delegate(GTK_EDITABLE(widget))) : firstLabel(widget);
  CHECK(text, @"the widget shows text");
  graphene_rect_t rect;
  CHECK(gtk_widget_compute_bounds(text,window,&rect), @"the text has bounds");
  int baseline=gtk_widget_get_baseline(text);
  if (baseline<0) {
    // GtkText centres its text.
    PangoLayout *layout=gtk_widget_create_pango_layout(text,"Hg");
    PangoRectangle logical; pango_layout_get_pixel_extents(layout,NULL,&logical);
    double value=rect.origin.y+rect.size.height/2.0-logical.height/2.0+pango_layout_get_baseline(layout)/(double)PANGO_SCALE;
    g_object_unref(layout);
    return value;
  }
  return rect.origin.y+baseline;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool=[NSAutoreleasePool new];
  setvbuf(stdout,NULL,_IOLBF,0);
  [NSApplication sharedApplication];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,340,200)
    styleMask:NSTitledWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
  NSView *content=[window contentView];
  NSView *pane=[[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
  pane.translatesAutoresizingMaskIntoConstraints=NO;
  [content addSubview:pane];

  NSTextField *nameLabel=label(@"Name:");
  NSTextField *name=[NSTextField textFieldWithString:@"Restart"];
  name.translatesAutoresizingMaskIntoConstraints=NO;
  NSTextField *saveLabel=label(@"Save:");
  NSPopUpButton *save=popUp(@[@"Nothing",@"Current File"]);
  NSTextField *formatLabel=label(@"Format:");
  NSPopUpButton *format=popUp(@[@"Text",@"XML"]);
  for (NSView *view in @[nameLabel,name,saveLabel,save,formatLabel,format]) [pane addSubview:view];

  [NSLayoutConstraint activateConstraints:@[
    [pane.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
    [pane.topAnchor constraintEqualToAnchor:content.topAnchor],
    [pane.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
    [pane.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
    [nameLabel.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor constant:20],
    [nameLabel.widthAnchor constraintEqualToConstant:100],
    [saveLabel.leadingAnchor constraintEqualToAnchor:nameLabel.leadingAnchor],
    [saveLabel.trailingAnchor constraintEqualToAnchor:nameLabel.trailingAnchor],
    [name.leadingAnchor constraintEqualToAnchor:nameLabel.trailingAnchor constant:8],
    [name.trailingAnchor constraintEqualToAnchor:pane.trailingAnchor constant:-20],
    [name.topAnchor constraintEqualToAnchor:pane.topAnchor constant:20],
    [name.firstBaselineAnchor constraintEqualToAnchor:nameLabel.firstBaselineAnchor],
    [save.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
    [save.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:8],
    [save.firstBaselineAnchor constraintEqualToAnchor:saveLabel.firstBaselineAnchor],
    // A label in the controls' column, and its pop-up after it, as Format.
    [formatLabel.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
    [format.leadingAnchor constraintEqualToAnchor:formatLabel.trailingAnchor constant:8],
    [format.topAnchor constraintEqualToAnchor:save.bottomAnchor constant:8],
    [format.firstBaselineAnchor constraintEqualToAnchor:formatLabel.firstBaselineAnchor],
  ]];
  [window makeKeyAndOrderFront:nil]; pump(1);

  GTK4AdwaitaWindowDecorationView *host=(id)[content superview];
  GTK4AdwaitaControls *peers=host->_nativeControls;
  GtkWidget *top=host->_host;
  GtkWidget *nativeNameLabel=[peers widgetForView:nameLabel], *nativeName=[peers widgetForView:name];
  GtkWidget *nativeSaveLabel=[peers widgetForView:saveLabel], *nativeSave=[peers widgetForView:save];
  GtkWidget *nativeFormatLabel=[peers widgetForView:formatLabel], *nativeFormat=[peers widgetForView:format];
  CHECK(nativeNameLabel && nativeName && nativeSaveLabel && nativeSave && nativeFormatLabel && nativeFormat,
    @"the views are native");

  struct { const char *row; GtkWidget *label, *control; } rows[]={
    {"name",nativeNameLabel,nativeName},
    {"save",nativeSaveLabel,nativeSave},
    {"format",nativeFormatLabel,nativeFormat},
  };
  for (unsigned i=0;i<sizeof(rows)/sizeof(rows[0]);i++) {
    double labelLine=textBaseline(rows[i].label,top), controlLine=textBaseline(rows[i].control,top);
    printf("%s: label %g control %g\n",rows[i].row,labelLine,controlLine);
    NSCAssert3(fabs(labelLine-controlLine)<=1,
      @"the %s row lines up its baselines (label %g, control %g)",rows[i].row,labelLine,controlLine);
  }
  graphene_rect_t nameRect, saveRect, formatRect;
  CHECK(gtk_widget_compute_bounds(nativeName,top,&nameRect) && gtk_widget_compute_bounds(nativeSave,top,&saveRect)
    && gtk_widget_compute_bounds(nativeFormat,top,&formatRect), @"the controls have bounds");
  CHECK(saveRect.origin.y>=nameRect.origin.y+nameRect.size.height+7
    && formatRect.origin.y>=saveRect.origin.y+saveRect.size.height+7, @"each row lies below the one above");

  puts("baseline tests passed");
  [window close];
  [pool release];
  return 0;
}
