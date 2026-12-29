#import "GTK4AdwaitaView.h"
#import <GNUstepGUI/GSTheme.h>
@class GTK4AdwaitaWindowDecorationView;

@interface GTK4AdwaitaTable : NSObject <GSNativeTableView>
{
@public
  NSTableView *_table; // Table owns the peer; never retained here.
  GTK4AdwaitaWindowDecorationView *_host;
  GtkWidget *_scroller;
  GtkWidget *_clip;
  NSRect _fullHostRect;
  GtkWidget *_list;
  GListStore *_model;
  GtkSelectionModel *_selection;
  NSHashTable *_rows;
  NSRect _hostRect;
  BOOL _synchronizing;
  BOOL _failed;
  BOOL _embedded;
  BOOL _standardRows;
  CGFloat _scale;
  NSUInteger _generation;
  NSArray *_outlineItems;
  BOOL _outlineDisclosureChanged;
  BOOL _outlineItemUpdatePending;
  GSNativeTableDropFeedback _dropFeedback;
  NSInteger _dropFeedbackRow;
  NSInteger _pendingEditRow, _pendingEditColumn;
  BOOL _pendingEditSelect;
}
+ (id)attachedPeerForTable:(NSTableView *)table;
+ (id)attachedPeerForTable:(NSTableView *)table inWindow:(NSWindow *)window;
+ (id)peerForTable:(NSTableView *)table;
- (BOOL)update;
- (void)reloadData;
- (void)scrollRowToVisible:(NSInteger)row;
- (void)invalidate;
- (GtkWidget *)widget;
- (GtkWidget *)embed;
- (void)unembed;
- (NSRect)hostRect;
@end
