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
- (BOOL)activity;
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

- (BOOL)activity { return activity; }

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
    BOOL changed = NO;
    updating = YES;
    items = [self tabViewItems];
    n = (int)[titles count];
    if ((int)[items count] > n) {
        while ([[self tabViewItems] count] > n) {
            [self removeTabViewItem:[[self tabViewItems] lastObject]];
            if ([itemObjects count]) [itemObjects removeLastObject];
        }
        changed = YES;
    }
    while ((int)[[self tabViewItems] count] < n) {
        int k = (int)[[self tabViewItems] count];
        AQTNativeTabItem *item = [[AQTNativeTabItem alloc]
            initWithIdentifier:[NSNumber numberWithInt:k]];
        NSView *v;
        if (hosts && k < (int)[hosts count] &&
            [[hosts objectAtIndex:k] isKindOfClass:[NSView class]])
            v = [[hosts objectAtIndex:k] retain];
        else
            v = [[AQTNativeTabPageView alloc]
                initWithFrame:NSMakeRect(0, 0, 1, 1)];
        [item setLabel:[titles objectAtIndex:k]];
        [item setView:v];
        [v release];
        [self addTabViewItem:item];
        [itemObjects addObject:item];
        [item release];
        changed = YES;
    }
    if (n > 1) {
        items = [self tabViewItems];
        for (i = 0; i < n; i++) {
            AQTNativeTabItem *item = [items objectAtIndex:i];
            NSString *label = [titles objectAtIndex:i];
            if (![[item label] isEqualToString:label]) {
                [item setLabel:label];
                changed = YES;
            }
            if (hosts && i < (int)[hosts count] &&
                [[hosts objectAtIndex:i] isKindOfClass:[NSView class]] &&
                [item view] != [hosts objectAtIndex:i]) {
                [item setView:[hosts objectAtIndex:i]];
                changed = YES;
            }
        }
    }
    if (n > 1) {
        for (i = 0; i < n; i++) {
            BOOL act = (i < (int)[activities count]) &&
                       [[activities objectAtIndex:i] boolValue];
            AQTNativeTabItem *item = [itemObjects objectAtIndex:i];
            if ([item activity] != act) {
                [item setActivity:act];
                changed = YES;
            }
        }
    }
    if (n > 0) {
        if (index < 0) index = 0;
        if (index >= n) index = n - 1;
        if ([self selectedTabViewItem] != [itemObjects objectAtIndex:index]) {
            [self selectTabViewItemAtIndex:index];
            changed = YES;
        }
    }
    updating = NO;
    [self layoutPlusButton];
    if (changed && n > 1)
        [self setNeedsDisplay:YES];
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
        {
            int idx = [self indexOfTabViewItem:it];
            /* On Puma, selecting an item here makes NSTabView notify the
               delegate with the previously selected item, which would
               immediately select it again.  Let the controller switch
               tabs instead; it updates the native selection while the
               updating guard is set. */
            if (barDelegate && idx != NSNotFound)
                [barDelegate tabBar:(AQTTabBarView *)self didSelectTab:idx];
        }
        return;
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
