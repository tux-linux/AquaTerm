#import "AQTSplitView.h"

@implementation AQTSplitView

- (id)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) [self styleAqua];
    return self;
}

- (void)styleAqua
{
    [self setIsPaneSplitter:NO];
    [self setDelegate:self];
}

- (float)dividerThickness { return 1.0f; }

- (void)drawDividerInRect:(NSRect)r
{
    [[NSColor colorWithCalibratedWhite:0.62f alpha:1.0f] set];
    NSRectFill(r);
}

- (float)splitView:(NSSplitView *)sender constrainMinCoordinate:(float)p
        ofSubviewAt:(int)offset
{
    (void)sender; (void)offset;
    return p < 100.0f ? 100.0f : p;
}

- (float)splitView:(NSSplitView *)sender constrainMaxCoordinate:(float)p
        ofSubviewAt:(int)offset
{
    float limit;
    (void)offset;
    if ([sender isVertical])
        limit = NSWidth([sender bounds]) - 100.0f;
    else
        limit = NSHeight([sender bounds]) - 80.0f;
    return p > limit ? limit : p;
}

- (BOOL)splitView:(NSSplitView *)sender canCollapseSubview:(NSView *)subview
{
    (void)sender; (void)subview;
    return NO;
}

@end
