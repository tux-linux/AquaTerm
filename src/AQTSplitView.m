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

- (float)dividerThickness { return 3.0f; }

- (void)drawDividerInRect:(NSRect)r
{
    [[NSColor colorWithCalibratedWhite:0.68f alpha:1.0f] set];
    NSRectFill(r);
    if ([self isVertical]) {
        float cy = NSMidY(r);
        [[NSColor colorWithCalibratedWhite:0.92f alpha:0.9f] set];
        NSRectFill(NSMakeRect(r.origin.x, r.origin.y, 1.0f, r.size.height));
        [[NSColor colorWithCalibratedWhite:0.48f alpha:1.0f] set];
        NSRectFill(NSMakeRect(r.origin.x + 2.0f, r.origin.y, 1.0f, r.size.height));
        [[NSColor colorWithCalibratedWhite:0.45f alpha:0.7f] set];
        NSRectFill(NSMakeRect(r.origin.x + 1.0f, cy - 8.0f, 1.0f, 5.0f));
        NSRectFill(NSMakeRect(r.origin.x + 1.0f, cy - 1.0f, 1.0f, 5.0f));
        NSRectFill(NSMakeRect(r.origin.x + 1.0f, cy + 6.0f, 1.0f, 5.0f));
    } else {
        float cx = NSMidX(r);
        [[NSColor colorWithCalibratedWhite:0.92f alpha:0.9f] set];
        NSRectFill(NSMakeRect(r.origin.x, r.origin.y, r.size.width, 1.0f));
        [[NSColor colorWithCalibratedWhite:0.48f alpha:1.0f] set];
        NSRectFill(NSMakeRect(r.origin.x, r.origin.y + 2.0f, r.size.width, 1.0f));
        [[NSColor colorWithCalibratedWhite:0.45f alpha:0.7f] set];
        NSRectFill(NSMakeRect(cx - 8.0f, r.origin.y + 1.0f, 5.0f, 1.0f));
        NSRectFill(NSMakeRect(cx - 1.0f, r.origin.y + 1.0f, 5.0f, 1.0f));
        NSRectFill(NSMakeRect(cx + 6.0f, r.origin.y + 1.0f, 5.0f, 1.0f));
    }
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
