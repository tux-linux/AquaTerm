#import "AQTNativeTabBar.h"

#ifdef AQT_PUMA

@interface NSTabView (AQTPrivate)
- (void)_layoutTabs;
@end

@interface AQTNativeTabPageView : NSView
@end

@implementation AQTNativeTabPageView
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)r
{
    NSDrawWindowBackground(r);
}
@end

@interface AQTNativeTabItem : NSTabViewItem {
    NSRect closeRect;
    BOOL activity;
}
- (void)setActivity:(BOOL)flag;
- (NSRect)closeRect;
@end

@implementation AQTNativeTabItem

- (NSSize)sizeOfLabel:(BOOL)computeMin
{
    NSSize s = [super sizeOfLabel:computeMin];
    s.width = 112.0f;
    return s;
}

- (void)setActivity:(BOOL)flag
{
    activity = flag;
}

- (void)drawLabel:(BOOL)truncate inRect:(NSRect)r
{
    NSRect textRect = r;
    NSRect tabRect = *(NSRect *)((char *)self + 0x30);
    float inset;
    NSColor *c;

    if (activity) {
        textRect.origin.x += 10.0f;
        textRect.size.width -= 10.0f;
        [[NSColor colorWithCalibratedWhite:0.42f alpha:1.0f] set];
        [[NSBezierPath bezierPathWithOvalInRect:
            NSMakeRect(NSMinX(r) + 2.0f, NSMidY(r) - 2.5f, 5.0f, 5.0f)] fill];
    }
    textRect.size.width -= 20.0f;
    [super drawLabel:truncate inRect:textRect];

    inset = NSMinX(r) - NSMinX(tabRect);
    if (inset < 4.0f) inset = 4.0f;
    closeRect = NSMakeRect(NSMaxX(tabRect) - inset - 9.5f,
                           NSMidY(r) - 6.0f, 12.0f, 12.0f);
    c = ([self tabState] == NSSelectedTab)
        ? [NSColor colorWithCalibratedRed:0.05f green:0.16f blue:0.48f alpha:1.0f]
        : [NSColor darkGrayColor];
    [c set];
    [NSBezierPath setDefaultLineWidth:1.6f];
    [NSBezierPath strokeLineFromPoint:
        NSMakePoint(NSMinX(closeRect) + 2.5f, NSMinY(closeRect) + 2.5f)
        toPoint:NSMakePoint(NSMaxX(closeRect) - 2.5f, NSMaxY(closeRect) - 2.5f)];
    [NSBezierPath strokeLineFromPoint:
        NSMakePoint(NSMaxX(closeRect) - 2.5f, NSMinY(closeRect) + 2.5f)
        toPoint:NSMakePoint(NSMinX(closeRect) + 2.5f, NSMaxY(closeRect) - 2.5f)];
    [NSBezierPath setDefaultLineWidth:1.0f];
}

- (NSRect)closeRect { return closeRect; }

@end


@implementation AQTNativeTabBar

- (id)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (!self) return nil;
    itemObjects = [[NSMutableArray alloc] init];
    updating = NO;
    [self setTabViewType:NSTopTabsBezelBorder];
    [self setAllowsTruncatedLabels:YES];
    return self;
}

- (void)dealloc
{
    [itemObjects release];
    [super dealloc];
}

- (void)setDelegate:(id<AQTTabBarDelegate>)d
{
    barDelegate = d;
    [super setDelegate:self];
}

- (void)setHidden:(BOOL)hidden
{
    (void)hidden;
}

- (void)layoutPlusButton
{
}

- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    [self layoutPlusButton];
}

- (void)setFrame:(NSRect)r
{
    [super setFrame:r];
    [self layoutPlusButton];
}

- (void)setTitles:(NSArray *)titles selectedIndex:(int)index
       activities:(NSArray *)activities
{
    [self setTitles:titles selectedIndex:index activities:activities hosts:nil];
}

