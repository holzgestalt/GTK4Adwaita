#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <GNUstepGUI/GSNativeView.h>
#import "GTK4AdwaitaWindow.h"
#import "GTK4AdwaitaView.h"

/* A view that draws nothing itself but has layers that do, as TextMate's
   highlight of a matching bracket: GTK draws it, rather than taking it for
   a container of other views. */
#define CHECK(value, ...) do { if (!(value)) { NSLog(__VA_ARGS__); exit(1); } } while (0)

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

@interface Paper : NSView
@end
@implementation Paper
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)rect { [[NSColor whiteColor] set]; NSRectFill(rect); }
@end

@interface Overlay : NSView
@end
@implementation Overlay
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

static GtkWidget *widgetOf(NSView *view)
{
  id peer = GSNativeViewPeerForView(view);
  return [peer respondsToSelector:@selector(widgetForView:)] ? [peer widgetForView:view] : NULL;
}

/* How many yellow pixels GTK draws of a widget. */
static int yellowIn(GtkWidget *widget)
{
  int width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget), count = 0;
  GdkPaintable *paintable = gtk_widget_paintable_new(widget);
  GtkSnapshot *snapshot = gtk_snapshot_new();
  gdk_paintable_snapshot(paintable, snapshot, width, height);
  GskRenderNode *node = gtk_snapshot_free_to_node(snapshot);
  g_object_unref(paintable);
  if (!node) return 0;
  GskRenderer *renderer = gsk_cairo_renderer_new();
  gsk_renderer_realize_for_display(renderer, gdk_display_get_default(), NULL);
  GdkTexture *texture = gsk_renderer_render_texture(renderer, node, NULL);
  guchar *data = g_malloc(width * height * 4);
  gdk_texture_download(texture, data, width * 4);
  for (int i = 0; i < width * height; i++) {
    guchar *p = data + i * 4;     /* B G R A */
    if (p[2] > 180 && p[1] > 180 && p[0] < 150) count++;
  }
  g_free(data); g_object_unref(texture);
  gsk_renderer_unrealize(renderer); g_object_unref(renderer); gsk_render_node_unref(node);
  return count;
}

int main(int argc, char **argv, char **env)
{
  [NSProcessInfo initializeWithArguments:argv count:argc environment:env];
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication]; [NSApp finishLaunching];
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(40,40,200,120)
    styleMask:NSTitledWindowMask|NSClosableWindowMask backing:NSBackingStoreBuffered defer:NO];
  [window setReleasedWhenClosed:NO]; [window setTitle:@"Layer views"];
  Paper *paper = [[[Paper alloc] initWithFrame:NSMakeRect(0,0,200,120)] autorelease];
  [window setContentView:paper];
  [window makeKeyAndOrderFront:nil]; pump(.5);

  Overlay *empty = [[[Overlay alloc] initWithFrame:NSMakeRect(10,10,30,30)] autorelease];
  [empty setWantsLayer:YES];
  [paper addSubview:empty];

  Overlay *highlight = [[[Overlay alloc] initWithFrame:NSMakeRect(60,40,40,40)] autorelease];
  [highlight setWantsLayer:YES];
  CALayer *mark = [CALayer layer];
  [mark setFrame:NSMakeRect(10,10,20,20)];
  [mark setBackgroundColor:[[NSColor yellowColor] CGColor] ?: (CGColorRef)[NSColor yellowColor]];
  [[highlight layer] addSublayer:mark];
  [paper addSubview:highlight];
  pump(.5);

  GtkWidget *emptyWidget = widgetOf(empty), *highlightWidget = widgetOf(highlight);
  CHECK(emptyWidget && highlightWidget, @"both views have widgets");
  CHECK(!strcmp(G_OBJECT_TYPE_NAME(emptyWidget), "GSNativeContainer"),
    @"a layer-backed view with nothing to show is a container: %s", G_OBJECT_TYPE_NAME(emptyWidget));
  CHECK(strcmp(G_OBJECT_TYPE_NAME(highlightWidget), "GSNativeContainer"),
    @"a view whose layers draw is not a container: %s", G_OBJECT_TYPE_NAME(highlightWidget));
  int yellow = yellowIn(highlightWidget);
  CHECK(yellow > 300, @"GTK draws its layers: %d yellow pixels", yellow);

  [mark setOpacity:0];
  pump(.3);
  yellow = yellowIn(highlightWidget);
  CHECK(yellow == 0, @"and draws them again when they change: %d yellow pixels", yellow);

  printf("layer view tests passed\n");
  [window close]; [window release];
  [pool release];
  return 0;
}
