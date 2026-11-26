#import "GTK4AdwaitaView.h"
@class GTK4AdwaitaWindowDecorationView;

/* Standalone control peers. Source views keep application state and actions;
   GTK owns rendering, input, focus and accessibility in exposed host regions. */
@interface GTK4AdwaitaControls : NSObject
{
  GTK4AdwaitaWindowDecorationView *_host; // owned by the host
  NSMutableDictionary *_peers;
  NSMutableDictionary *_scrollPeers;
  NSArray *_rects;
}
- (id)initWithHost:(GTK4AdwaitaWindowDecorationView *)host;
- (NSArray *)update;
- (BOOL)containsPoint:(NSPoint)point;
- (BOOL)hasNativeWidgetForView:(NSView *)view;
- (GtkWidget *)widgetForView:(NSView *)view;
@end
