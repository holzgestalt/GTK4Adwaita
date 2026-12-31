#import "GTK4AdwaitaCustomView.h"
#import <GNUstepGUI/GSNativeView.h>
#import <GNUstepGUI/GSWindowDecorationView.h>
#include <objc/runtime.h>
#import "GTK4AdwaitaGuard.h"

@interface GTK4CustomDrawing : NSObject <GSNativeEventSource>
{
@public
  NSView *source;
  GtkWidget *widget;
  CGFloat scale;
  NSRect dirty;
  NSBitmapImageRep *bitmap;
  NSRect bitmapViewport;
  NSGraphicsContext *context;
  GdkTexture *texture;
  GtkIMContext *input;
  guint button;
  int clicks;
  double startX, startY;
  BOOL dispatching;
  NSMutableArray *pendingEvents;
  BOOL windowContent;
  // An island: a view the scene can't show natively, drawn by AppKit with its
  // subviews, whose input goes through AppKit's event queue as the window
  // content's does, so that AppKit hit-tests it.
  BOOL island;
  // The view of an island a mouse down hit, which gets the drags and the up.
  NSView *tracked;
  NSSize preferredSize;
  NSSize minimumSize;
  NSSize lastPlacement;
  CGFloat baseline;
}
- (void)snapshot:(GtkSnapshot *)snapshot;
- (BOOL)queuesEvents;
- (void)deliver:(NSArray *)request;
- (void)mouse:(NSEventType)type x:(double)x y:(double)y controller:(GtkEventController *)controller;
- (void)key:(guint)keyval code:(guint)code state:(GdkModifierType)state up:(BOOL)up;
@end

typedef struct { GtkWidget parent; GTK4CustomDrawing *drawing; } GSAppKitWidget;
typedef struct { GtkWidgetClass parent; } GSAppKitWidgetClass;
G_DEFINE_TYPE(GSAppKitWidget, gs_appkit_widget, GTK_TYPE_WIDGET)
static void customMeasure(GtkWidget *widget, GtkOrientation orientation, int forSize,
  int *minimum, int *natural, int *minimumBaseline, int *naturalBaseline)
{
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  CGFloat value=orientation==GTK_ORIENTATION_HORIZONTAL?drawing->preferredSize.width:drawing->preferredSize.height;
  CGFloat lower=orientation==GTK_ORIENTATION_HORIZONTAL?drawing->minimumSize.width:drawing->minimumSize.height;
  *minimum=MAX(0,ceil(lower*drawing->scale-.001));
  *natural=MAX(*minimum,lround(value*drawing->scale));
  if (minimumBaseline) *minimumBaseline=-1;
  if (naturalBaseline) *naturalBaseline=-1;
  if (orientation==GTK_ORIENTATION_VERTICAL && drawing->baseline>0) {
    int baseline=lround(drawing->baseline*drawing->scale);
    if (baseline<=*natural) {
      if (naturalBaseline) *naturalBaseline=baseline;
      if (minimumBaseline) *minimumBaseline=MIN(baseline,*minimum);
    }
  }
}
GTK4_GUARDED_MEASURE(customMeasure)
// GTK4_ADWAITA_SHOW_ISLANDS=1 outlines every island in yellow, to show where
// AppKit draws inside the GTK scene and how large each island is. A control
// that draws itself, as a subclass that overrides its drawing or tracking,
// is outlined too: AppKit draws it in place of a native widget.
static BOOL outlineIslands(void)
{
  static int outline=-1;
  if (outline<0) outline=g_getenv("GTK4_ADWAITA_SHOW_ISLANDS") && strcmp(g_getenv("GTK4_ADWAITA_SHOW_ISLANDS"),"0");
  return outline;
}
BOOL GTK4AdwaitaOutlineStacks(void)
{
  static int outline=-1;
  if (outline<0) outline=g_getenv("GTK4_ADWAITA_SHOW_STACKS") && strcmp(g_getenv("GTK4_ADWAITA_SHOW_STACKS"),"0");
  return outline;
}
void GTK4AdwaitaOutlineStackWidget(GtkWidget *widget)
{
  static GdkDisplay *styled;
  GdkDisplay *display=gtk_widget_get_display(widget);
  if (!GTK4AdwaitaOutlineStacks()) return;
  if (display && display!=styled) {
    GtkCssProvider *provider=gtk_css_provider_new();
    // Inside the box, so a neighbor drawn later does not cover it. The box's
    // margins hold the stack view's edge insets: the line is inside them.
    gtk_css_provider_load_from_string(provider,
      ".appkit-stack-outline { outline: 1px solid rgb(0,180,0); outline-offset: -1px; }");
    gtk_style_context_add_provider_for_display(display,GTK_STYLE_PROVIDER(provider),
      GTK_STYLE_PROVIDER_PRIORITY_APPLICATION+1);
    g_object_unref(provider);
    styled=display;
  }
  gtk_widget_add_css_class(widget,"appkit-stack-outline");
}
/* The stack views AppKit lays out and draws in an island, in its widget's
   coordinates. */
