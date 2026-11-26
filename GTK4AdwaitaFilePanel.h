#import <AppKit/AppKit.h>
@interface GTK4AdwaitaOpenPanel : NSOpenPanel
{
  NSArray *_nativePaths;
  BOOL _hasNativeResult;
}
@end
@interface GTK4AdwaitaSavePanel : NSSavePanel
{
  BOOL _hasNativeResult;
}
@end
