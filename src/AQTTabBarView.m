#import "AQTTabBarView.h"
#ifndef AQT_PUMA
#import <Carbon/Carbon.h>
#endif

static NSString *ellipsis_string(void)
{
    return @"...";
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

static void fill_vgradient_color(NSRect r,
                                 float tr, float tg, float tb,
                                 float br, float bg, float bb)
{
    int y;
    int h = (int)r.size.height;
    if (h < 1) return;
    for (y = 0; y < h; y++) {
        float f = (h > 1) ? (float)y / (float)(h - 1) : 0.0f;
        float rr = br + (tr - br) * f;
        float gg = bg + (tg - bg) * f;
        float bl = bb + (tb - bb) * f;
        [[NSColor colorWithCalibratedRed:rr green:gg blue:bl alpha:1.0f] set];
        NSRectFill(NSMakeRect(r.origin.x, r.origin.y + y, r.size.width, 1));
    }
}

#ifdef AQT_PUMA
static void fill_puma_metal(NSRect r)
{
    int y;
    int h = (int)r.size.height;
    fill_vgradient_color(r, 0.82f, 0.82f, 0.84f, 0.62f, 0.62f, 0.64f);
    for (y = 0; y < h; y += 2) {
        [[NSColor colorWithCalibratedWhite:1.0f alpha:0.045f] set];
        NSRectFill(NSMakeRect(r.origin.x, r.origin.y + y, r.size.width, 1.0f));
    }
    [[NSColor colorWithCalibratedWhite:0.35f alpha:0.35f] set];
    NSRectFill(NSMakeRect(r.origin.x, r.origin.y + 1.0f, r.size.width, 1.0f));
}
#endif

static NSBezierPath *top_rounded_path(NSRect r, float radius)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    float minx = NSMinX(r), maxx = NSMaxX(r);
    float miny = NSMinY(r), maxy = NSMaxY(r);
    float rad = radius;
    if (rad > (maxx - minx) / 2.0f) rad = (maxx - minx) / 2.0f;
    if (rad > (maxy - miny) / 2.0f) rad = (maxy - miny) / 2.0f;
    if (rad < 0.5f) rad = 0.5f;
    [p moveToPoint:NSMakePoint(minx, miny)];
    [p lineToPoint:NSMakePoint(maxx, miny)];
    [p lineToPoint:NSMakePoint(maxx, maxy - rad)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(maxx - rad, maxy - rad)
                                  radius:rad startAngle:0.0f endAngle:90.0f];
    [p lineToPoint:NSMakePoint(minx + rad, maxy)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(minx + rad, maxy - rad)
                                  radius:rad startAngle:90.0f endAngle:180.0f];
    [p lineToPoint:NSMakePoint(minx, miny)];
    [p closePath];
    return p;
}

@implementation AQTTabBarView

- (id)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        titles = [[NSArray alloc] init];
        activities = [[NSArray alloc] init];
        selectedIndex = 0;
        tabCount = 0;
    }
    return self;
}

- (void)dealloc
{
    [titles release];
    [activities release];
    [super dealloc];
}

- (void)setTitles:(NSArray *)t selectedIndex:(int)index activities:(NSArray *)a
{
    [titles release];
    titles = [t copy];
    [activities release];
    activities = [a copy];
    selectedIndex = index;
    if (selectedIndex >= (int)[titles count]) selectedIndex = (int)[titles count] - 1;
    if (selectedIndex < 0) selectedIndex = 0;
    [self setNeedsDisplay:YES];
}

- (int)selectedIndex { return selectedIndex; }
- (void)setDelegate:(id<AQTTabBarDelegate>)d { delegate = d; }

- (void)resetCursorRects
{
    [super resetCursorRects];
    [self addCursorRect:[self bounds] cursor:[NSCursor arrowCursor]];
}

- (void)layoutTabs
{
    int n = (int)[titles count];
    float h = NSHeight([self bounds]);
    float w = NSWidth([self bounds]);
    float avail = w - 16.0f - 34.0f;
    float tw = n > 0 ? avail / (float)n : 140.0f;
    float x = 8.0f;
    int i;
    if (tw > 180.0f) tw = 180.0f;
    if (tw < 72.0f) tw = 72.0f;
    tabCount = n > 64 ? 64 : n;
    for (i = 0; i < tabCount; i++) {
        tabRects[i] = NSMakeRect(x, 0.0f, tw - 3.0f, h);
        closeRects[i] = NSMakeRect(x + tw - 20.0f,
                                   ((h - 2.0f) - 12.0f) / 2.0f,
                                   12.0f, 12.0f);
        x += tw;
    }
    plusRect = NSMakeRect(x, 0.0f, 30.0f, h - 2.0f);
}