static void outlineIslandStacks(NSView *source,NSView *view,CGFloat scale,GtkSnapshot *snapshot)
{
  if ([view isHidden]) return;
  if ([view isKindOfClass:[NSStackView class]]) {
    NSRect bounds=[source bounds];
    NSRect rect=[source convertRect:[view bounds] fromView:view];
    float x=(NSMinX(rect)-NSMinX(bounds))*scale;
    float y=([source isFlipped]?NSMinY(rect)-NSMinY(bounds):NSMaxY(bounds)-NSMaxY(rect))*scale;
    float w=NSWidth(rect)*scale, h=NSHeight(rect)*scale;
    if (w>=2 && h>=2) {
      GskRoundedRect border;
      float widths[4]={1,1,1,1};
      GdkRGBA green={0,.7,0,1}, colors[4]={green,green,green,green};
      gsk_rounded_rect_init_from_rect(&border,&GRAPHENE_RECT_INIT(x,y,w,h),0);
      gtk_snapshot_append_border(snapshot,&border,widths,colors);
    }
  }
  for (NSView *child in [view subviews]) outlineIslandStacks(source,child,scale,snapshot);
}
static void customSnapshot(GtkWidget *widget,GtkSnapshot *snapshot)
{
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  [drawing snapshot:snapshot];
  for (GtkWidget *child=gtk_widget_get_first_child(widget);child;child=gtk_widget_get_next_sibling(child))
    gtk_widget_snapshot_child(widget,child,snapshot);
  if ((drawing->island || (!drawing->windowContent && [drawing->source isKindOfClass:[NSControl class]]))
      && outlineIslands()) {
    GskRoundedRect bounds;
    float widths[4]={1,1,1,1};
    GdkRGBA yellow={1,.85,0,1}, colors[4]={yellow,yellow,yellow,yellow};
    // One point in, where split view dividers and the window's edge, which
    // GTK draws over their neighbors, leave it visible.
    gsk_rounded_rect_init_from_rect(&bounds,&GRAPHENE_RECT_INIT(1,1,MAX(0,gtk_widget_get_width(widget)-2),MAX(0,gtk_widget_get_height(widget)-2)),0);
    gtk_snapshot_append_border(snapshot,&bounds,widths,colors);
  }
  if (drawing->island && drawing->source && GTK4AdwaitaOutlineStacks())
    outlineIslandStacks(drawing->source,drawing->source,drawing->scale,snapshot);
}
GTK4_GUARDED_SNAPSHOT(customSnapshot)
static void customRoot(GtkWidget *widget)
{
  GTK_WIDGET_CLASS(gs_appkit_widget_parent_class)->root(widget);
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  if (drawing->input) gtk_im_context_set_client_widget(drawing->input,widget);
}
static void customUnroot(GtkWidget *widget)
{
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  if (drawing->input) {
    gtk_im_context_focus_out(drawing->input);
    gtk_im_context_reset(drawing->input);
    gtk_im_context_set_client_widget(drawing->input,NULL);
  }
  GTK_WIDGET_CLASS(gs_appkit_widget_parent_class)->unroot(widget);
}
static void customDispose(GObject *object)
{
  GtkWidget *child;
  while ((child=gtk_widget_get_first_child(GTK_WIDGET(object)))) gtk_widget_unparent(child);
  G_OBJECT_CLASS(gs_appkit_widget_parent_class)->dispose(object);
}
APPKIT_EXPORT void GSForgetNativeIsland(NSView *view) __attribute__((weak));
static void customFinalize(GObject *object)
{
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)object)->drawing;
  // libs-gui keeps an island's layout, and the island with it, until told.
  if (drawing->island && drawing->source && GSForgetNativeIsland) GSForgetNativeIsland(drawing->source);
  [drawing release];
  G_OBJECT_CLASS(gs_appkit_widget_parent_class)->finalize(object);
}
static void gs_appkit_widget_class_init(GSAppKitWidgetClass *cls)
{
  G_OBJECT_CLASS(cls)->dispose=customDispose; G_OBJECT_CLASS(cls)->finalize=customFinalize;
  GTK_WIDGET_CLASS(cls)->measure=customMeasureGuarded;
  GTK_WIDGET_CLASS(cls)->snapshot=customSnapshotGuarded;
  GTK_WIDGET_CLASS(cls)->root=customRoot;
  GTK_WIDGET_CLASS(cls)->unroot=customUnroot;
  gtk_widget_class_set_accessible_role(GTK_WIDGET_CLASS(cls),GTK_ACCESSIBLE_ROLE_GROUP);
}
static void gs_appkit_widget_init(GSAppKitWidget *widget)
{ gtk_widget_set_overflow(GTK_WIDGET(widget),GTK_OVERFLOW_HIDDEN); }

