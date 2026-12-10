#import <Cocoa/Cocoa.h>

@class AQTTabBarView;

@protocol AQTTabBarDelegate
- (void)tabBar:(AQTTabBarView *)bar didSelectTab:(int)index;
- (void)tabBar:(AQTTabBarView *)bar didCloseTab:(int)index;
- (void)tabBarDidRequestNewTab:(AQTTabBarView *)bar;
@end

#ifdef AQT_PUMA
#define AQT_TAB_BAR_HEIGHT 32.0f
#else
#define AQT_TAB_BAR_HEIGHT 26.0f
#endif

@interface AQTTabBarView : NSView {
    NSArray *titles;
    NSArray *activities;
    int selectedIndex;
    id<AQTTabBarDelegate> delegate;
    NSRect tabRects[64];
    NSRect closeRects[64];
    NSRect plusRect;
    int tabCount;
}
- (void)setTitles:(NSArray *)t selectedIndex:(int)index activities:(NSArray *)a;
- (int)selectedIndex;
- (void)setDelegate:(id<AQTTabBarDelegate>)d;
- (void)layoutTabs;
@end