- (void)drawRect:(NSRect)dirty
{
    NSRect b = [self bounds];
    float h = NSHeight(b);
    int i;

#ifdef AQT_PUMA
    fill_puma_metal(b);
#else
    {
        NSGraphicsContext *gc = [NSGraphicsContext currentContext];
        CGContextRef cg = gc ? (CGContextRef)[gc graphicsPort] : NULL;
        if (cg) {
            HIRect hr;
            HIThemeBackgroundDrawInfo info;
            hr.origin.x = NSMinX(b);
            hr.origin.y = NSMinY(b);
            hr.size.width = NSWidth(b);
            hr.size.height = NSHeight(b);
            info.version = 0;
            info.state = kThemeStateActive;
            info.kind = kThemeBackgroundMetal;
            HIThemeDrawBackground(&hr, &info, cg, kHIThemeOrientationNormal);
        } else {
            [[NSColor colorWithCalibratedWhite:0.76f alpha:1.0f] set];
            NSRectFill(b);
        }
    }
#endif
    [[NSColor colorWithCalibratedWhite:0.95f alpha:0.75f] set];
    NSRectFillUsingOperation(NSMakeRect(0, h - 1.0f, NSWidth(b), 1.0f),
                             NSCompositeSourceOver);
    [[NSColor colorWithCalibratedWhite:0.42f alpha:1.0f] set];
    NSRectFill(NSMakeRect(0, 0, NSWidth(b), 1.0f));

    [self layoutTabs];
    for (i = 0; i < tabCount; i++) {
        BOOL sel = (i == selectedIndex);
        BOOL act = (i < (int)[activities count]) &&
                   [[activities objectAtIndex:i] boolValue];
        NSRect hit = tabRects[i];
        NSRect r = NSMakeRect(hit.origin.x, sel ? 0.0f : 8.0f,
                              hit.size.width, sel ? h - 2.0f : h - 10.0f);
        NSBezierPath *path = top_rounded_path(r, 6.5f);

        [NSGraphicsContext saveGraphicsState];
        [path addClip];
#ifdef AQT_PUMA
        if (sel)
            fill_vgradient_color(r, 0.48f, 0.73f, 1.00f, 0.10f, 0.36f, 0.88f);
        else
            fill_vgradient_color(r, 0.90f, 0.90f, 0.91f, 0.66f, 0.66f, 0.68f);
#else
        if (sel)
            fill_vgradient_color(r, 0.99f, 1.00f, 1.00f, 0.89f, 0.93f, 0.98f);
        else
            fill_vgradient_color(r, 0.84f, 0.84f, 0.85f, 0.56f, 0.56f, 0.56f);
#endif

        [[NSColor colorWithCalibratedWhite:1.0f alpha:(sel ? 0.85f : 0.35f)] set];
        NSRectFillUsingOperation(NSMakeRect(r.origin.x + 1.0f,
                                            r.origin.y + r.size.height - 2.0f,
                                            r.size.width - 2.0f, 1.0f),
                                 NSCompositeSourceOver);
        if (sel) {
            [[NSColor colorWithCalibratedWhite:1.0f alpha:0.55f] set];
            NSRectFillUsingOperation(NSMakeRect(r.origin.x + 2.0f,
                                                r.origin.y + r.size.height - 5.0f,
                                                r.size.width - 4.0f, 2.0f),
                                     NSCompositeSourceOver);
            [[NSColor colorWithCalibratedWhite:1.0f alpha:1.0f] set];
            NSRectFill(NSMakeRect(r.origin.x + 1.0f, 0.0f,
                                  r.size.width - 2.0f, 2.0f));
        }
        [NSGraphicsContext restoreGraphicsState];

#ifdef AQT_PUMA
        if (sel)
            [[NSColor colorWithCalibratedRed:0.08f green:0.28f blue:0.72f
                                       alpha:1.0f] set];
        else
            [[NSColor colorWithCalibratedWhite:0.50f alpha:1.0f] set];
#else
        [[NSColor colorWithCalibratedWhite:(sel ? 0.42f : 0.56f) alpha:1.0f] set];
#endif
        [path setLineWidth:1.0f];
        [path stroke];

        if (!sel) {
            int fy;
            for (fy = 0; fy <= 8; fy++) {
                float a = (float)fy / 8.0f;
                [[NSColor colorWithCalibratedRed:0.56f green:0.56f
                                           blue:0.56f alpha:a] set];
                NSRectFillUsingOperation(NSMakeRect(hit.origin.x, (float)fy,
                                                    hit.size.width, 1.0f),
                                         NSCompositeSourceOver);
            }
            if (act) {
                NSRect dr = NSMakeRect(r.origin.x + 6.0f,
                                       (h - 2.0f) / 2.0f - 2.5f, 5.0f, 5.0f);
                [[NSColor colorWithCalibratedWhite:0.45f alpha:1.0f] set];
                [[NSBezierPath bezierPathWithOvalInRect:dr] fill];
            }
        }

        {
            NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                (sel ? [NSFont boldSystemFontOfSize:11.0f]
                     : [NSFont systemFontOfSize:11.0f]), NSFontAttributeName,
#ifdef AQT_PUMA
                (sel ? [NSColor whiteColor]
                     : [NSColor colorWithCalibratedWhite:0.22f alpha:1.0f]),
#else
                (sel ? [NSColor blackColor]
                     : [NSColor colorWithCalibratedWhite:0.24f alpha:1.0f]),
#endif
                NSForegroundColorAttributeName, nil];
            float tx = r.origin.x + 9.0f;
            float avail = r.size.width - 30.0f;
            NSString *title;
            NSSize ts;
            if (act && !sel) {
                tx += 9.0f;
                avail -= 9.0f;
            }
            title = truncate_to_width([titles objectAtIndex:i], avail, attrs);
            ts = [title sizeWithAttributes:attrs];
            [title drawAtPoint:NSMakePoint(tx,
                                           ((h - 2.0f) - ts.height) / 2.0f)
                withAttributes:attrs];
        }

        {
            NSRect cr = closeRects[i];
#ifdef AQT_PUMA
            [[NSColor colorWithCalibratedWhite:(sel ? 1.0f : 0.46f)
                                        alpha:(sel ? 0.9f : 1.0f)] set];
#else
            [[NSColor colorWithCalibratedWhite:(sel ? 0.34f : 0.52f)
                                        alpha:1.0f] set];
#endif
            [NSBezierPath setDefaultLineWidth:1.2f];
            [NSBezierPath strokeLineFromPoint:NSMakePoint(cr.origin.x + 3.5f, cr.origin.y + 2.5f)
                                      toPoint:NSMakePoint(cr.origin.x + 8.5f, cr.origin.y + 9.0f)];
            [NSBezierPath strokeLineFromPoint:NSMakePoint(cr.origin.x + 8.5f, cr.origin.y + 2.5f)
                                      toPoint:NSMakePoint(cr.origin.x + 3.5f, cr.origin.y + 9.0f)];
            [NSBezierPath setDefaultLineWidth:1.0f];
        }
    }

    {
#ifdef AQT_PUMA
        NSRect pr = NSMakeRect(NSMidX(plusRect) - 8.0f,
                               NSMidY(plusRect) - 8.0f, 16.0f, 16.0f);
        NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:pr];
        [NSGraphicsContext saveGraphicsState];
        [p addClip];
        fill_vgradient_color(pr, 0.58f, 0.80f, 1.00f, 0.06f, 0.32f, 0.86f);
        [[NSColor colorWithCalibratedWhite:1.0f alpha:0.45f] set];
        NSRectFill(NSMakeRect(pr.origin.x + 4.0f,
                              pr.origin.y + pr.size.height - 4.0f,
                              pr.size.width - 8.0f, 1.0f));
        [NSGraphicsContext restoreGraphicsState];
        [[NSColor colorWithCalibratedRed:0.04f green:0.22f blue:0.62f
                                   alpha:1.0f] set];
        [p setLineWidth:1.0f];
        [p stroke];
        [[NSColor whiteColor] set];
        [NSBezierPath setDefaultLineWidth:1.6f];
        [NSBezierPath strokeLineFromPoint:NSMakePoint(NSMidX(pr) - 3.0f, NSMidY(pr))
                                  toPoint:NSMakePoint(NSMidX(pr) + 3.0f, NSMidY(pr))];
        [NSBezierPath strokeLineFromPoint:NSMakePoint(NSMidX(pr), NSMidY(pr) - 3.0f)
                                  toPoint:NSMakePoint(NSMidX(pr), NSMidY(pr) + 3.0f)];
        [NSBezierPath setDefaultLineWidth:1.0f];
#else
        NSBezierPath *p = top_rounded_path(plusRect, 6.5f);
        [NSGraphicsContext saveGraphicsState];
        [p addClip];
        fill_vgradient_color(plusRect, 0.84f, 0.84f, 0.85f, 0.56f, 0.56f, 0.56f);
        [NSGraphicsContext restoreGraphicsState];
        [[NSColor colorWithCalibratedWhite:0.56f alpha:1.0f] set];
        [p setLineWidth:1.0f];
        [p stroke];
        [[NSColor colorWithCalibratedWhite:0.30f alpha:1.0f] set];
        NSRectFill(NSMakeRect(plusRect.origin.x + 8.0f,
                              plusRect.origin.y + plusRect.size.height / 2.0f - 0.5f,
                              plusRect.size.width - 16.0f, 1.0f));
        NSRectFill(NSMakeRect(plusRect.origin.x + plusRect.size.width / 2.0f - 0.5f,
                              plusRect.origin.y + 6.0f,
                              1.0f, plusRect.size.height - 12.0f));
#endif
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