NSUInteger GTK4AdwaitaModifierFlags(GdkModifierType state)
{
  return ((state&GDK_SHIFT_MASK)?NSShiftKeyMask:0)
    | ((state&GDK_ALT_MASK)?NSAlternateKeyMask:0)
    | ((state&(GDK_CONTROL_MASK|GDK_SUPER_MASK|GDK_META_MASK|GDK_HYPER_MASK))?NSCommandKeyMask:0)
    | ((state&GDK_LOCK_MASK)?NSAlphaShiftKeyMask:0);
}
static NSUInteger modifiers(GdkModifierType state) { return GTK4AdwaitaModifierFlags(state); }
static NSEventType pointerType(guint button,BOOL up,BOOL drag)
{
  return button==1 ? (up?NSLeftMouseUp:drag?NSLeftMouseDragged:NSLeftMouseDown)
    : button==3 ? (up?NSRightMouseUp:drag?NSRightMouseDragged:NSRightMouseDown)
    : (up?NSOtherMouseUp:drag?NSOtherMouseDragged:NSOtherMouseDown);
}
static void motion(GtkEventControllerMotion *controller,double x,double y,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  if (!drawing->button && gtk_widget_pick(drawing->widget,x,y,GTK_PICK_DEFAULT)==drawing->widget)
    [drawing mouse:NSMouseMoved x:x y:y controller:GTK_EVENT_CONTROLLER(controller)];
}
static void entered(GtkEventControllerMotion *controller,double x,double y,gpointer data)
{ [(GTK4CustomDrawing *)data mouse:NSMouseEntered x:x y:y controller:GTK_EVENT_CONTROLLER(controller)]; }
static void exited(GtkEventControllerMotion *controller,gpointer data)
{ [(GTK4CustomDrawing *)data mouse:NSMouseExited x:0 y:0 controller:GTK_EVENT_CONTROLLER(controller)]; }
static void pressed(GtkGestureClick *gesture,int count,double x,double y,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  // GTK has already hit-tested the tree. A child's event belongs to that child,
  // even though gesture controllers also observe ancestor propagation.
  if (gtk_widget_pick(drawing->widget,x,y,GTK_PICK_DEFAULT)!=drawing->widget) {
    gtk_gesture_set_state(GTK_GESTURE(gesture),GTK_EVENT_SEQUENCE_DENIED); return;
  }
  drawing->button=gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(gesture)); drawing->clicks=count;
  if(drawing->windowContent || drawing->island) gtk_widget_grab_focus(drawing->widget);
  else if ([drawing->source acceptsFirstResponder]) {
    [drawing->source.window makeFirstResponder:drawing->source];
    gtk_widget_grab_focus(drawing->widget);
  }
  gtk_gesture_set_state(GTK_GESTURE(gesture),GTK_EVENT_SEQUENCE_CLAIMED);
  [drawing mouse:pointerType(drawing->button,NO,NO) x:x y:y controller:GTK_EVENT_CONTROLLER(gesture)];
}
static void released(GtkGestureClick *gesture,int count,double x,double y,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  guint button=drawing->button;
  if (!button) return;
  drawing->button=0;
  [drawing mouse:pointerType(button,YES,NO) x:x y:y controller:GTK_EVENT_CONTROLLER(gesture)];
}
static void dragBegin(GtkGestureDrag *gesture,double x,double y,gpointer data)
{ GTK4CustomDrawing *drawing=data; drawing->startX=x; drawing->startY=y; }
static void dragUpdate(GtkGestureDrag *gesture,double x,double y,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  if (drawing->button) [drawing mouse:pointerType(drawing->button,NO,YES)
    x:drawing->startX+x y:drawing->startY+y controller:GTK_EVENT_CONTROLLER(gesture)];
}
/* Whether the view that gets a drawing's keys takes Tab: as in AppKit, a
   view that takes text gets Tab and Shift-Tab, so a tab is typed in a text
   view; in other views GTK moves the focus with them. A field editor ends
   its editing with them, which is GTK's to do for a native field. A view
   takes text when it has an input context, which AppKit gives a text input
   client: one that implements the protocol's methods, too, as clang leaves
   out the protocols a class adopts in a class extension. */
static BOOL takesTabs(GTK4CustomDrawing *drawing)
{
  id target=drawing->windowContent || drawing->island ? drawing->source.window.firstResponder : drawing->source;
  if([target isKindOfClass:[NSText class]]) return ![(NSText *)target isFieldEditor];
  return [target respondsToSelector:@selector(inputContext)] && [target inputContext]!=nil;
}
static gboolean keyPressed(GtkEventControllerKey *controller,guint key,guint code,GdkModifierType state,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  GtkRoot *root=gtk_widget_get_root(drawing->widget);
  // Unhandled descendant keys still belong to GTK's focus/navigation system.
  // A custom drawing container must not consume native radio/entry navigation.
  if(!root || gtk_root_get_focus(root)!=drawing->widget) return FALSE;
  GdkEvent *event=gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(controller));
  if ((key==GDK_KEY_Tab || key==GDK_KEY_ISO_Left_Tab) && !takesTabs(drawing)) return FALSE;
  if (drawing->input && event && gtk_im_context_filter_keypress(drawing->input,event)) return TRUE;
  [drawing key:key code:code state:state up:NO]; return TRUE;
}
static void keyReleased(GtkEventControllerKey *controller,guint key,guint code,GdkModifierType state,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  GtkRoot *root=gtk_widget_get_root(drawing->widget);
  if(root && gtk_root_get_focus(root)==drawing->widget) [drawing key:key code:code state:state up:YES];
}
static void focusEnter(GtkEventControllerFocus *controller,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  if (drawing->input) gtk_im_context_focus_in(drawing->input);
  if (!drawing->windowContent && !drawing->island && drawing->source.window.firstResponder!=drawing->source) [drawing->source.window makeFirstResponder:drawing->source];
}
static void focusLeave(GtkEventControllerFocus *controller,gpointer data)
{ GTK4CustomDrawing *drawing=data; if (drawing->input) gtk_im_context_focus_out(drawing->input); }
static void commit(GtkIMContext *input,const char *text,gpointer data)
{
  GTK4CustomDrawing *drawing=[(id)data retain];
  @try {
    id target=drawing->windowContent || drawing->island ? drawing->source.window.firstResponder : drawing->source;
    if([target respondsToSelector:@selector(insertText:)]) [target insertText:[NSString stringWithUTF8String:text]];
  }
  @finally { [drawing release]; }
}

static gboolean windowScrolled(GtkEventControllerScroll *controller,double dx,double dy,gpointer data)
{
  GTK4CustomDrawing *drawing=data;
  // An island in a native list's row scrolls the list, which GTK does.
  if(!drawing->source || (drawing->island && !drawing->source.window)) return FALSE;
  GdkEvent *event=gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(controller));
  double x,y,tx,ty;
  if(!event || !gdk_event_get_position(event,&x,&y)) return FALSE;
  GtkNative *native=gtk_widget_get_native(drawing->widget);
  gtk_native_get_surface_transform(native,&tx,&ty);
  graphene_point_t position=GRAPHENE_POINT_INIT(x-tx,y-ty),local;
  if(!gtk_widget_compute_point(GTK_WIDGET(native),drawing->widget,&position,&local)) return FALSE;
  NSRect bounds=drawing->source.bounds;
  NSPoint point=NSMakePoint(NSMinX(bounds)+local.x/drawing->scale,
    drawing->source.isFlipped?NSMinY(bounds)+local.y/drawing->scale:NSMaxY(bounds)-local.y/drawing->scale);
  GdkModifierType state=gtk_event_controller_get_current_event_state(GTK_EVENT_CONTROLLER(controller));
  if(gtk_event_controller_scroll_get_unit(controller)==GDK_SCROLL_UNIT_SURFACE) { dx/=10; dy/=10; }
  NSEvent *wheel=[NSEvent mouseEventWithType:NSScrollWheel location:[drawing->source convertPoint:point toView:nil]
    modifierFlags:modifiers(state) timestamp:g_get_monotonic_time()/1e6 windowNumber:drawing->source.window.windowNumber
    context:nil eventNumber:0 clickCount:0 pressure:0 buttonNumber:0 deltaX:dx deltaY:-dy deltaZ:0];
  [NSApp postEvent:wheel atStart:NO];
  return TRUE;
}

