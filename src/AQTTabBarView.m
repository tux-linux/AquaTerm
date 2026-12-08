#import "AQTTabBarView.h"

static NSString *ellipsis_string(void)
{
    return [NSString stringWithFormat:@"%C", (unichar)0x2026];
}

static NSString *truncate_to_width(NSString *s, float maxW, NSDictionary *attrs)
{
    NSMutableString *t;
    if ([s sizeWithAttributes:attrs].width <= maxW) return s;
    t = [NSMutableString stringWithString:s];
    while ([t length] > 1 &&
           [[t stringByAppendingString:ellipsis_string()] sizeWithAttributes:attrs].width > maxW)
        [t deleteCharactersInRange:NSMakeRange([t length] - 1, 1)];
    return [t stringByAppendingString:ellipsis_string()];
}

/* 10.4 has no +bezierPathWithRoundedRect:xRadius:yRadius:. */
static NSBezierPath *rounded_rect_path(NSRect r, float radius)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    float minx = NSMinX(r), maxx = NSMaxX(r);
    float miny = NSMinY(r), maxy = NSMaxY(r);
    float rad = radius;
    if (rad > (maxx - minx) / 2.0f) rad = (maxx - minx) / 2.0f;
    if (rad > (maxy - miny) / 2.0f) rad = (maxy - miny) / 2.0f;
    if (rad < 0.5f) rad = 0.5f;
    [p moveToPoint:NSMakePoint(minx + rad, miny)];
    [p lineToPoint:NSMakePoint(maxx - rad, miny)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(maxx - rad, miny + rad)
                                  radius:rad startAngle:270.0f endAngle:0.0f];
    [p lineToPoint:NSMakePoint(maxx, maxy - rad)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(maxx - rad, maxy - rad)
                                  radius:rad startAngle:0.0f endAngle:90.0f];
    [p lineToPoint:NSMakePoint(minx + rad, maxy)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(minx + rad, maxy - rad)
                                  radius:rad startAngle:90.0f endAngle:180.0f];
    [p lineToPoint:NSMakePoint(minx, miny + rad)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(minx + rad, miny + rad)
                                  radius:rad startAngle:180.0f endAngle:270.0f];
    [p closePath];
    return p;
}

@implementation AQTTabBarView

- (id)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        titles = [[NSArray alloc] init];
        selectedIndex = 0;
        tabCount = 0;
    }
    return self;
}

- (void)dealloc
{
    [titles release];
    [super dealloc];
}

- (void)setTitles:(NSArray *)t selectedIndex:(int)index
{
    [titles release];
    titles = [t copy];
    selectedIndex = index;
    if (selectedIndex >= (int)[titles count]) selectedIndex = (int)[titles count] - 1;
    if (selectedIndex < 0) selectedIndex = 0;
    [self setNeedsDisplay:YES];
}

- (int)selectedIndex { return selectedIndex; }
- (void)setDelegate:(id<AQTTabBarDelegate>)d { delegate = d; }

- (void)layoutTabs
{
    int n = (int)[titles count];
    float h = NSHeight([self bounds]);
    float w = NSWidth([self bounds]);
    float avail = w - 16.0f - 28.0f;
    float tw = n > 0 ? avail / (float)n : 140.0f;
    float x = 8.0f;
    int i;
    if (tw > 180.0f) tw = 180.0f;
    if (tw < 72.0f) tw = 72.0f;
    tabCount = n > 64 ? 64 : n;
    for (i = 0; i < tabCount; i++) {
        tabRects[i] = NSMakeRect(x, 1.0f, tw - 3.0f, h - 1.0f);
        closeRects[i] = NSMakeRect(x + tw - 18.0f, h / 2.0f - 6.0f, 12.0f, 12.0f);
        x += tw;
    }
    plusRect = NSMakeRect(x + 4.0f, (h - 17.0f) / 2.0f, 21.0f, 17.0f);
}

