#import <Cocoa/Cocoa.h>
#import "AQTTabBarView.h"

#ifdef AQT_PUMA

@interface AQTNativeTabBar : NSTabView {
    id<AQTTabBarDelegate> barDelegate;
    NSMutableArray *itemObjects;
    NSButton *plusButton;
    BOOL updating;
}
- (void)setTitles:(NSArray *)t selectedIndex:(int)index
       activities:(NSArray *)a;
- (void)setDelegate:(id<AQTTabBarDelegate>)d;
- (void)setHidden:(BOOL)hidden;
@end

#endif