BOOL GTK4AdwaitaCanWrapView(NSView *view)
{
  // Framework text, table, GL and scroll implementations need dedicated adapters.
  // A subclass which supplies its own GTK widget uses that explicit adapter.
  if ([view respondsToSelector:@selector(gtk4NativeWidget)]) return NO;
  // A custom field which overrides drawing (for example a glyph preview)
  // needs its application content inside a GTK container. Ordinary field
  // subclasses still use GtkEntry/GtkLabel and their native appearance.
  if ([view isKindOfClass:[NSTextField class]]
      && ![view isKindOfClass:[NSComboBox class]]
      && class_getMethodImplementation(view.class,@selector(drawRect:))
         != class_getMethodImplementation([NSTextField class],@selector(drawRect:))) return YES;
  if ([view isKindOfClass:[NSTextField class]] || [view isKindOfClass:[NSTextView class]] || [view isKindOfClass:[NSTableView class]]
      || [view isKindOfClass:[NSScrollView class]] || [view isKindOfClass:[NSClipView class]]
      || [view isKindOfClass:[NSOpenGLView class]]) return NO;
  NSBundle *framework=[NSBundle bundleForClass:[NSView class]];
  if([NSBundle bundleForClass:view.class]==framework) return NO;
  // A subclass of a specialized framework container still needs that container's
  // adapter. Inherited AppKit layout must not silently become fixed GTK frames.
  Class base=view.class;
  while(base && [NSBundle bundleForClass:base]!=framework) base=class_getSuperclass(base);
  return base==[NSView class] || base==[NSTableCellView class] || [view isKindOfClass:[NSControl class]];
}
BOOL GTK4AdwaitaIsCustomView(GtkWidget *widget)
{ return widget && G_TYPE_CHECK_INSTANCE_TYPE(widget,gs_appkit_widget_get_type()); }
void GTK4AdwaitaCustomViewInvalidate(GtkWidget *widget,NSRect rect)
{
  if (!GTK4AdwaitaIsCustomView(widget)) return;
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  drawing->dirty=NSUnionRect(drawing->dirty,NSIntersectionRect(rect,drawing->source.bounds));
  gtk_widget_queue_draw(widget);
}
void GTK4AdwaitaCustomViewSetScale(GtkWidget *widget,CGFloat scale)
{
  if(!GTK4AdwaitaIsCustomView(widget) || scale<=0) return;
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  if(fabs(drawing->scale-scale)<.001) return;
  drawing->scale=scale; drawing->dirty=drawing->source.bounds; drawing->bitmapViewport=NSZeroRect;
  if (drawing->island) gtk_widget_queue_resize(widget);
  gtk_widget_queue_draw(widget);
}
GtkWidget *GTK4AdwaitaCustomViewNew(NSView *view,CGFloat scale)
{
  GtkWidget *widget=g_object_new(gs_appkit_widget_get_type(),NULL);
  GTK4CustomDrawing *drawing=[GTK4CustomDrawing new];
  drawing->pendingEvents=[NSMutableArray new];
  drawing->source=[view retain]; drawing->widget=widget; drawing->scale=scale; drawing->dirty=view.bounds;
  NSSize intrinsic=view.intrinsicContentSize;
  drawing->preferredSize=NSMakeSize(intrinsic.width==NSViewNoIntrinsicMetric?NSWidth(view.frame):intrinsic.width,
    intrinsic.height==NSViewNoIntrinsicMetric?NSHeight(view.frame):intrinsic.height);
  ((GSAppKitWidget *)widget)->drawing=drawing;
  g_object_set_data(G_OBJECT(widget),"appkit-custom-wrapper",drawing);
  gtk_widget_set_focusable(widget,[view acceptsFirstResponder]);
  GtkEventController *move=gtk_event_controller_motion_new();
  g_signal_connect(move,"motion",G_CALLBACK(motion),drawing);
  g_signal_connect(move,"enter",G_CALLBACK(entered),drawing); g_signal_connect(move,"leave",G_CALLBACK(exited),drawing);
  gtk_widget_add_controller(widget,move);
  GtkGesture *click=gtk_gesture_click_new(), *drag=gtk_gesture_drag_new();
  gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click),0); gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag),0);
  g_signal_connect(click,"pressed",G_CALLBACK(pressed),drawing); g_signal_connect(click,"released",G_CALLBACK(released),drawing);
  g_signal_connect(drag,"drag-begin",G_CALLBACK(dragBegin),drawing); g_signal_connect(drag,"drag-update",G_CALLBACK(dragUpdate),drawing);
  gtk_widget_add_controller(widget,GTK_EVENT_CONTROLLER(click)); gtk_widget_add_controller(widget,GTK_EVENT_CONTROLLER(drag));
  gtk_gesture_group(click,drag);
  GtkEventController *key=gtk_event_controller_key_new();
  g_signal_connect(key,"key-pressed",G_CALLBACK(keyPressed),drawing); g_signal_connect(key,"key-released",G_CALLBACK(keyReleased),drawing);
  gtk_widget_add_controller(widget,key);
  GtkEventController *focus=gtk_event_controller_focus_new();
  g_signal_connect(focus,"enter",G_CALLBACK(focusEnter),drawing); g_signal_connect(focus,"leave",G_CALLBACK(focusLeave),drawing);
  gtk_widget_add_controller(widget,focus);
  if ([view respondsToSelector:@selector(insertText:)] && class_getMethodImplementation(view.class,@selector(insertText:))
      != class_getMethodImplementation([NSResponder class],@selector(insertText:))) {
    drawing->input=gtk_im_multicontext_new(); gtk_im_context_set_client_widget(drawing->input,widget);
    g_signal_connect(drawing->input,"commit",G_CALLBACK(commit),drawing);
  }
  return widget;
}

