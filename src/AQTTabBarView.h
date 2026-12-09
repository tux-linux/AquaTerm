#import <Cocoa/Cocoa.h>

@class AQTTabBarView;

@protocol AQTTabBarDelegate
- (void)tabBar:(AQTTabBarView *)bar didSelectTab:(int)index;
- (void)tabBar:(AQTTabBarView *)bar didCloseTab:(int)index;
- (void)tabBarDidRequestNewTab:(AQTTabBarView *)bar;
@end

#define AQT_TAB_BAR_HEIGHT 26.0f

@interface AQTTabBarView : NSView {
    NSArray *titles;
    int selectedIndex;
    id<AQTTabBarDelegate> delegate;
    NSRect tabRects[64];
    NSRect closeRects[64];
    NSRect plusRect;
    int tabCount;
}
- (void)setTitles:(NSArray *)t selectedIndex:(int)index;
- (int)selectedIndex;
- (void)setDelegate:(id<AQTTabBarDelegate>)d;
- (void)layoutTabs;
@end
