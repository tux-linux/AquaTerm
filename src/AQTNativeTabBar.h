#import <Cocoa/Cocoa.h>
#import "AQTTabBarView.h"

#ifdef AQT_PUMA

@interface AQTNativeTabBar : NSTabView {
    id<AQTTabBarDelegate> barDelegate;
    NSMutableArray *itemObjects;
    BOOL updating;
}
- (void)setTitles:(NSArray *)t selectedIndex:(int)index
       activities:(NSArray *)a;
- (void)setTitles:(NSArray *)t selectedIndex:(int)index
       activities:(NSArray *)a hosts:(NSArray *)hosts;
- (void)setDelegate:(id<AQTTabBarDelegate>)d;
- (void)setHidden:(BOOL)hidden;
@end

#endif