GtkWidget *GTK4AdwaitaWindowContentNew(NSView *view,CGFloat scale)
{
  GtkWidget *widget=GTK4AdwaitaCustomViewNew(view,scale);
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  drawing->windowContent=YES;
  /* The host already owns this widget. Avoid retaining the host through its
   * drawing source; detach before destroying the GTK tree. */
  [drawing->source release];
  drawing->input=gtk_im_multicontext_new(); gtk_im_context_set_client_widget(drawing->input,widget);
  g_signal_connect(drawing->input,"commit",G_CALLBACK(commit),drawing);
  GtkEventController *scroll=gtk_event_controller_scroll_new(GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES);
  g_signal_connect(scroll,"scroll",G_CALLBACK(windowScrolled),drawing);
  gtk_widget_add_controller(widget,scroll);
  gtk_widget_set_focusable(widget,TRUE);
  return widget;
}
GtkWidget *GTK4AdwaitaIslandViewNew(NSView *view,CGFloat scale)
{
  GtkWidget *widget=GTK4AdwaitaCustomViewNew(view,scale);
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  drawing->island=YES;
  GTK4AdwaitaUpdateIsland(widget,NO);
  if(!drawing->input) {
    drawing->input=gtk_im_multicontext_new(); gtk_im_context_set_client_widget(drawing->input,widget);
    g_signal_connect(drawing->input,"commit",G_CALLBACK(commit),drawing);
  }
  GtkEventController *scroll=gtk_event_controller_scroll_new(GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES);
  g_signal_connect(scroll,"scroll",G_CALLBACK(windowScrolled),drawing);
  gtk_widget_add_controller(widget,scroll);
  gtk_widget_set_focusable(widget,TRUE);
  return widget;
}
// Keep compatibility with older libs-gui installations.
APPKIT_EXPORT BOOL GSUpdateNativeIsland(NSView *, BOOL, NSSize *, NSSize *, CGFloat *) __attribute__((weak));
APPKIT_EXPORT BOOL GSLayoutNativeIsland(NSView *) __attribute__((weak));

void GTK4AdwaitaUpdateIsland(GtkWidget *widget, BOOL placed)
{
  if (g_main_depth()>0 || !GTK4AdwaitaIsCustomView(widget)) return;
  GTK4CustomDrawing *drawing=((GSAppKitWidget *)widget)->drawing;
  if (!drawing->island) return;
  NSView *view=drawing->source;
  if (!GSUpdateNativeIsland) {
    if (placed && GSLayoutNativeIsland && !NSEqualSizes(drawing->lastPlacement,view.bounds.size)) {
      drawing->lastPlacement=view.bounds.size;
      GSLayoutNativeIsland(view);
    }
    return;
  }
  NSSize minimum, natural;
  CGFloat baseline;
  BOOL laidOut=GSUpdateNativeIsland(view,placed,&minimum,&natural,&baseline);
  // A bezeled field is as tall as the native entries beside it. Its text is
  // centred, and its baseline is that of its intrinsic height.
  if ([view isKindOfClass:[NSTextField class]] && [(NSTextField *)view isBezeled]) {
    CGFloat height=GTK4AdwaitaInputHeight, intrinsic=view.intrinsicContentSize.height;
    if (baseline>0 && intrinsic>0 && height>intrinsic) baseline+=(height-intrinsic)/2;
    minimum.height=MAX(minimum.height,height);
    natural.height=MAX(natural.height,height);
  }
  if (!NSEqualSizes(minimum,drawing->minimumSize) || !NSEqualSizes(natural,drawing->preferredSize)
      || baseline!=drawing->baseline) {
    drawing->minimumSize=minimum;
    drawing->preferredSize=natural;
    drawing->baseline=baseline;
    gtk_widget_queue_resize(widget);
  }
  if (laidOut) GTK4AdwaitaCustomViewInvalidate(widget,view.bounds);
}
void GTK4AdwaitaWindowContentDetach(GtkWidget *widget)
{
  if(GTK4AdwaitaIsCustomView(widget)) ((GSAppKitWidget *)widget)->drawing->source=nil;
}

static void drawWindowSubtree(NSView *view,NSRect rect,BOOL root)
{
  if([view isHidden]) return;
  if(!root && GSNativeViewPeerForView(view)) return;
  if([view isKindOfClass:[NSTableView class]] && [view valueForKey:@"_nativeTableView"]) return;
  NSGraphicsContext *context=[NSGraphicsContext currentContext];
  [context lockFocusView:view inRect:rect];
  @try {
    // GtkWindow and native scroll containers own standard backgrounds. The
    // fallback walk only contributes application content and unmatched views.
    if (![view isKindOfClass:[GSWindowDecorationView class]] && ![view isKindOfClass:[NSClipView class]])
      GSDrawNativeView(view,rect);
    for(NSView *child in [[view.subviews copy] autorelease]) {
      NSRect local=NSIntersectionRect([child convertRect:rect fromView:view],child.visibleRect);
      if(NSIsEmptyRect(local)) continue;
      NSPoint origin=[child convertPoint:NSZeroPoint toView:view];
      NSPoint x=[child convertPoint:NSMakePoint(1,0) toView:view],y=[child convertPoint:NSMakePoint(0,1) toView:view];
      NSAffineTransform *transform=[NSAffineTransform transform];
      [transform setTransformStruct:(NSAffineTransformStruct){x.x-origin.x,x.y-origin.y,y.x-origin.x,y.y-origin.y,origin.x,origin.y}];
      [NSGraphicsContext saveGraphicsState];
      @try { [transform concat]; NSRectClip(local); drawWindowSubtree(child,local,NO); }
      @finally { [NSGraphicsContext restoreGraphicsState]; }
    }
  } @finally { [context unlockFocusView:view needsFlush:NO]; }
}

