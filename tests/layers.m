#import <AppKit/AppKit.h>
#import <QuartzCore/CALayer.h>
#import <GNUstepGUI/GSNativeView.h>

/* Layer backing stores: what a layer-backed view and its layers draw is
   kept, and a change to a layer composites its area again without the
   view's -drawRect: or the delegates of other layers. */

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static int viewDraws, layerDraws, overrides;

@interface Canvas : NSView
{
@public
  BOOL flipped;
  CALayer *marker, *info;
}
@end

@implementation Canvas
- (BOOL) isFlipped { return flipped; }
- (BOOL) isOpaque { return YES; }
- (void) drawRect: (NSRect)rect
{
  viewDraws++;
  [[NSColor whiteColor] set];
  NSRectFill(rect);
  /* Red in the view's lower left quarter, in view coordinates. */
  [[NSColor redColor] set];
  NSRect b = [self bounds];
  NSRect q = NSMakeRect(0, flipped ? NSMidY(b) : 0, NSWidth(b) / 2, NSHeight(b) / 2);
  NSRectFill(NSIntersectionRect(q, rect));
}
/* As Glyphs' views do: marking the view marks its layers. */
- (void) setNeedsDisplay: (BOOL)flag
{
  if (++overrides > 50) { printf("FAIL: setNeedsDisplay: recursed\n"); exit(1); }
  [super setNeedsDisplay: flag];
  [marker setNeedsDisplay];
  [info setNeedsDisplay];
}
- (void) drawLayer: (CALayer *)layer inContext: (CGContextRef)ctx
{
  NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext: ctx flipped: NO];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext: g];
  layerDraws++;
  /* Blue, in the lower half of the layer, in layer coordinates. */
  [[NSColor blueColor] set];
  NSRect b = [layer bounds];
  NSRectFill(NSMakeRect(NSMinX(b), NSMinY(b), NSWidth(b), NSHeight(b) / 2));
  [NSGraphicsContext restoreGraphicsState];
}
@end

static NSBitmapImageRep *target;
static NSGraphicsContext *targetContext;
static CGFloat scale = 1;

/* Draws the view as the GTK4Adwaita theme does, into a bitmap. */
static void render(NSView *view)
{
  NSGraphicsContext *previous = [NSGraphicsContext currentContext];
  NSAffineTransform *t = [NSAffineTransform transform];
  NSRect b = [view bounds];

  memset([target bitmapData], 0, [target bytesPerRow] * [target pixelsHigh]);
  [NSGraphicsContext setCurrentContext: targetContext];
  [NSGraphicsContext saveGraphicsState];
  [t scaleBy: scale];
  if ([view isFlipped])
    {
      [t translateXBy: 0 yBy: NSHeight(b)];
      [t scaleXBy: 1 yBy: -1];
    }
  [t concat];
  [targetContext lockFocusView: view inRect: b];
  GSDrawNativeView(view, b);
  [targetContext unlockFocusView: view needsFlush: NO];
  [NSGraphicsContext restoreGraphicsState];
  [targetContext flushGraphics];
  [NSGraphicsContext setCurrentContext: previous];
}

/* The pixel at view point p (view coordinates are unflipped here: y up),
   as a letter: r(ed) w(hite) b(lue) g(reen) or ? */
static char colorAt(Canvas *view, CGFloat x, CGFloat y)
{
  NSInteger px = (NSInteger)(x * scale), py = (NSInteger)([target pixelsHigh] - 1 - (NSInteger)(y * scale));
  unsigned char *p = [target bitmapData] + py * [target bytesPerRow] + px * 4;
  if (p[3] < 200) return '0';
  if (p[0] > 200 && p[1] > 200 && p[2] > 200) return 'w';
  if (p[0] > 200 && p[1] < 60 && p[2] < 60) return 'r';
  if (p[2] > 200 && p[0] < 60 && p[1] < 60) return 'b';
  if (p[1] > 100 && p[0] < 60 && p[2] < 60) return 'g';
  if (p[0] > 100 && p[2] > 100 && p[1] < 60) return 'm';
  return '?';
}

/* The value of the red sample at a point, to check blending. */
static int redAt(CGFloat x, CGFloat y)
{
  NSInteger px = (NSInteger)(x * scale), py = (NSInteger)([target pixelsHigh] - 1 - (NSInteger)(y * scale));
  return ([target bitmapData] + py * [target bytesPerRow] + px * 4)[0];
}

