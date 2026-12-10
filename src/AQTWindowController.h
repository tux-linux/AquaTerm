#import <Cocoa/Cocoa.h>
#import "AQTTabBarView.h"
#import "AQTTerminalView.h"

@class AQTTheme, AQTSession, AQTSplitView;

@interface AQTTab : NSObject {
    NSString *title;
    NSView *rootView;
    AQTTerminalView *activePane;
    BOOL hasActivity;
}
- (id)initWithRoot:(NSView *)root pane:(AQTTerminalView *)pane
             title:(NSString *)t;
- (NSString *)title;
- (void)setTitle:(NSString *)t;
- (NSView *)rootView;
- (void)setRootView:(NSView *)v;
- (AQTTerminalView *)activePane;
- (void)setActivePane:(AQTTerminalView *)v;
- (BOOL)hasActivity;
- (void)setHasActivity:(BOOL)b;
- (void)refreshTitle;
@end

@interface AQTWindowController : NSWindowController
    <AQTTabBarDelegate, AQTTerminalViewDelegate> {
    NSView *contentView;
    NSView *container;
    id tabBar;
#ifdef AQT_PUMA
    NSView *leftEdge, *rightEdge, *bottomShadow;
#endif
    NSMutableArray *tabs;
    int selectedIndex;
    AQTTheme *theme;
    AQTTerminalView *dragSource;
    AQTTerminalView *dragTarget;
    NSTimer *busyTimer;
    BOOL busyState;
    BOOL closeConfirmed;
    BOOL closeSheetVisible;
    BOOL autoClosing;
    int pendingTabIndex;
    BOOL tabCloseSheetVisible;
    AQTTerminalView *pendingPane;
    BOOL paneCloseSheetVisible;
}
- (id)init;
- (AQTTerminalView *)activePane;
- (AQTTab *)currentTab;
- (void)newTab:(id)sender;
- (void)newTabAction;
- (void)splitVertical:(id)sender;
- (void)splitHorizontal:(id)sender;
- (void)closePaneOrTab:(id)sender;
- (void)closeWindowAction:(id)sender;
- (void)selectTabIndex:(int)index;
- (void)selectNextTab:(id)sender;
- (void)selectPreviousTab:(id)sender;
- (void)focusNextPane:(id)sender;
- (void)focusPreviousPane:(id)sender;
- (void)applyPreferencesToAll;
- (void)applyThemeName:(NSString *)name;
- (void)makeActivePane:(AQTTerminalView *)v;
- (BOOL)hasBusyProcess;
@end