@implementation GTK4CustomDrawing
- (void)snapshot:(GtkSnapshot *)snapshot
{
  if(!source) return;
  int width=gtk_widget_get_width(widget),height=gtk_widget_get_height(widget);
  int backing=MAX(1,gtk_widget_get_scale_factor(widget));
  if (width<=0 || height<=0 || NSIsEmptyRect(source.bounds)) return;
  /* A custom document may be millions of pixels tall. GTK owns clipping;
   * rasterize only the visible part of unmatched AppKit content, never the
   * entire document. Standard widgets do not enter this drawing path. */
  NSRect viewport=NSMakeRect(0,0,width,height);
  for (GtkWidget *ancestor=gtk_widget_get_parent(widget);ancestor;ancestor=gtk_widget_get_parent(ancestor)) {
    if (GTK_IS_VIEWPORT(ancestor) || GTK_IS_WINDOW(ancestor)
        || gtk_widget_get_overflow(ancestor)==GTK_OVERFLOW_HIDDEN) {
      graphene_rect_t bounds;
      if (gtk_widget_compute_bounds(ancestor,widget,&bounds))
        viewport=NSIntersectionRect(viewport,NSMakeRect(bounds.origin.x,bounds.origin.y,bounds.size.width,bounds.size.height));
    }
  }
  if (NSIsEmptyRect(viewport)) return;
  viewport=NSIntegralRect(viewport);
  // Source coordinates have a fixed display scale. GTK can resize before
  // AppKit receives its configure event; that must never stretch menu text
  // or unmatched custom content to fit the source's previous bounds.
  NSRect visible=NSMakeRect(NSMinX(source.bounds)+NSMinX(viewport)/scale,
    source.isFlipped?NSMinY(source.bounds)+NSMinY(viewport)/scale:NSMaxY(source.bounds)-NSMaxY(viewport)/scale,
    NSWidth(viewport)/scale,NSHeight(viewport)/scale);
  if (!NSEqualRects(bitmapViewport,viewport)) dirty=NSUnionRect(dirty,visible);
  bitmapViewport=viewport;
  int bitmapWidth=lround(NSWidth(viewport)*backing),bitmapHeight=lround(NSHeight(viewport)*backing);
  if (!bitmap || bitmap.pixelsWide!=bitmapWidth || bitmap.pixelsHigh!=bitmapHeight) {
    [context release]; context=nil; [bitmap release];
    bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:bitmapWidth pixelsHigh:bitmapHeight
      bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
    memset(bitmap.bitmapData,0,bitmap.bytesPerRow*bitmap.pixelsHigh);
    context=[[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap] retain];
    dirty=visible;
  }
  if (!NSIsEmptyRect(dirty) || !texture) {
    NSRect rect=NSIsEmptyRect(dirty)?visible:NSIntersectionRect(dirty,visible); dirty=NSZeroRect;
    NSGraphicsContext *previous=[NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:context]; [NSGraphicsContext saveGraphicsState];
    [context lockFocusView:source inRect:rect];
    @try {
      NSAffineTransform *transform=[NSAffineTransform transform];
      [transform translateXBy:-NSMinX(viewport)*backing
        yBy:NSMaxY(viewport)*backing];
      [transform scaleXBy:scale*backing yBy:(source.isFlipped?-1:1)*scale*backing];
      [transform translateXBy:-NSMinX(source.bounds) yBy:-(source.isFlipped?NSMinY(source.bounds):NSMaxY(source.bounds))]; [transform concat];
      NSRectClip(rect); NSRectFillUsingOperation(rect,NSCompositeClear);
      // A view-based table that AppKit draws has its rows in subviews.
      BOOL rows=[source isKindOfClass:[NSTableView class]] && [[source subviews] count];
      if(windowContent || island || rows) drawWindowSubtree(source,rect,YES); else GSDrawNativeView(source,rect);
    } @finally {
      [context unlockFocusView:source needsFlush:NO];
      [NSGraphicsContext restoreGraphicsState]; [context flushGraphics]; [NSGraphicsContext setCurrentContext:previous];
    }
    GBytes *bytes=g_bytes_new(bitmap.bitmapData,bitmap.bytesPerRow*bitmap.pixelsHigh);
    GdkTexture *next=gdk_memory_texture_new((int)bitmap.pixelsWide,(int)bitmap.pixelsHigh,
      GDK_MEMORY_R8G8B8A8_PREMULTIPLIED,bytes,bitmap.bytesPerRow);
    g_bytes_unref(bytes); if (texture) g_object_unref(texture); texture=next;
  }
  graphene_rect_t rect=GRAPHENE_RECT_INIT(NSMinX(viewport),NSMinY(viewport),NSWidth(viewport),NSHeight(viewport));
  gtk_snapshot_append_texture(snapshot,texture,&rect);
}
- (void)mouse:(NSEventType)type x:(double)x y:(double)y controller:(GtkEventController *)controller
{
  [self retain];
  @try {
    NSRect bounds=source.bounds;
    NSPoint local=NSMakePoint(NSMinX(bounds)+x/scale,
      source.isFlipped?NSMinY(bounds)+y/scale:NSMaxY(bounds)-y/scale);
    NSPoint location=[source convertPoint:local toView:nil];
    GdkModifierType state=gtk_event_controller_get_current_event_state(controller);
    NSEvent *event;
    NSInteger eventButton=(type==NSRightMouseDown || type==NSRightMouseUp || type==NSRightMouseDragged)?1
      :(type==NSOtherMouseDown || type==NSOtherMouseUp || type==NSOtherMouseDragged)?(button>3?button-1:2):0;
    if (type==NSMouseEntered || type==NSMouseExited)
      event=[NSEvent enterExitEventWithType:type location:location modifierFlags:modifiers(state)
        timestamp:g_get_monotonic_time()/1e6 windowNumber:source.window.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:NULL];
    else event=[NSEvent mouseEventWithType:type location:location modifierFlags:modifiers(state)
      timestamp:g_get_monotonic_time()/1e6 windowNumber:source.window.windowNumber context:nil eventNumber:0
      clickCount:clicks pressure:button?1:0 buttonNumber:eventButton deltaX:0 deltaY:0 deltaZ:0];
    /* Window input belongs to AppKit's event queue. Dispatching mouseDown
     * from a run-loop performer keeps that performer active throughout split
     * tracking, preventing the autodisplay performers from running until up. */
    if ([self queuesEvents] || dispatching) { [NSApp postEvent:event atStart:NO]; return; }
    SEL method=type==NSMouseMoved?@selector(mouseMoved:):type==NSMouseEntered?@selector(mouseEntered:):type==NSMouseExited?@selector(mouseExited:)
      :type==NSLeftMouseDown?@selector(mouseDown:):type==NSLeftMouseUp?@selector(mouseUp:):type==NSLeftMouseDragged?@selector(mouseDragged:)
      :type==NSRightMouseDown?@selector(rightMouseDown:):type==NSRightMouseUp?@selector(rightMouseUp:):type==NSRightMouseDragged?@selector(rightMouseDragged:)
      :type==NSOtherMouseDown?@selector(otherMouseDown:):type==NSOtherMouseUp?@selector(otherMouseUp:):@selector(otherMouseDragged:);
    // Leave GTK's event callback before invoking application code. A custom
    // mouseDown may enter an AppKit tracking/modal loop; GTK must remain pumpable.
    NSArray *request=@[event,NSStringFromSelector(method)];
    [pendingEvents addObject:request];
    [[NSRunLoop mainRunLoop] performSelector:@selector(deliver:) target:self
      argument:request order:0
      modes:@[NSDefaultRunLoopMode,NSRunLoopCommonModes,NSModalPanelRunLoopMode,NSEventTrackingRunLoopMode]];
  } @finally { [self release]; }
}
// The modifier a key is, if it is one. 0 for other keys.
static NSUInteger modifierOfKey(guint keyval)
{
  switch(keyval) {
    case GDK_KEY_Shift_L: case GDK_KEY_Shift_R: return NSShiftKeyMask;
    case GDK_KEY_Alt_L: case GDK_KEY_Alt_R: case GDK_KEY_ISO_Level3_Shift: return NSAlternateKeyMask;
    case GDK_KEY_Control_L: case GDK_KEY_Control_R:
    case GDK_KEY_Meta_L: case GDK_KEY_Meta_R: case GDK_KEY_Super_L: case GDK_KEY_Super_R:
    case GDK_KEY_Hyper_L: case GDK_KEY_Hyper_R: return NSCommandKeyMask;
    case GDK_KEY_Caps_Lock: return NSAlphaShiftKeyMask;
    default: return 0;
  }
}
- (void)key:(guint)keyval code:(guint)code state:(GdkModifierType)state up:(BOOL)up
{
  /* As in AppKit, pressing or releasing a modifier key alone changes the
     modifier flags; it types no key. GDK's state is the one before the
     event. */
  NSUInteger modifier=modifierOfKey(keyval);
  if(modifier) {
    NSUInteger flags=modifiers(state);
    if(modifier==NSAlphaShiftKeyMask) flags^=modifier;
    else flags=up?(flags&~modifier):(flags|modifier);
    NSEvent *event=[NSEvent keyEventWithType:NSFlagsChanged location:NSZeroPoint modifierFlags:flags
      timestamp:g_get_monotonic_time()/1e6 windowNumber:source.window.windowNumber context:nil
      characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code];
    if([self queuesEvents]) { [NSApp postEvent:event atStart:NO]; return; }
    NSArray *request=@[event,NSStringFromSelector(@selector(flagsChanged:))];
    [pendingEvents addObject:request];
    [[NSRunLoop mainRunLoop] performSelector:@selector(deliver:) target:self
      argument:request order:0
      modes:@[NSDefaultRunLoopMode,NSRunLoopCommonModes,NSModalPanelRunLoopMode,NSEventTrackingRunLoopMode]];
    return;
  }
  gunichar ch=gdk_keyval_to_unicode(keyval);
  // The characters AppKit's keys type, as macOS and GNUstep's backends send
  // them: Backspace is NSDeleteCharacter, the forward Delete key a function key.
  switch(keyval) {
    case GDK_KEY_Left: case GDK_KEY_KP_Left: ch=NSLeftArrowFunctionKey; break;
    case GDK_KEY_Right: case GDK_KEY_KP_Right: ch=NSRightArrowFunctionKey; break;
    case GDK_KEY_Up: case GDK_KEY_KP_Up: ch=NSUpArrowFunctionKey; break;
    case GDK_KEY_Down: case GDK_KEY_KP_Down: ch=NSDownArrowFunctionKey; break;
    case GDK_KEY_Return: ch='\r'; break; case GDK_KEY_KP_Enter: ch=NSEnterCharacter; break;
    case GDK_KEY_BackSpace: ch=NSDeleteCharacter; break;
    case GDK_KEY_Delete: case GDK_KEY_KP_Delete: ch=NSDeleteFunctionKey; break;
    case GDK_KEY_Home: case GDK_KEY_KP_Home: ch=NSHomeFunctionKey; break;
    case GDK_KEY_End: case GDK_KEY_KP_End: ch=NSEndFunctionKey; break;
    case GDK_KEY_Page_Up: case GDK_KEY_KP_Page_Up: ch=NSPageUpFunctionKey; break;
    case GDK_KEY_Page_Down: case GDK_KEY_KP_Page_Down: ch=NSPageDownFunctionKey; break;
    case GDK_KEY_Insert: case GDK_KEY_KP_Insert: ch=NSInsertFunctionKey; break;
    case GDK_KEY_Help: ch=NSHelpFunctionKey; break;
    case GDK_KEY_Escape: ch=0x1b; break;
    // Shift-Tab types a back tab, from which AppKit binds insertBacktab:.
    case GDK_KEY_ISO_Left_Tab: ch=NSBackTabCharacter; break;
    default:
      if(keyval>=GDK_KEY_F1 && keyval<=GDK_KEY_F35) ch=NSF1FunctionKey+(keyval-GDK_KEY_F1);
      break;
  }
  // A key that types no character, such as a media key, is no AppKit key:
  // a key down without characters reads as one bound to no key at all.
  if(!ch) return;
  char utf8[8]={0}; g_unichar_to_utf8(ch,utf8);
  NSString *text=[NSString stringWithUTF8String:utf8];
  NSEvent *event=[NSEvent keyEventWithType:up?NSKeyUp:NSKeyDown location:NSZeroPoint modifierFlags:modifiers(state)
    timestamp:g_get_monotonic_time()/1e6 windowNumber:source.window.windowNumber context:nil
    characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
  if([self queuesEvents]) { [NSApp postEvent:event atStart:NO]; return; }
  NSArray *request=@[event,NSStringFromSelector(up?@selector(keyUp:):@selector(keyDown:))];
  [pendingEvents addObject:request];
  [[NSRunLoop mainRunLoop] performSelector:@selector(deliver:) target:self
    argument:request order:0
    modes:@[NSDefaultRunLoopMode,NSRunLoopCommonModes,NSModalPanelRunLoopMode,NSEventTrackingRunLoopMode]];
}
/* Window input goes through AppKit's event queue, which hit-tests it. The
   views a native list's row shows are outside the window: an island there
   gets its input as a custom view does, hit-tested here. */
- (BOOL)queuesEvents { return windowContent || (island && source.window); }
- (NSView *)targetForEvent:(NSEvent *)event
{
  if (!island) return source;
  NSEventType type=[event type];
  BOOL down=type==NSLeftMouseDown || type==NSRightMouseDown || type==NSOtherMouseDown;
  BOOL pointer=down || type==NSLeftMouseUp || type==NSRightMouseUp || type==NSOtherMouseUp
    || type==NSLeftMouseDragged || type==NSRightMouseDragged || type==NSOtherMouseDragged;
  if (!pointer) return source;
  if (!down && tracked) return tracked;
  NSView *root=source;
  while ([root superview]) root=[root superview];
  NSView *hit=[root hitTest:[event locationInWindow]];
  if (!hit || (hit!=source && ![hit isDescendantOf:source])) hit=source;
  if (down) ASSIGN(tracked,hit);
  return hit;
}
- (void)deliver:(NSArray *)request
{
  if ([pendingEvents indexOfObjectIdenticalTo:request]==NSNotFound) return;
  [pendingEvents removeObjectIdenticalTo:request];
  if (!source || (!windowContent && !GSNativeViewPeerForView(source))) return;
  NSEvent *event=request[0];
  if (windowContent || dispatching) { [NSApp postEvent:event atStart:NO]; return; }
  [self retain]; dispatching=YES;
  id<GSNativeEventSource> previous=GSSetNativeEventSource(self);
  // As -sendEvent: does: views read [NSApp currentEvent] while they handle
  // it, as TextMate does to scroll while a selection is dragged.
  GSSetCurrentEvent(event);
  @try {
    // As -[NSApplication sendEvent:] does, a key down is a key equivalent
    // first: Ctrl+N is the menu's New, not an n typed.
    if ([event type]==NSKeyDown
        && ([[NSApp keyWindow] performKeyEquivalent:event]
            || [[NSApp mainMenu] performKeyEquivalent:event]
            || [[NSApp servicesMenu] performKeyEquivalent:event])) return;
    NSView *target=[self targetForEvent:event];
    [target performSelector:NSSelectorFromString(request[1]) withObject:event];
    NSEventType type=[event type];
    if (type==NSLeftMouseUp || type==NSRightMouseUp || type==NSOtherMouseUp) DESTROY(tracked);
  }
  @finally { GSSetNativeEventSource(previous); dispatching=NO; [self release]; }
}
- (NSEvent *)nativeEventMatchingMask:(NSUInteger)mask dequeue:(BOOL)dequeue
{
  for (NSArray *request in pendingEvents) {
    NSEvent *event=request[0];
    if ((mask & (1UL<<event.type))!=0) {
      [[event retain] autorelease];
      if(dequeue) [pendingEvents removeObjectIdenticalTo:request];
      return event;
    }
  }
  return nil;
}
- (void)dealloc
{
  if(input) { g_signal_handlers_disconnect_by_data(input,self); gtk_im_context_focus_out(input); gtk_im_context_set_client_widget(input,NULL); g_object_unref(input); }
  if(texture) g_object_unref(texture);
  [pendingEvents release]; [context release]; [bitmap release]; [tracked release];
  if(!windowContent) [source release]; [super dealloc];
}
@end