- (void)drawRect:(NSRect)dirty
{
    NSRect b = [self bounds];
    float h = NSHeight(b);
    int i, k;
    [[NSColor colorWithCalibratedWhite:0.93f alpha:1.0f] set];
    NSRectFill(b);
    for (k = 0; k < 7; k++) {
        float g = 0.93f - 0.013f * (float)k;
        [[NSColor colorWithCalibratedWhite:g alpha:1.0f] set];
        NSRectFill(NSMakeRect(0, h * (float)k / 7.0f, NSWidth(b), h / 7.0f + 1.0f));
    }
    [[NSColor colorWithCalibratedWhite:0.58f alpha:1.0f] set];
    NSRectFill(NSMakeRect(0, 0, NSWidth(b), 1.0f));

    [self layoutTabs];
    for (i = 0; i < tabCount; i++) {
        NSRect r = tabRects[i];
        BOOL sel = (i == selectedIndex);
        NSBezierPath *path = rounded_rect_path(r, 5.0f);
        if (sel) [[NSColor colorWithCalibratedWhite:1.0f alpha:1.0f] set];
        else [[NSColor colorWithCalibratedWhite:0.83f alpha:1.0f] set];
        [path fill];
        if (!sel) {
            [[NSColor colorWithCalibratedWhite:0.72f alpha:1.0f] set];
            NSRectFill(NSMakeRect(r.origin.x, 1.0f, r.size.width, 1.0f));
        }
        {
            NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                [NSFont systemFontOfSize:11.0f], NSFontAttributeName,
                (sel ? [NSColor blackColor] :
                       [NSColor colorWithCalibratedWhite:0.25f alpha:1.0f]),
                NSForegroundColorAttributeName, nil];
            NSString *title = truncate_to_width([titles objectAtIndex:i],
                                                r.size.width - 30.0f, attrs);
            NSSize ts = [title sizeWithAttributes:attrs];
            [title drawAtPoint:NSMakePoint(r.origin.x + 9.0f,
                                           r.origin.y + (r.size.height - ts.height) / 2.0f)
                withAttributes:attrs];
        }
        {
            NSRect cr = closeRects[i];
            [[NSColor colorWithCalibratedWhite:(sel ? 0.35f : 0.52f) alpha:1.0f] set];
            [NSBezierPath setDefaultLineWidth:1.2f];
            [NSBezierPath strokeLineFromPoint:NSMakePoint(cr.origin.x + 3.5f, cr.origin.y + 2.5f)
                                      toPoint:NSMakePoint(cr.origin.x + 8.5f, cr.origin.y + 9.0f)];
            [NSBezierPath strokeLineFromPoint:NSMakePoint(cr.origin.x + 8.5f, cr.origin.y + 2.5f)
                                      toPoint:NSMakePoint(cr.origin.x + 3.5f, cr.origin.y + 9.0f)];
            [NSBezierPath setDefaultLineWidth:1.0f];
        }
    }

    {
        NSBezierPath *p = rounded_rect_path(plusRect, 4.0f);
        [[NSColor colorWithCalibratedWhite:0.80f alpha:1.0f] set];
        [p fill];
        [[NSColor colorWithCalibratedWhite:0.48f alpha:1.0f] set];
        [p setLineWidth:1.0f];
        [p stroke];
        NSRectFill(NSMakeRect(plusRect.origin.x + 6.0f,
                              plusRect.origin.y + plusRect.size.height / 2.0f - 0.5f,
                              plusRect.size.width - 12.0f, 1.0f));
        NSRectFill(NSMakeRect(plusRect.origin.x + plusRect.size.width / 2.0f - 0.5f,
                              plusRect.origin.y + 5.0f,
                              1.0f, plusRect.size.height - 10.0f));
    }
    (void)dirty;
}

- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int i;
    [self layoutTabs];
    if (NSPointInRect(p, plusRect)) {
        if (delegate) [delegate tabBarDidRequestNewTab:self];
        return;
    }
    for (i = 0; i < tabCount; i++) {
        if (NSPointInRect(p, closeRects[i])) {
            if (delegate) [delegate tabBar:self didCloseTab:i];
            return;
        }
        if (NSPointInRect(p, tabRects[i])) {
            if (delegate) [delegate tabBar:self didSelectTab:i];
            return;
        }
    }
    if ([e clickCount] >= 2 && delegate)
        [delegate tabBarDidRequestNewTab:self];
}

- (NSMenu *)menuForEvent:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int i;
    NSMenu *m = [[[NSMenu alloc] initWithTitle:@"Tabs"] autorelease];
    [self layoutTabs];
    for (i = 0; i < tabCount; i++) {
        if (NSPointInRect(p, tabRects[i])) {
            NSMenuItem *it = [[[NSMenuItem alloc] initWithTitle:@"Close Tab"
                action:@selector(closeTabFromMenu:) keyEquivalent:@""] autorelease];
            [it setTarget:self];
            [it setTag:i];
            [m addItem:it];
            return m;
        }
    }
    return nil;
}

- (void)closeTabFromMenu:(id)sender
{
    if (delegate) [delegate tabBar:self didCloseTab:[sender tag]];
}

@end