static void run(BOOL flipped)
{
  printf("-- %s view, scale %g\n", flipped ? "flipped" : "unflipped", scale);
  Canvas *view = [[Canvas alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
  view->flipped = flipped;
  [view setWantsLayer: YES];
  CALayer *root = [view layer];
  /* A layer the view draws: its lower half blue. Layer coordinates have
     their origin at the bottom left in both views. */
  view->marker = [CALayer layer];
  [view->marker setDelegate: (id)view];
  [view->marker setFrame: NSMakeRect(120, 10, 40, 40)];
  [root addSublayer: view->marker];
  /* A layer with only a background. */
  view->info = [CALayer layer];
  [view->info setFrame: NSMakeRect(10, 60, 20, 20)];
  [view->info setBackgroundColor: (CGColorRef)[NSColor greenColor]];
  [root addSublayer: view->info];

  viewDraws = layerDraws = 0;
  render(view);
  CHECK(viewDraws == 1 && layerDraws == 1, "first draw: view %d layer %d", viewDraws, layerDraws);
  CHECK(colorAt(view, 20, 20) == 'r', "view content lower left: %c", colorAt(view, 20, 20));
  CHECK(colorAt(view, 20, 70) == 'g', "background layer: %c", colorAt(view, 20, 70));
  CHECK(colorAt(view, 50, 80) == 'w', "view content upper left: %c", colorAt(view, 50, 80));
  CHECK(colorAt(view, 140, 15) == 'b', "drawn layer lower half: %c", colorAt(view, 140, 15));
  CHECK(colorAt(view, 140, 45) == 'w', "drawn layer upper half is clear: %c", colorAt(view, 140, 45));

  /* Drawing again without changes uses both stores. */
  render(view);
  CHECK(viewDraws == 1 && layerDraws == 1, "redraw: view %d layer %d", viewDraws, layerDraws);
  CHECK(colorAt(view, 20, 20) == 'r' && colorAt(view, 140, 15) == 'b', "redraw from stores");

  /* Moving a layer: nothing draws, the view needs display where it was and is. */
  [view setNeedsDisplay: NO];
  overrides = 0;
  [view->marker setFrame: NSMakeRect(130, 50, 40, 40)];
  CHECK([view needsDisplay], "a moved layer has the view display");
  CHECK(overrides == 0, "a moved layer doesn't call the view's -setNeedsDisplay:");
  render(view);
  CHECK(viewDraws == 1, "a moved layer draws the view again: %d", viewDraws);
  CHECK(layerDraws == 1 || layerDraws == 2, "moved layer");
  int movedDraws = layerDraws;
  CHECK(colorAt(view, 140, 15) == 'w', "old place is the view again: %c", colorAt(view, 140, 15));
  CHECK(colorAt(view, 150, 55) == 'b', "new place: %c", colorAt(view, 150, 55));

  /* A layer that needs display draws, the view doesn't. */
  [view->marker setNeedsDisplay];
  render(view);
  CHECK(viewDraws == 1 && layerDraws == movedDraws + 1, "layer display: view %d layer %d", viewDraws, layerDraws);

  /* Hiding a layer shows the view under it, from the view's store. */
  [view->info setHidden: YES];
  render(view);
  CHECK(viewDraws == 1, "hidden layer: view %d", viewDraws);
  CHECK(colorAt(view, 20, 70) == 'w', "under a hidden layer: %c", colorAt(view, 20, 70));
  [view->info setHidden: NO];

  /* Opacity blends from the store. */
  [view->info setBackgroundColor: (CGColorRef)[NSColor redColor]];
  [view->info setOpacity: 0.5];
  render(view);
  int red = redAt(20, 70);
  CHECK(red > 240 && colorAt(view, 20, 70) == '?', "half-transparent red over white: %d %c", red, colorAt(view, 20, 70));
  [view->info setOpacity: 1];

  /* The view needs display: its override marks its layers, once. */
  overrides = 0;
  [view setNeedsDisplay: YES];
  CHECK(overrides == 1, "the override ran %d times", overrides);
  int before = layerDraws;
  render(view);
  CHECK(viewDraws == 2, "a view that needs display draws: %d", viewDraws);
  CHECK(layerDraws == before + 1, "its marked layer draws: %d", layerDraws - before);

  /* Part of the view needs display: only that part draws again. */
  [view setNeedsDisplayInRect: NSMakeRect(0, 0, 10, 10)];
  render(view);
  CHECK(viewDraws == 3, "part of the view: %d", viewDraws);
  CHECK(colorAt(view, 20, 20) == 'r' && colorAt(view, 150, 55) == 'b', "whole picture after a partial draw");

  [view release];
}

int main(int argc, char **argv)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    for (scale = 1; scale <= 2; scale++) {
      target = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 200 * scale pixelsHigh: 100 * scale
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
        colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 32];
      targetContext = [[NSGraphicsContext graphicsContextWithBitmapImageRep: target] retain];
      run(NO);
      run(YES);
      [targetContext release]; [target release];
    }
    printf(failures ? "layers: %d failures\n" : "layers: ok\n", failures);
  }
  return failures != 0;
}