- (void)setTitles:(NSArray *)titles selectedIndex:(int)index
       activities:(NSArray *)activities hosts:(NSArray *)hosts
{
    NSArray *items;
    int i, n;
    updating = YES;
    items = [self tabViewItems];
    n = (int)[titles count];
    if ((int)[items count] != n) {
        while ([[self tabViewItems] count] > 0)
            [self removeTabViewItem:[[self tabViewItems] objectAtIndex:0]];
        [itemObjects removeAllObjects];
        for (i = 0; i < n; i++) {
            AQTNativeTabItem *item = [[AQTNativeTabItem alloc]
                initWithIdentifier:[NSNumber numberWithInt:i]];
            NSView *v;
            if (hosts && i < (int)[hosts count] &&
                [[hosts objectAtIndex:i] isKindOfClass:[NSView class]])
                v = [[hosts objectAtIndex:i] retain];
            else
                v = [[AQTNativeTabPageView alloc]
                    initWithFrame:NSMakeRect(0, 0, 1, 1)];
            [item setLabel:[titles objectAtIndex:i]];
            [item setView:v];
            [v release];
            [self addTabViewItem:item];
            [itemObjects addObject:item];
            [item release];
        }
    } else {
        for (i = 0; i < n; i++) {
            AQTNativeTabItem *item = [items objectAtIndex:i];
            [item setLabel:[titles objectAtIndex:i]];
            if (hosts && i < (int)[hosts count] &&
                [[hosts objectAtIndex:i] isKindOfClass:[NSView class]] &&
                [item view] != [hosts objectAtIndex:i])
                [item setView:[hosts objectAtIndex:i]];
        }
    }
    for (i = 0; i < n; i++) {
        BOOL act = (i < (int)[activities count]) &&
                   [[activities objectAtIndex:i] boolValue];
        [(AQTNativeTabItem *)[itemObjects objectAtIndex:i] setActivity:act];
    }
    if (n > 0) {
        if (index < 0) index = 0;
        if (index >= n) index = n - 1;
        [self selectTabViewItemAtIndex:index];
    }
    updating = NO;
    [self layoutPlusButton];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)r
{
    NSArray *items;
    NSRect first;
    NSRect last;
    NSRect fill;
    NSRect cr;
    float x, y;
    [super drawRect:r];
    items = [self tabViewItems];
    if ([items count] < 1) return;
    first = *(NSRect *)((char *)[items objectAtIndex:0] + 0x30);
    last = *(NSRect *)((char *)[items lastObject] + 0x30);
    if (NSMinX(first) > 0.0f) {
        fill = NSMakeRect(0.0f, 0.0f, NSMinX(first),
                          NSHeight([self bounds]) - 1.0f);
        NSDrawWindowBackground(fill);
    }
    if (NSMaxX(last) < NSWidth([self bounds])) {
        fill = NSMakeRect(NSMaxX(last), 0.0f,
                          NSWidth([self bounds]) - NSMaxX(last),
                          NSHeight([self bounds]) - 1.0f);
        NSDrawWindowBackground(fill);
    }

    /* Extend the native tab-strip shadow across the content width, including
       the vertical scroller.  The native NSTabView only draws this shadow
       beneath the tab items. */
    cr = [self contentRect];
    x = NSMaxX(last);
    if (x < NSMinX(cr)) x = NSMinX(cr);
    if (x < NSMaxX(cr)) {
        if ([self isFlipped]) {
            y = NSMinY(cr) - 2.0f;
            [[NSColor colorWithCalibratedWhite:0.424f alpha:1.0f] set];
            NSRectFill(NSMakeRect(x, y, NSMaxX(cr) - x, 1.0f));
            [[NSColor colorWithCalibratedWhite:0.714f alpha:1.0f] set];
            NSRectFill(NSMakeRect(x, y + 1.0f, NSMaxX(cr) - x, 1.0f));
        } else {
            y = NSMaxY(cr);
            [[NSColor colorWithCalibratedWhite:0.714f alpha:1.0f] set];
            NSRectFill(NSMakeRect(x, y, NSMaxX(cr) - x, 1.0f));
            [[NSColor colorWithCalibratedWhite:0.424f alpha:1.0f] set];
            NSRectFill(NSMakeRect(x, y + 1.0f, NSMaxX(cr) - x, 1.0f));
        }
    }
}

- (void)_layoutTabs
{
    NSArray *items;
    NSTabViewItem *item;
    NSRect *r;
    float delta;
    int i;
    [super _layoutTabs];
    items = [self tabViewItems];
    if ([items count] < 1) return;
    item = [items objectAtIndex:0];
    r = (NSRect *)((char *)item + 0x30);
    delta = 8.0f - NSMinX(*r);
    for (i = 0; i < (int)[items count]; i++) {
        item = [items objectAtIndex:i];
        r = (NSRect *)((char *)item + 0x30);
        r->origin.x += delta;
    }
}

- (void)tabView:(NSTabView *)tabView
    didSelectTabViewItem:(NSTabViewItem *)item
{
    int idx;
    (void)tabView;
    if (updating) return;
    idx = [self indexOfTabViewItem:item];
    if (idx != NSNotFound && barDelegate)
        [barDelegate tabBar:(AQTTabBarView *)self didSelectTab:idx];
}

- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    NSTabViewItem *it = [self tabViewItemAtPoint:p];
    if (it && [it isKindOfClass:[AQTNativeTabItem class]]) {
        if (NSPointInRect(p, [(AQTNativeTabItem *)it closeRect])) {
            int idx = [self indexOfTabViewItem:it];
            if (barDelegate && idx != NSNotFound)
                [barDelegate tabBar:(AQTTabBarView *)self didCloseTab:idx];
            return;
        }
    }
    [super mouseDown:e];
}

- (void)newTab:(id)sender
{
    (void)sender;
    if (barDelegate)
        [barDelegate tabBarDidRequestNewTab:(AQTTabBarView *)self];
}

@end

#endif
