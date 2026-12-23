#import "AQTTerminalView.h"
#import "AQTSession.h"
#import "AQTTheme.h"
#import "AQTConfig.h"
#import "AQTCompat.h"
#import <math.h>
#import <stdlib.h>
#ifdef AQT_PUMA
#import <ApplicationServices/ApplicationServices.h>
#endif

static NSCursor *header_cursor(void)
{
#ifdef AQT_PUMA
    return [NSCursor arrowCursor];
#else
    return [NSCursor openHandCursor];
#endif
}

static NSFont *make_mono_font(NSString *name, float size, BOOL bold)
{
    NSFont *f = nil;
    if (name && [name length]) f = [NSFont fontWithName:name size:size];
    if (!f && name && [name length]) {
        f = [[NSFontManager sharedFontManager] fontWithFamily:name
                                                      traits:0
                                                      weight:5
                                                        size:size];
    }
    if (!f) f = [NSFont userFixedPitchFontOfSize:size];
    if (!f) f = [NSFont systemFontOfSize:size];
    if (bold && f) {
        NSFont *b = [[NSFontManager sharedFontManager]
                        convertFont:f toHaveTrait:NSBoldFontMask];
        if (b) f = b;
    }
    return f;
}

#ifdef AQT_PUMA
/* Quartz uses the unhinted Monaco advance (6.6pt at 11pt), while AppKit's
   cell grid is rounded to 7pt.  Measure the Quartz advance once so text
   runs can be spaced to land exactly on the character grid. */
static float cg_mono_advance(NSFont *f)
{
    unsigned char data[16];
    CGColorSpaceRef cs;
    CGContextRef c;
    float adv = 0.0f;
    if (!f) return 0.0f;
    cs = CGColorSpaceCreateDeviceGray();
    if (!cs) return 0.0f;
    c = CGBitmapContextCreate(data, 8, 8, 8, 8, cs, kCGImageAlphaNone);
    if (c) {
        CGContextSetTextMatrix(c, CGAffineTransformMake(1, 0, 0, 1, 0, 0));
        CGContextSelectFont(c, [[f fontName] UTF8String], [f pointSize],
                            kCGEncodingMacRoman);
        CGContextShowTextAtPoint(c, 0.0f, 0.0f, "M", 1);
        adv = CGContextGetTextPosition(c).x;
        CGContextRelease(c);
    }
    CGColorSpaceRelease(cs);
    if (adv <= 0.0f) adv = [f pointSize] * 0.6f;
    return adv;
}
#endif

@interface AQTTerminalView (Private)
- (void)rebuildFonts;
- (void)recalcMetrics;
- (void)updateGridSize;
- (void)startTimers;
- (void)stopTimers;
- (void)scheduleDraw;
- (void)drawTick:(NSTimer *)t;
- (void)blinkTick:(NSTimer *)t;
- (void)prefsChanged:(NSNotification *)n;
- (int)maxScrollOffset;
- (void)scrollToLine:(int)o;
- (BOOL)selectionRangeForSeq:(uint64_t)seq start:(int *)sp end:(int *)ep;
- (NSColor *)cellBackground:(AQTCell *)c selected:(BOOL)sel;
- (NSColor *)cellForeground:(AQTCell *)c selected:(BOOL)sel;
- (NSDictionary *)attributesForFont:(NSFont *)f color:(NSColor *)fg
                              attrs:(uint16_t)a;
- (BOOL)cellForPoint:(NSPoint)p row:(int *)row col:(int *)col;
- (uint64_t)seqAtRow:(int)row;
- (uint32_t)linkAtRow:(int)row col:(int)col;
- (void)sendMouse:(int)button row:(int)row col:(int)col press:(BOOL)press
            motion:(BOOL)motion;
- (void)startSelectionAtRow:(int)row col:(int)col;
- (void)extendSelectionToRow:(int)row col:(int)col;
- (int)modifierNumber:(unsigned)flags;
- (void)sendArrow:(char)final flags:(unsigned)flags;
- (void)sendTilde:(int)code flags:(unsigned)flags;
- (void)sendFunction:(int)n flags:(unsigned)flags;
- (float)topInset;
- (float)scrollbarWidth;
- (void)updateScroller;
- (NSRect)rowRect:(int)row;
- (int)markDirtyRows;
- (void)markCursorRow;
- (void)scrollerChanged:(NSScroller *)s;
- (BOOL)pointInHeader:(NSPoint)p;
- (void)updateTrackingRect;
- (void)updateCursorForPoint:(NSPoint)p;
- (BOOL)hasMarkedText;
@end

@implementation AQTTerminalView

- (id)initWithFrame:(NSRect)frame session:(AQTSession *)s
           delegate:(id<AQTTerminalViewDelegate>)d
{
    id defs;
    NSString *tn;
    NSString *fn;
    float fs;
    self = [super initWithFrame:frame];
    if (!self) return nil;
    defs = AQTUserDefaults();
    tn = [defs stringForKey:@"AQTThemeName"];
    fn = [defs stringForKey:@"AQTFontName"];
    fs = [defs floatForKey:@"AQTFontSize"];
    session = [s retain];
    delegate = d;
    theme = [[AQTTheme themeNamed:(tn ? tn : @"Light")] retain];
    if (fs < 6.0f) fs = 11.0f;
    fontSize = fs;
    fontWeightBold = [[defs stringForKey:@"AQTFontWeight"] isEqualToString:@"Bold"];
    lineSpacing = [defs floatForKey:@"AQTLineSpacing"];
    letterSpacing = [defs floatForKey:@"AQTLetterSpacing"];
    font = [make_mono_font(fn ? fn : @"Monaco", fs, fontWeightBold) retain];
    optionAsMeta = [defs boolForKey:@"AQTOptionAsMeta"];
    cellW = 7.0f;
    cellH = 13.0f;
    cols = rows = 0;
    scrollOffset = 0;
    lastAppended = 0;
    selAnchorSeq = selHeadSeq = 0;
    caretOn = YES;
    focused = NO;
    hasTracking = NO;
    markedText = nil;
    dropHighlight = NO;
    paneDragging = NO;
    cursorOutside = NO;
    lastCursorRow = lastCursorCol = -1;
    [self setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [self registerForDraggedTypes:[NSArray arrayWithObject:NSFilenamesPboardType]];
    [self rebuildFonts];
    [self recalcMetrics];
    {
        float sbw = [NSScroller scrollerWidthForControlSize:NSSmallControlSize];
        scroller = [[NSScroller alloc] initWithFrame:
            NSMakeRect(NSWidth([self bounds]) - sbw, 0, sbw, NSHeight([self bounds]))];
        [scroller setAutoresizingMask:NSViewMinXMargin];
        [scroller setControlSize:NSSmallControlSize];
#ifndef AQT_PUMA
        [scroller setControlTint:NSGraphiteControlTint];
#endif
        [scroller setArrowsPosition:NSScrollerArrowsNone];
        [scroller setTarget:self];
        [scroller setAction:@selector(scrollerChanged:)];
        [scroller setContinuous:YES];
        [scroller setEnabled:YES];
        [self addSubview:scroller];
    }
    [session setDelegate:(id)self];
    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(prefsChanged:)
        name:@"AQTPreferencesChanged" object:nil];
    return self;
}

- (float)topInset
{
    return ([[self superview] isKindOfClass:[NSSplitView class]]) ? 14.0f : 0.0f;
}

- (float)scrollbarWidth
{
    return [NSScroller scrollerWidthForControlSize:NSSmallControlSize];
}

- (void)refreshLayout
{
    [self updateGridSize];
    if (session) [session resizeCols:cols rows:rows];
    [self updateScroller];
    if ([self window]) [[self window] invalidateCursorRectsForView:self];
    [self setNeedsDisplay:YES];
}

- (void)resetCursorRects
{
    NSRect b = [self bounds];
    float inset = [self topInset];
    float sbw = [self scrollbarWidth];
    [super resetCursorRects];
    [self addCursorRect:NSMakeRect(0, 0, NSWidth(b) - sbw, NSHeight(b) - inset)
                 cursor:[NSCursor IBeamCursor]];
    [self addCursorRect:NSMakeRect(NSWidth(b) - sbw, 0, sbw, NSHeight(b) - inset)
                 cursor:[NSCursor arrowCursor]];
    if (inset > 0.0f) {
        [self addCursorRect:NSMakeRect(0, NSHeight(b) - inset,
                                       NSWidth(b), inset)
                     cursor:header_cursor()];
    }
}

- (void)updateCursorNow
{
    NSWindow *w = [self window];
    NSPoint screen, win, p;
    NSRect b = [self bounds];
    if (!w || ![w isKeyWindow]) return;
    [w invalidateCursorRectsForView:self];
    screen = [NSEvent mouseLocation];
    win = [w convertScreenToBase:screen];
    p = [self convertPoint:win fromView:nil];
    if (!NSPointInRect(p, b)) return;
    [self updateCursorForPoint:p];
}

- (void)updateCursorForPoint:(NSPoint)p
{
    NSRect b = [self bounds];
    if ([self pointInHeader:p]) {
        [header_cursor() set];
    } else if (p.x < NSWidth(b) - [self scrollbarWidth]) {
        [[NSCursor IBeamCursor] set];
    } else {
        [[NSCursor arrowCursor] set];
    }
}

- (void)updateTrackingRect
{
    if (![self window]) return;
    if (hasTracking) {
        [self removeTrackingRect:trackingTag];
        hasTracking = NO;
    }
    trackingTag = [self addTrackingRect:[self bounds]
                                 owner:self userData:NULL assumeInside:NO];
    hasTracking = YES;
}

- (void)mouseEntered:(NSEvent *)e
{
    (void)e;
    cursorOutside = NO;
    [self updateCursorNow];
}

- (void)mouseExited:(NSEvent *)e
{
    (void)e;
    cursorOutside = YES;
    [[NSCursor arrowCursor] set];
}

- (void)viewDidMoveToSuperview
{
    [super viewDidMoveToSuperview];
    if (session) [self refreshLayout];
}

- (void)setDropHighlight:(BOOL)on
{
    if (dropHighlight == on) return;
    dropHighlight = on;
    [self setNeedsDisplay:YES];
}

- (void)takeSession:(AQTSession *)s
{
    if (!s || s == session) return;
    [session setDelegate:nil];
    [session release];
    session = [s retain];
    [session setDelegate:(id)self];
    scrollOffset = 0;
    lastAppended = [session screen]->appended;
    selAnchorSeq = selHeadSeq = 0;
    [self refreshLayout];
}

- (void)rebuildFonts
{
    NSFontManager *fm = [NSFontManager sharedFontManager];
    [boldFont release];
    [italicFont release];
    [boldItalicFont release];
    boldFont = [[fm convertFont:font toHaveTrait:NSBoldFontMask] retain];
    italicFont = [[fm convertFont:font toHaveTrait:NSItalicFontMask] retain];
    boldItalicFont = [[fm convertFont:boldFont toHaveTrait:NSItalicFontMask] retain];
    if (!boldFont) boldFont = [font retain];
    if (!italicFont) italicFont = [font retain];
    if (!boldItalicFont) boldItalicFont = [boldFont retain];
}

- (void)recalcMetrics
{
    NSDictionary *attrs;
    float w, h;
    attrs = [NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
    w = [@"M" sizeWithAttributes:attrs].width;
    if (w < 1.0f) w = 7.0f;
    cellW = floor(w + 0.5f + letterSpacing);
    if (cellW < 4.0f) cellW = 4.0f;
#ifdef AQT_PUMA
    cgCharSpacing = cellW - cg_mono_advance(font);
#endif
    h = [font ascender] - [font descender];
    cellH = ceil(h) + lineSpacing;
    if (cellH < 8.0f) cellH = 8.0f;
    [self updateGridSize];
}

- (void)updateGridSize
{
    NSRect b = [self bounds];
    float inset = [self topInset];
    float sbw = [self scrollbarWidth];
    int nc = (int)floor((NSWidth(b) - 8.0f - sbw) / cellW);
    int nr = (int)floor((NSHeight(b) - 8.0f - inset) / cellH);
    if (nc < 2) nc = 2;
    if (nr < 2) nr = 2;
    if (scroller) {
        [scroller setFrame:NSMakeRect(NSWidth(b) - sbw, 0, sbw,
                                      NSHeight(b) - inset)];
    }
    if (nc == cols && nr == rows) {
        [self updateScroller];
        return;
    }
    cols = nc; rows = nr;
    if (session) [session resizeCols:cols rows:rows];
    scrollOffset = 0;
    if (session) lastAppended = [session screen]->appended;
    [self updateScroller];
    [self setNeedsDisplay:YES];
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    [self updateGridSize];
    [self updateTrackingRect];
    if ([self window]) [[self window] invalidateCursorRectsForView:self];
    [self setNeedsDisplay:YES];
}

- (void)updateScroller
{
    int maxOff = [self maxScrollOffset];
    int count = session ? [session screen]->count : 0;
    float v = 0.0f, prop = 1.0f;
    if (!scroller) return;
    if (maxOff > 0 && count > 0) {
        prop = (float)rows / (float)count;
        if (prop > 1.0f) prop = 1.0f;
        if (prop < 0.05f) prop = 0.05f;
        /* scrollOffset is 0 at the live bottom; NSScroller is 0 at the top. */
        v = 1.0f - (float)scrollOffset / (float)maxOff;
    }
    if (!scrollerValid || v != scrollerValue || prop != scrollerProp) {
        scrollerValue = v;
        scrollerProp = prop;
        scrollerValid = YES;
        [scroller setFloatValue:v knobProportion:prop];
    }
}

- (NSRect)rowRect:(int)row
{
    NSRect b = [self bounds];
    float y = NSHeight(b) - 4.0f - [self topInset]
              - (float)(row + 1) * cellH;
    return NSMakeRect(0.0f, y, NSWidth(b), cellH);
}

- (void)markCursorRow
{
    AQTScreen *s;
    if (!session || scrollOffset != 0) return;
    s = [session screen];
    if (s->cursorRow >= 0 && s->cursorRow < rows)
        [self setNeedsDisplayInRect:[self rowRect:s->cursorRow]];
}

- (int)markDirtyRows
{
    AQTScreen *s;
    int r;
    BOOL any = NO;
    if (!session) return 0;
    s = [session screen];
    if (scrollOffset != 0 || s->appended != lastAppended) {
        [self setNeedsDisplay:YES];
        return 2;
    }
    if (lastCursorRow >= 0 && lastCursorRow < rows &&
        lastCursorRow != s->cursorRow) {
        [self setNeedsDisplayInRect:[self rowRect:lastCursorRow]];
        any = YES;
    }
    for (r = 0; r < rows; r++) {
        AQTLine *line = aqt_screen_visible_line(s, 0, r);
        if (line && line->dirty) {
            [self setNeedsDisplayInRect:[self rowRect:r]];
            any = YES;
        }
    }
    if (s->cursorRow >= 0 && s->cursorRow < rows) {
        [self setNeedsDisplayInRect:[self rowRect:s->cursorRow]];
        any = YES;
    }
    return any ? 1 : 0;
}

- (void)scrollerChanged:(NSScroller *)s
{
    int maxOff = [self maxScrollOffset];
    float v = [s floatValue];
    if (v < 0.0f) v = 0.0f;
    if (v > 1.0f) v = 1.0f;
    [self scrollToLine:(int)((1.0f - v) * (float)maxOff + 0.5f)];
}

- (AQTSession *)session { return session; }

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopTimers];
    if (session) {
        [session setDelegate:nil];
        [session stop];
        [session release];
    }
    [theme release];
    [scroller release];
    [font release];
    [boldFont release];
    [italicFont release];
    [boldItalicFont release];
    [markedText release];
    [super dealloc];
}

- (void)scheduleDraw
{
    if (drawTimer || ![self window]) return;
    drawTimer = [[NSTimer timerWithTimeInterval:(1.0 / 30.0)
        target:self selector:@selector(drawTick:) userInfo:nil repeats:NO] retain];
    [[NSRunLoop currentRunLoop] addTimer:drawTimer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:drawTimer forMode:NSEventTrackingRunLoopMode];
}

- (void)startTimers
{
    if (pendingDraw) [self scheduleDraw];
    if (!blinkTimer) {
        blinkTimer = [[NSTimer timerWithTimeInterval:0.5
            target:self selector:@selector(blinkTick:) userInfo:nil repeats:YES] retain];
        [[NSRunLoop currentRunLoop] addTimer:blinkTimer forMode:NSDefaultRunLoopMode];
        [[NSRunLoop currentRunLoop] addTimer:blinkTimer forMode:NSEventTrackingRunLoopMode];
    }
}

- (void)stopTimers
{
    [drawTimer invalidate];
    [drawTimer release];
    drawTimer = nil;
    [blinkTimer invalidate];
    [blinkTimer release];
    blinkTimer = nil;
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if ([self window]) {
        [self startTimers];
        [self updateTrackingRect];
        [[self window] setAcceptsMouseMovedEvents:YES];
        [self performSelector:@selector(updateCursorNow)
                   withObject:nil afterDelay:0.2];
    }
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
    if (!newWindow) {
        [self stopTimers];
        if (hasTracking) {
            [self removeTrackingRect:trackingTag];
            hasTracking = NO;
        }
    }
    [super viewWillMoveToWindow:newWindow];
}

- (void)drawTick:(NSTimer *)t
{
    (void)t;
    if (pendingDraw) {
        pendingDraw = NO;
        [self markDirtyRows];
        [self displayIfNeeded];
    }
    [drawTimer invalidate];
    [drawTimer release];
    drawTimer = nil;
}

- (void)blinkTick:(NSTimer *)t
{
    AQTVT *vt;
    (void)t;
    if (!focused || !blinkEnabled) return;
    vt = session ? [session vtPtr] : NULL;
    if (!vt || !vt->cursorVisible) return;
    caretOn = !caretOn;
    [self markCursorRow];
}

- (void)setTheme:(AQTTheme *)t
{
    if (t == theme) return;
    [theme autorelease];
    theme = [t retain];
    [self setNeedsDisplay:YES];
}

- (void)setFont:(NSFont *)f
{
    if (!f) return;
    [font autorelease];
    font = [f retain];
    fontSize = [f pointSize];
    [self rebuildFonts];
    [self recalcMetrics];
    [self setNeedsDisplay:YES];
}

- (void)applyPreferences
{
    id defs = AQTUserDefaults();
    NSString *tn = [defs stringForKey:@"AQTThemeName"];
    NSString *fn = [defs stringForKey:@"AQTFontName"];
    NSString *fw = [defs stringForKey:@"AQTFontWeight"];
    float fs = [defs floatForKey:@"AQTFontSize"];
    float ls = [defs floatForKey:@"AQTLineSpacing"];
    float lsp = [defs floatForKey:@"AQTLetterSpacing"];
    BOOL bold = [fw isEqualToString:@"Bold"];
    AQTTheme *t;
    if (fs < 6.0f) fs = 11.0f;
    optionAsMeta = [defs boolForKey:@"AQTOptionAsMeta"];
    t = [AQTTheme themeNamed:(tn ? tn : @"Light")];
    if (![[t name] isEqualToString:[theme name]]) [self setTheme:t];
    if (!fn) fn = @"Monaco";
    if (bold != fontWeightBold || ls != lineSpacing || lsp != letterSpacing ||
        ![[font familyName] isEqualToString:fn] ||
        fabs([font pointSize] - fs) > 0.01f) {
        fontWeightBold = bold;
        lineSpacing = ls;
        letterSpacing = lsp;
        [self setFont:make_mono_font(fn, fs, bold)];
    }
    [self setNeedsDisplay:YES];
}

- (void)prefsChanged:(NSNotification *)n
{
    (void)n;
    [self applyPreferences];
}


- (void)sessionDidUpdate:(AQTSession *)s
{
    (void)s;
    if (fastDrawUntil > CFAbsoluteTimeGetCurrent()) {
        int changed = [self markDirtyRows];
        if (changed == 1) {
            pendingDraw = NO;
            [self displayIfNeeded];
        } else {
            pendingDraw = (changed == 2);
            if (pendingDraw) [self scheduleDraw];
        }
    } else {
        pendingDraw = YES;
        [self scheduleDraw];
    }
}

- (void)sessionDidProduceOutput:(AQTSession *)s
{
    (void)s;
    if (delegate) [delegate terminalViewDidProduceOutput:self];
}

- (void)session:(AQTSession *)s didSetTitle:(NSString *)t
{
    (void)s;
    [self setNeedsDisplay:YES];
    if (delegate) [delegate terminalView:self didChangeTitle:t];
}

- (void)sessionDidExit:(AQTSession *)s
{
    (void)s;
    pendingDraw = YES;
    [self scheduleDraw];
    if (delegate) [delegate terminalViewDidExit:self];
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
- (BOOL)isOpaque { return YES; }

- (BOOL)becomeFirstResponder
{
    BOOL ok = [super becomeFirstResponder];
    if (ok) {
        focused = YES;
        caretOn = YES;
        if (session && [session isAlive] && [session vtPtr]->focusEvents &&
            [[self window] isKeyWindow])
            [session writeBytes:"\033[I" length:3];
        if (delegate) [delegate terminalViewDidBecomeActive:self];
        [self setNeedsDisplay:YES];
    }
    return ok;
}

- (BOOL)resignFirstResponder
{
    if (focused && session && [session isAlive] && [session vtPtr]->focusEvents &&
        [[self window] isKeyWindow])
        [session writeBytes:"\033[O" length:3];
    focused = NO;
    [self setNeedsDisplay:YES];
    return [super resignFirstResponder];
}

- (void)focusChanged:(BOOL)flag
{
    if (!focused || !session || ![session isAlive]) return;
    if ([session vtPtr]->focusEvents)
        [session writeBytes:(flag ? "\033[I" : "\033[O") length:3];
    if (flag) caretOn = YES;
    [self setNeedsDisplay:YES];
}

- (void)sendString:(NSString *)s
{
    if (session) [session writeString:s];
}

- (int)maxScrollOffset
{
    int n;
    if (!session) return 0;
    n = [session screen]->count - [session screen]->rows;
    return n < 0 ? 0 : n;
}

- (void)scrollToLine:(int)o
{
    int max = [self maxScrollOffset];
    if (o < 0) o = 0;
    if (o > max) o = max;
    scrollOffset = o;
    if (session) lastAppended = [session screen]->appended;
    [self updateScroller];
    [self setNeedsDisplay:YES];
}

- (void)scrollByLines:(int)n
{
    [self scrollToLine:scrollOffset + n];
}

- (void)fontBigger:(id)sender
{
    (void)sender;
    if (fontSize < 28.0f)
        [self setFont:make_mono_font([font familyName], fontSize + 1.0f,
                                     fontWeightBold)];
}

- (void)fontSmaller:(id)sender
{
    (void)sender;
    if (fontSize > 6.0f)
        [self setFont:make_mono_font([font familyName], fontSize - 1.0f,
                                     fontWeightBold)];
}

- (void)fontReset:(id)sender
{
    (void)sender;
    [self setFont:make_mono_font([font familyName], 11.0f, fontWeightBold)];
}

- (void)clearBuffer:(id)sender
{
    (void)sender;
    [session clearScreenAndScrollback];
    scrollOffset = 0;
    [self setNeedsDisplay:YES];
}

- (BOOL)hasSelection
{
    return selAnchorSeq != 0 &&
           (selAnchorSeq != selHeadSeq || selAnchorCol != selHeadCol);
}

- (NSString *)selectedText
{
    char *c;
    NSString *s;
    if (![self hasSelection] || !session) return nil;
    c = aqt_screen_copy_selection([session screen], selAnchorSeq, selAnchorCol,
                                  selHeadSeq, selHeadCol);
    if (!c) return nil;
    s = [NSString stringWithUTF8String:c];
    free(c);
    return s;
}

- (void)copy:(id)sender
{
    NSString *s = [self selectedText];
    (void)sender;
    if (!s || ![s length]) return;
    [[NSPasteboard generalPasteboard] declareTypes:
        [NSArray arrayWithObject:NSStringPboardType] owner:nil];
    [[NSPasteboard generalPasteboard] setString:s forType:NSStringPboardType];
}

- (void)paste:(id)sender
{
    NSString *s;
    NSMutableString *norm;
    unichar *buf;
    unsigned int i, j, len;
    AQTVT *vt;
    (void)sender;
    s = [[NSPasteboard generalPasteboard] stringForType:NSStringPboardType];
    if (!s) return;
    len = [s length];
    buf = (unichar *)malloc(((size_t)len + 1) * sizeof(unichar));
    if (!buf) return;
    j = 0;
    for (i = 0; i < len; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '\r') {
            buf[j++] = '\r';
            if (i + 1 < len && [s characterAtIndex:(i + 1)] == '\n') i++;
        } else if (c == '\n') {
            buf[j++] = '\r';
        } else {
            buf[j++] = c;
        }
    }
    norm = [NSMutableString stringWithCharacters:buf length:j];
    free(buf);
    vt = [session vtPtr];
    if (vt->bracketedPaste) [session writeString:@"\033[200~"];
    [session writeString:norm];
    if (vt->bracketedPaste) [session writeString:@"\033[201~"];
    [self scrollToLine:0];
}

- (void)selectAll:(id)sender
{
    AQTScreen *s;
    AQTLine *first, *last;
    (void)sender;
    if (!session) return;
    s = [session screen];
    first = aqt_screen_line_at(s, 0);
    last = aqt_screen_line_at(s, s->count - 1);
    if (!first || !last) return;
    selAnchorSeq = first->seq; selAnchorCol = 0;
    selHeadSeq = last->seq; selHeadCol = s->cols - 1;
    [self setNeedsDisplay:YES];
}

- (BOOL)selectionRangeForSeq:(uint64_t)seq start:(int *)sp end:(int *)ep
{
    uint64_t lo, hi;
    int lc, hc, s, e;
    if (![self hasSelection]) return NO;
    lo = selAnchorSeq; lc = selAnchorCol;
    hi = selHeadSeq; hc = selHeadCol;
    if (lo > hi || (lo == hi && lc > hc)) {
        uint64_t ts = lo; int tc = lc;
        lo = hi; lc = hc; hi = ts; hc = tc;
    }
    if (seq < lo || seq > hi) return NO;
    s = (seq == lo) ? lc : 0;
    e = (seq == hi) ? hc : cols - 1;
    if (lo == hi) {
        s = lc < hc ? lc : hc;
        e = lc < hc ? hc : lc;
    }
    if (s < 0) s = 0;
    if (e > cols - 1) e = cols - 1;
    *sp = s; *ep = e;
    return YES;
}

static BOOL is_graphic_char(uint16_t ch)
{
    return (ch >= 0x2500 && ch <= 0x259F) ||
           (ch >= 0x23BA && ch <= 0x23BD) ||
           (ch >= 0x2800 && ch <= 0x28FF);
}

static void hseg(NSRect r, float x1, float x2, float y, float t, NSColor *c)
{
    NSRect l;
    l.origin.x = r.origin.x + x1;
    l.origin.y = r.origin.y + y - t / 2.0f;
    l.size.width = x2 - x1;
    l.size.height = t;
    [c set];
    NSRectFill(l);
}

static void vseg(NSRect r, float x, float y1, float y2, float t, NSColor *c)
{
    NSRect l;
    l.origin.x = r.origin.x + x - t / 2.0f;
    l.origin.y = r.origin.y + y1;
    l.size.width = t;
    l.size.height = y2 - y1;
    [c set];
    NSRectFill(l);
}

static void fill_part(NSRect r, float x, float y, float w, float h, NSColor *c)
{
    NSRect l;
    l.origin.x = r.origin.x + x;
    l.origin.y = r.origin.y + y;
    l.size.width = w;
    l.size.height = h;
    [c set];
    NSRectFill(l);
}

static void draw_box_char(uint16_t ch, NSRect r, NSColor *c)
{
    float w = r.size.width, h = r.size.height;
    float cx = w / 2.0f, cy = h / 2.0f;
    float t = 1.0f;
    BOOL heavy = NO;

    if (ch >= 0x2800 && ch <= 0x28FF) {
        unsigned int bits = (unsigned int)(ch - 0x2800);
        float dw = w / 4.0f, dh = h / 8.0f;
        float xl = w / 4.0f - dw / 2.0f;
        float xr = 3.0f * w / 4.0f - dw / 2.0f;
        int row;
        for (row = 0; row < 4; row++) {
            float y = ((float)(2 * row + 1) / 8.0f) * h - dh / 2.0f;
            int leftBit = (row == 3) ? 6 : row;
            int rightBit = (row == 3) ? 7 : row + 3;
            if (bits & (1u << leftBit)) fill_part(r, xl, y, dw, dh, c);
            if (bits & (1u << rightBit)) fill_part(r, xr, y, dw, dh, c);
        }
        return;
    }

    if (ch >= 0x23BA && ch <= 0x23BD) {
        float y = (ch == 0x23BA) ? h - 1.0f : (ch == 0x23BB) ? h * 0.66f :
                  (ch == 0x23BC) ? h * 0.33f : 1.0f;
        hseg(r, 0, w, y, 1.0f, c);
        return;
    }
    if (ch >= 0x2580) {
        switch (ch) {
        case 0x2580: fill_part(r, 0, cy, w, cy, c); return;
        case 0x2581: fill_part(r, 0, 0, w, h / 8, c); return;
        case 0x2582: fill_part(r, 0, 0, w, h / 4, c); return;
        case 0x2583: fill_part(r, 0, 0, w, h * 3 / 8, c); return;
        case 0x2584: fill_part(r, 0, 0, w, cy, c); return;
        case 0x2585: fill_part(r, 0, 0, w, h * 5 / 8, c); return;
        case 0x2586: fill_part(r, 0, 0, w, h * 3 / 4, c); return;
        case 0x2587: fill_part(r, 0, 0, w, h * 7 / 8, c); return;
        case 0x2588: fill_part(r, 0, 0, w, h, c); return;
        case 0x2589: fill_part(r, 0, 0, w * 7 / 8, h, c); return;
        case 0x258A: fill_part(r, 0, 0, w * 3 / 4, h, c); return;
        case 0x258B: fill_part(r, 0, 0, w * 5 / 8, h, c); return;
        case 0x258C: fill_part(r, 0, 0, cx, h, c); return;
        case 0x258D: fill_part(r, 0, 0, w * 3 / 8, h, c); return;
        case 0x258E: fill_part(r, 0, 0, w / 4, h, c); return;
        case 0x258F: fill_part(r, 0, 0, w / 8, h, c); return;
        case 0x2590: fill_part(r, cx, 0, cx, h, c); return;
        case 0x2591: [c set]; NSRectFillUsingOperation(r, NSCompositeSourceOver); return;
        case 0x2592: [[c colorWithAlphaComponent:0.5f] set]; NSRectFill(r); return;
        case 0x2593: [[c colorWithAlphaComponent:0.75f] set]; NSRectFill(r); return;
        case 0x2594: fill_part(r, 0, h - h / 8, w, h / 8, c); return;
        case 0x2595: fill_part(r, w - w / 8, 0, w / 8, h, c); return;
        case 0x2596: fill_part(r, 0, 0, cx, cy, c); return;
        case 0x2597: fill_part(r, cx, 0, cx, cy, c); return;
        case 0x2598: fill_part(r, 0, cy, cx, cy, c); return;
        case 0x2599: fill_part(r, 0, 0, cx, h, c); fill_part(r, cx, 0, cx, cy, c); return;
        case 0x259A: fill_part(r, 0, cy, cx, cy, c); fill_part(r, cx, 0, cx, cy, c); return;
        case 0x259B: fill_part(r, 0, 0, cx, h, c); fill_part(r, cx, cy, cx, cy, c); return;
        case 0x259C: fill_part(r, cx, 0, cx, h, c); fill_part(r, 0, cy, cx, cy, c); return;
        case 0x259D: fill_part(r, cx, cy, cx, cy, c); return;
        case 0x259E: fill_part(r, cx, cy, cx, cy, c); fill_part(r, 0, 0, cx, cy, c); return;
        case 0x259F: fill_part(r, cx, 0, cx, h, c); fill_part(r, 0, 0, cx, cy, c); return;
        default: break;
        }
    }

    if (ch == 0x2501 || ch == 0x2503 || ch == 0x250F || ch == 0x2513 ||
        ch == 0x2517 || ch == 0x251B || ch == 0x2523 || ch == 0x252B ||
        ch == 0x2533 || ch == 0x253B || ch == 0x254B) heavy = YES;
    if (ch >= 0x2550) t = 2.0f;
    if (heavy) t = 2.0f;

    /* Half-line box drawing characters (often used for rounded prompt
       borders and TUI frames). */
    switch (ch) {
    case 0x2574: hseg(r, 0, cx, cy, 1.0f, c); return;
    case 0x2575: vseg(r, cx, cy, h, 1.0f, c); return;
    case 0x2576: hseg(r, cx, w, cy, 1.0f, c); return;
    case 0x2577: vseg(r, cx, 0, cy, 1.0f, c); return;
    case 0x2578: hseg(r, 0, cx, cy, 2.0f, c); return;
    case 0x2579: vseg(r, cx, cy, h, 2.0f, c); return;
    case 0x257A: hseg(r, cx, w, cy, 2.0f, c); return;
    case 0x257B: vseg(r, cx, 0, cy, 2.0f, c); return;
    case 0x257C: hseg(r, 0, cx, cy, 1.0f, c); hseg(r, cx, w, cy, 2.0f, c); return;
    case 0x257D: vseg(r, cx, 0, cy, 1.0f, c); vseg(r, cx, cy, h, 2.0f, c); return;
    case 0x257E: hseg(r, 0, cx, cy, 2.0f, c); hseg(r, cx, w, cy, 1.0f, c); return;
    case 0x257F: vseg(r, cx, 0, cy, 2.0f, c); vseg(r, cx, cy, h, 1.0f, c); return;
    default: break;
    }

    switch (ch) {
    case 0x2500: case 0x2501: case 0x2550:
        hseg(r, 0, w, cy, t, c); break;
    case 0x2502: case 0x2503: case 0x2551:
        vseg(r, cx, 0, h, t, c); break;
    case 0x250C: case 0x250F: case 0x2554:
        hseg(r, cx, w, cy, t, c); vseg(r, cx, 0, cy, t, c); break;
    case 0x2510: case 0x2513: case 0x2557:
        hseg(r, 0, cx, cy, t, c); vseg(r, cx, 0, cy, t, c); break;
    case 0x2514: case 0x2517: case 0x255A:
        hseg(r, cx, w, cy, t, c); vseg(r, cx, cy, h, t, c); break;
    case 0x2518: case 0x251B: case 0x255D:
        hseg(r, 0, cx, cy, t, c); vseg(r, cx, cy, h, t, c); break;
    case 0x251C: case 0x2523: case 0x2560:
        hseg(r, cx, w, cy, t, c); vseg(r, cx, 0, h, t, c); break;
    case 0x2524: case 0x252B: case 0x2563:
        hseg(r, 0, cx, cy, t, c); vseg(r, cx, 0, h, t, c); break;
    case 0x252C: case 0x2533: case 0x2566:
        hseg(r, 0, w, cy, t, c); vseg(r, cx, 0, cy, t, c); break;
    case 0x2534: case 0x253B: case 0x2569:
        hseg(r, 0, w, cy, t, c); vseg(r, cx, cy, h, t, c); break;
    case 0x253C: case 0x254B: case 0x256C:
        hseg(r, 0, w, cy, t, c); vseg(r, cx, 0, h, t, c); break;
    default:
        break;
    }
}

static NSString *string_for_cell(AQTCell *c)
{
    if (c->len == 0) return nil;
    return [NSString stringWithCharacters:c->ch length:c->len];
}

static float color_luminance(NSColor *c)
{
    NSColor *rgb;
    if (!c) return 0.5f;
    rgb = [c colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    if (!rgb) return 0.5f;
    return 0.2126f * [rgb redComponent] +
           0.7152f * [rgb greenComponent] +
           0.0722f * [rgb blueComponent];
}

- (NSColor *)cellBackground:(AQTCell *)c selected:(BOOL)sel
{
    uint32_t v;
    if (sel) return [theme selectionColor];
    v = c->bg;
    if (c->attrs & AQT_ATTR_REVERSE) v = c->fg;
    if (v == AQT_COLOR_DEFAULT) return nil;
    return [theme colorForValue:v foreground:NO];
}

- (NSColor *)cellForeground:(AQTCell *)c selected:(BOOL)sel
{
    uint32_t v;
    NSColor *fg;
    if (sel) return [theme selectionForeground];
    v = c->fg;
    if (c->attrs & AQT_ATTR_REVERSE) v = c->bg;
    fg = [theme colorForValue:v foreground:YES];
    if (c->attrs & AQT_ATTR_INVISIBLE) {
        NSColor *bg = [self cellBackground:c selected:NO];
        return bg ? bg : [theme background];
    }
    if (c->attrs & AQT_ATTR_DIM)
        return [fg colorWithAlphaComponent:0.55f];
    return fg;
}

- (NSDictionary *)attributesForFont:(NSFont *)f color:(NSColor *)fg
                              attrs:(uint16_t)a
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:5];
#ifdef AQT_PUMA
    if (a & AQT_ATTR_ITALIC)
        f = (a & AQT_ATTR_BOLD) ? boldItalicFont : italicFont;
#endif
    [d setObject:f forKey:NSFontAttributeName];
    [d setObject:fg forKey:NSForegroundColorAttributeName];
    if (a & AQT_ATTR_UNDERLINE)
        [d setObject:[NSNumber numberWithInt:AQT_UNDERLINE_STYLE]
              forKey:NSUnderlineStyleAttributeName];
    if (a & AQT_ATTR_STRIKE) {
#ifdef AQT_PUMA
        [d setObject:[NSNumber numberWithUnsignedInt:NSUnderlineStrikethroughMask]
              forKey:NSUnderlineStyleAttributeName];
#else
        [d setObject:[NSNumber numberWithInt:AQT_UNDERLINE_STYLE]
              forKey:NSStrikethroughStyleAttributeName];
#endif
    }
#ifndef AQT_PUMA
    if (a & AQT_ATTR_ITALIC)
        [d setObject:[NSNumber numberWithFloat:0.16f]
              forKey:NSObliquenessAttributeName];
#endif
    return d;
}

- (void)drawRect:(NSRect)dirty
{
    AQTScreen *s;
    AQTVT *vt;
    NSRect bounds = [self bounds];
    float pad = 4.0f, width = NSWidth(bounds), height = NSHeight(bounds);
    float inset = [self topInset];
    BOOL full = NSContainsRect(dirty, bounds);
    int row, maxOff;
    if (!session) {
        [[NSColor blackColor] set];
        NSRectFill(dirty);
        return;
    }
    s = [session screen];
    vt = [session vtPtr];
    maxOff = s->count - s->rows;
    if (maxOff < 0) maxOff = 0;
    if (scrollOffset > 0 && s->appended > lastAppended)
        scrollOffset += (int)(s->appended - lastAppended);
    lastAppended = s->appended;
    if (scrollOffset > maxOff) scrollOffset = maxOff;
    if (scrollOffset < 0) scrollOffset = 0;

    [[theme background] set];
    NSRectFill(full ? bounds : dirty);

    if (inset > 0.0f &&
        (full || NSIntersectsRect(NSMakeRect(0, height - inset, width, inset),
                                  dirty))) {
        NSRect hr = NSMakeRect(0, height - inset, width, inset);
        [[[theme foreground] colorWithAlphaComponent:0.06f] set];
        NSRectFillUsingOperation(hr, NSCompositeSourceOver);
        [[[theme foreground] colorWithAlphaComponent:0.16f] set];
        NSRectFillUsingOperation(NSMakeRect(0, height - inset, width, 1.0f),
                                 NSCompositeSourceOver);
        [[[theme foreground] colorWithAlphaComponent:0.38f] set];
        NSRectFillUsingOperation(NSMakeRect(6, height - inset + 4.0f, 8.0f, 1.0f),
                                 NSCompositeSourceOver);
        NSRectFillUsingOperation(NSMakeRect(6, height - inset + 7.0f, 8.0f, 1.0f),
                                 NSCompositeSourceOver);
        NSRectFillUsingOperation(NSMakeRect(6, height - inset + 10.0f, 8.0f, 1.0f),
                                 NSCompositeSourceOver);
        if ([[session title] length]) {
            NSDictionary *ta = [NSDictionary dictionaryWithObjectsAndKeys:
                [NSFont systemFontOfSize:10.0f], NSFontAttributeName,
                [[theme foreground] colorWithAlphaComponent:0.65f],
                NSForegroundColorAttributeName, nil];
            [[session title] drawAtPoint:NSMakePoint(20.0f, height - inset + 2.0f)
                          withAttributes:ta];
        }
    }

    if (cols <= 0 || rows <= 0) return;

    {
        unichar *runbuf = (unichar *)malloc((size_t)cols * 2 * sizeof(unichar));
        NSDictionary *cachedAttrs = nil;
        NSFont *cachedFont = nil;
        NSColor *cachedFg = nil;
        uint16_t cachedKey = 0;
#ifdef AQT_PUMA
        CGContextRef cg = (CGContextRef)[[NSGraphicsContext currentContext]
                                            graphicsPort];
        char *textbuf = (char *)malloc((size_t)cols + 1);
        NSFont *cgFont = nil;
        NSColor *cgColor = nil;
        if (cg) CGContextSaveGState(cg);
#endif
        if (!runbuf) {
#ifdef AQT_PUMA
            if (cg) CGContextRestoreGState(cg);
            if (textbuf) free(textbuf);
#endif
            return;
        }

    for (row = 0; row < rows; row++) {
        AQTLine *line = aqt_screen_visible_line(s, scrollOffset, row);
        float y = height - pad - inset - (float)(row + 1) * cellH;
        int c, selS = 0, selE = -1;
        BOOL selLine;
        if (!full && !NSIntersectsRect(NSMakeRect(0, y, width, cellH), dirty))
            continue;
        if (!line || !line->cells) continue;
        selLine = [self selectionRangeForSeq:line->seq start:&selS end:&selE];

        /* backgrounds, batched by effective colour */
        c = 0;
        while (c < cols) {
            AQTCell *cell = &line->cells[c];
            BOOL sel = selLine && c >= selS && c <= selE;
            uint32_t v = cell->bg;
            uint32_t key;
            int start;
            if (cell->attrs & AQT_ATTR_REVERSE) v = cell->fg;
            if (!sel && v == AQT_COLOR_DEFAULT) { c++; continue; }
            key = sel ? 0xFFFFFFFEu : v;
            start = c;
            c++;
            while (c < cols) {
                uint32_t k2;
                AQTCell *cell2 = &line->cells[c];
                BOOL s2 = selLine && c >= selS && c <= selE;
                if (s2 != sel) break;
                if (s2) k2 = 0xFFFFFFFEu;
                else {
                    k2 = cell2->bg;
                    if (cell2->attrs & AQT_ATTR_REVERSE) k2 = cell2->fg;
                }
                if (k2 != key) break;
                c++;
            }
            {
                NSColor *bg = sel ? [theme selectionColor] :
                    [self cellBackground:cell selected:NO];
                NSRect r;
                if (!bg) continue;
                r.origin.x = pad + (float)start * cellW;
                r.origin.y = y;
                r.size.width = (float)(c - start) * cellW;
                r.size.height = cellH;
                [bg set];
                NSRectFill(r);
            }
        }

        /* text and graphics */
        c = 0;
        while (c < cols) {
            AQTCell *cell = &line->cells[c];
            BOOL sel = selLine && c >= selS && c <= selE;
            NSColor *fg;
            if (cell->width == 0) { c++; continue; }
            if (cell->len == 0) { c += cell->width; continue; }
            if (cell->len == 1 && cell->ch[0] == ' ') { c++; continue; }
            fg = [self cellForeground:cell selected:sel];
            if (is_graphic_char(cell->ch[0])) {
                NSRect r;
                r.origin.x = pad + (float)c * cellW;
                r.origin.y = y;
                r.size.width = cellW * (cell->width == 2 ? 2 : 1);
                r.size.height = cellH;
                draw_box_char(cell->ch[0], r, fg);
#ifdef AQT_PUMA
                if (cg) { cgFont = nil; cgColor = nil; }
#endif
                c += cell->width == 2 ? 2 : 1;
                continue;
            }
            if (cell->width == 1 && cell->ch[0] >= 0x20 && cell->ch[0] < 0x7F) {
                int start = c;
                int n = 0;
                int ascii = (cell->attrs == 0 && cell->len == 1);
                NSFont *f = (cell->attrs & AQT_ATTR_BOLD) ? boldFont : font;
                while (c < cols && n + 2 <= cols * 2) {
                    AQTCell *c2 = &line->cells[c];
                    BOOL s2 = selLine && c >= selS && c <= selE;
                    if (c2->width != 1 || c2->len == 0) break;
                    if (c2->ch[0] < 0x20 || c2->ch[0] >= 0x7F) break;
                    if (s2 != sel) break;
                    if (c2->fg != cell->fg || c2->bg != cell->bg ||
                        c2->attrs != cell->attrs) break;
                    if (c2->len != 1) ascii = 0;
                    runbuf[n++] = c2->ch[0];
                    if (c2->len == 2) runbuf[n++] = c2->ch[1];
                    c++;
                }
                if (n > 0) {
#ifdef AQT_PUMA
                    if (cg && textbuf && ascii) {
                        int i;
                        for (i = 0; i < n; i++) textbuf[i] = (char)runbuf[i];
                        if (cgFont != f) {
                            CGContextSetTextDrawingMode(cg, kCGTextFill);
                            CGContextSelectFont(cg, [[f fontName] UTF8String],
                                                [f pointSize],
                                                kCGEncodingMacRoman);
                            CGContextSetCharacterSpacing(cg, cgCharSpacing);
                            cgFont = f;
                        }
                        if (cgColor != fg) {
                            [fg set];
                            cgColor = fg;
                        }
                        /* CGContextShowTextAtPoint advances the CG text
                           matrix; reset it before every run or subsequent
                           single-character runs drift across the row. */
                        CGContextSetTextMatrix(cg,
                            CGAffineTransformMake(1, 0, 0, 1, 0, 0));
                        CGContextShowTextAtPoint(cg,
                            pad + (float)start * cellW,
                            y - [f descender], textbuf, (size_t)n);
                    } else
#endif
                    {
                        NSString *str = [NSString stringWithCharacters:runbuf
                                                                length:(unsigned)n];
                        NSDictionary *a;
                        if (cachedAttrs && cachedFont == f && cachedFg == fg &&
                            cachedKey == cell->attrs) {
                            a = cachedAttrs;
                        } else {
                            a = [self attributesForFont:f color:fg
                                                   attrs:cell->attrs];
                            cachedAttrs = a;
                            cachedFont = f;
                            cachedFg = fg;
                            cachedKey = cell->attrs;
                        }
                        [str drawAtPoint:NSMakePoint(pad + (float)start * cellW, y)
                          withAttributes:a];
#ifdef AQT_PUMA
                        if (cg) { cgFont = nil; cgColor = nil; }
#endif
                    }
                } else {
                    c = start + 1;
                }
                continue;
            }
            {
                NSString *str = string_for_cell(cell);
                NSFont *f = (cell->attrs & AQT_ATTR_BOLD) ? boldFont : font;
                NSDictionary *a;
                if (cachedAttrs && cachedFont == f && cachedFg == fg &&
                    cachedKey == cell->attrs) {
                    a = cachedAttrs;
                } else {
                    a = [self attributesForFont:f color:fg attrs:cell->attrs];
                    cachedAttrs = a;
                    cachedFont = f;
                    cachedFg = fg;
                    cachedKey = cell->attrs;
                }
                [str drawAtPoint:NSMakePoint(pad + (float)c * cellW, y)
                  withAttributes:a];
                c += cell->width == 2 ? 2 : 1;
            }
        }
    }
#ifdef AQT_PUMA
        if (cg) CGContextRestoreGState(cg);
        if (textbuf) free(textbuf);
#endif
        free(runbuf);
    }

    /* cursor */
    if (scrollOffset == 0 && vt->cursorVisible &&
        s->cursorRow >= 0 && s->cursorRow < rows &&
        s->cursorCol >= 0 && s->cursorCol < cols) {
        BOOL show = focused && (caretOn || !vt->cursorBlink);
        if (show && !markedText) {
            AQTLine *line = aqt_screen_visible_line(s, 0, s->cursorRow);
            if (line && line->cells) {
                float x = pad + (float)s->cursorCol * cellW;
                float y = height - pad - inset - (float)(s->cursorRow + 1) * cellH;
                int cs = vt->cursorStyle;
                AQTCell *cc = &line->cells[s->cursorCol];
                int cselS = 0, cselE = -1;
                BOOL csel = [self selectionRangeForSeq:line->seq
                                                 start:&cselS end:&cselE] &&
                            s->cursorCol >= cselS && s->cursorCol <= cselE;
                NSColor *cellBg = csel ? [theme selectionColor] :
                    [self cellBackground:cc selected:NO];
                NSColor *cursorFill = [theme cursorColor];
                float bgLum, curLum;
                if (!cellBg) cellBg = [theme background];
                /* A TUI can paint dark cell backgrounds while the app uses
                   the Light theme; a fixed dark cursor then disappears into
                   the cell.  Pick a contrasting cursor colour for the cell
                   under it, and draw the glyph in the cell background so it
                   stays readable inside the block. */
                bgLum = color_luminance(cellBg);
                curLum = color_luminance(cursorFill);
                if (bgLum - curLum < 0.35f && curLum - bgLum < 0.35f) {
                    NSColor *cellFg = [self cellForeground:cc selected:csel];
                    float fgLum = color_luminance(cellFg);
                    if (bgLum - fgLum >= 0.35f || fgLum - bgLum >= 0.35f)
                        cursorFill = cellFg;
                    else if (bgLum < 0.5f)
                        cursorFill = [NSColor colorWithCalibratedWhite:0.92f
                                                                 alpha:1.0f];
                    else
                        cursorFill = [NSColor colorWithCalibratedWhite:0.08f
                                                                 alpha:1.0f];
                }
                if (cs == 0) {
                    [cursorFill set];
                    NSRectFill(NSMakeRect(x, y, cellW, cellH));
                    if (cc->len && !(cc->len == 1 &&
                        (cc->ch[0] == ' ' || cc->ch[0] == 0))) {
                        NSString *str = string_for_cell(cc);
                        NSFont *f = (cc->attrs & AQT_ATTR_BOLD)
                                    ? boldFont : font;
                        NSDictionary *a = [NSDictionary
                            dictionaryWithObjectsAndKeys:
                            f, NSFontAttributeName,
                            cellBg, NSForegroundColorAttributeName,
                            nil];
                        [str drawAtPoint:NSMakePoint(x, y)
                          withAttributes:a];
                    }
                } else if (cs == 2) {
                    [cursorFill set];
                    NSRectFill(NSMakeRect(x, y, 2.0f, cellH));
                } else {
                    [cursorFill set];
                    NSRectFill(NSMakeRect(x, y, cellW, 2.0f));
                }
            }
        }
    }

    if (markedText && [markedText length] > 0 && scrollOffset == 0) {
        float x = pad + (float)s->cursorCol * cellW;
        float y = height - pad - inset - (float)(s->cursorRow + 1) * cellH;
        NSMutableDictionary *a = [NSMutableDictionary dictionaryWithCapacity:3];
        [a setObject:font forKey:NSFontAttributeName];
        [a setObject:[theme foreground] forKey:NSForegroundColorAttributeName];
        [a setObject:[NSNumber numberWithInt:AQT_UNDERLINE_STYLE]
              forKey:NSUnderlineStyleAttributeName];
        [markedText drawAtPoint:NSMakePoint(x, y) withAttributes:a];
    }

    if (dropHighlight) {
        NSRect hr = NSInsetRect(bounds, 1.0f, 1.0f);
        [[NSColor colorWithCalibratedRed:0.20f green:0.45f blue:0.90f
                                   alpha:1.0f] set];
        NSFrameRect(hr);
        NSFrameRect(NSInsetRect(hr, 1.0f, 1.0f));
    }

    [self updateScroller];
    aqt_screen_mark_clean(s);
    if (scrollOffset == 0) {
        lastCursorRow = s->cursorRow;
        lastCursorCol = s->cursorCol;
    }
}

- (BOOL)cellForPoint:(NSPoint)p row:(int *)row col:(int *)col
{
    NSRect b = [self bounds];
    int r = (int)floor((NSHeight(b) - 4.0f - [self topInset] - p.y) / cellH);
    int c = (int)floor((p.x - 4.0f) / cellW);
    if (r < 0) r = 0;
    if (r >= rows) r = rows - 1;
    if (c < 0) c = 0;
    if (c >= cols) c = cols - 1;
    *row = r; *col = c;
    return YES;
}

- (uint64_t)seqAtRow:(int)row
{
    AQTLine *l;
    if (!session) return 0;
    l = aqt_screen_visible_line([session screen], scrollOffset, row);
    return l ? l->seq : 0;
}

- (uint32_t)linkAtRow:(int)row col:(int)col
{
    AQTLine *l;
    if (!session) return 0;
    l = aqt_screen_visible_line([session screen], scrollOffset, row);
    if (!l || !l->cells || col < 0 || col >= cols) return 0;
    return l->cells[col].link;
}

- (void)sendMouse:(int)button row:(int)row col:(int)col press:(BOOL)press
            motion:(BOOL)motion
{
    AQTVT *vt = [session vtPtr];
    int mods = 1; /* encoded below: xterm modifier parameter */
    unsigned flags = [[NSApp currentEvent] modifierFlags];
    int cb = button;
    NSMutableString *s = [NSMutableString string];
    (void)mods;

    if (flags & NSShiftKeyMask) cb += 4;
    if (flags & NSAlternateKeyMask) cb += 8;
    if (flags & NSControlKeyMask) cb += 16;
    if (motion) cb += 32;

    if (vt->mouseEncoding == 1) { /* SGR */
        [s appendFormat:@"\033[<%d;%d;%d%c", cb, col + 1, row + 1,
            press ? 'M' : 'm'];
    } else if (vt->mouseEncoding == 3) { /* urxvt */
        [s appendFormat:@"\033[%d;%d;%dM", cb + 32, col + 1, row + 1];
    } else {
        char b[6];
        if (!press) cb = 3;
        b[0] = 27;
        b[1] = '[';
        b[2] = 'M';
        b[3] = (char)(32 + cb);
        b[4] = (char)(32 + col + 1);
        b[5] = (char)(32 + row + 1);
        [session writeBytes:b length:6];
        return;
    }
    [session writeString:s];
}

- (BOOL)pointInHeader:(NSPoint)p
{
    float inset = [self topInset];
    return inset > 0.0f && p.y >= NSHeight([self bounds]) - inset;
}

- (void)startSelectionAtRow:(int)row col:(int)col
{
    uint64_t seq = [self seqAtRow:row];
    if (!seq) return;
    selAnchorSeq = selHeadSeq = seq;
    selAnchorCol = selHeadCol = col;
    selecting = YES;
    [self setNeedsDisplay:YES];
}

- (void)extendSelectionToRow:(int)row col:(int)col
{
    uint64_t seq = [self seqAtRow:row];
    if (!seq) return;
    selHeadSeq = seq;
    selHeadCol = col;
    [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int row, col, click;
    AQTVT *vt;
    [[self window] makeFirstResponder:self];
    if ([self pointInHeader:p]) {
        paneDragging = YES;
        if (delegate) [delegate terminalViewBeginPaneDrag:self];
        return;
    }
    [self scrollToLine:scrollOffset];
    [self cellForPoint:p row:&row col:&col];
    click = (int)[e clickCount];
    vt = [session vtPtr];

    if (([e modifierFlags] & NSCommandKeyMask) &&
        [self linkAtRow:row col:col] != 0) {
        uint32_t id = [self linkAtRow:row col:col];
        if (id >= 1 && id <= (uint32_t)vt->linkCount) {
            NSString *u = [NSString stringWithUTF8String:vt->links[id - 1]];
            if (u) [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:u]];
        }
        return;
    }

    if (vt->mouseMode > 0 && !([e modifierFlags] & NSShiftKeyMask) &&
        scrollOffset == 0 && click <= 1) {
        [self sendMouse:0 row:row col:col press:YES motion:NO];
        selecting = NO;
        return;
    }

    if (click == 2) {
        AQTLine *l = aqt_screen_visible_line([session screen], scrollOffset, row);
        int a = col, b = col;
        if (l && l->cells) {
            while (a > 0 && [[NSCharacterSet alphanumericCharacterSet]
                    characterIsMember:l->cells[a - 1].ch[0]]) a--;
            while (b < cols - 1 && [[NSCharacterSet alphanumericCharacterSet]
                    characterIsMember:l->cells[b + 1].ch[0]]) b++;
        }
        selAnchorSeq = selHeadSeq = l ? l->seq : 0;
        selAnchorCol = a; selHeadCol = b;
        selecting = NO;
        [self setNeedsDisplay:YES];
        return;
    }
    if (click >= 3) {
        AQTLine *l = aqt_screen_visible_line([session screen], scrollOffset, row);
        if (l) {
            selAnchorSeq = selHeadSeq = l->seq;
            selAnchorCol = 0;
            selHeadCol = cols - 1;
        }
        selecting = NO;
        [self setNeedsDisplay:YES];
        return;
    }

    if (([e modifierFlags] & NSShiftKeyMask) && selAnchorSeq != 0) {
        [self extendSelectionToRow:row col:col];
        selecting = YES;
    } else {
        [self startSelectionAtRow:row col:col];
    }
}

- (void)mouseDragged:(NSEvent *)e
{
    NSPoint p;
    int row, col;
    AQTVT *vt = [session vtPtr];
    NSRect b = [self bounds];
    if (paneDragging) {
        NSPoint wp = [e locationInWindow];
        NSPoint sp = [[self window] convertBaseToScreen:wp];
        if (delegate) [delegate terminalView:self paneDragMovedToScreen:sp];
        return;
    }
    p = [self convertPoint:[e locationInWindow] fromView:nil];
    [self cellForPoint:p row:&row col:&col];
    if (selecting) {
        if (p.y < 4.0f && scrollOffset < [self maxScrollOffset]) {
            [self scrollByLines:1];
            row = 0;
        } else if (p.y > NSHeight(b) - 4.0f && scrollOffset > 0) {
            [self scrollByLines:-1];
            row = rows - 1;
        }
        [self extendSelectionToRow:row col:col];
    } else if (vt->mouseMode >= 3 && scrollOffset == 0) {
        [self sendMouse:0 row:row col:col press:YES motion:YES];
    }
}

- (void)mouseUp:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (paneDragging) {
        NSPoint wp = [e locationInWindow];
        NSPoint sp = [[self window] convertBaseToScreen:wp];
        paneDragging = NO;
        if (delegate) [delegate terminalView:self endPaneDragAtScreen:sp];
        return;
    }
    if (selecting) {
        selecting = NO;
        [self setNeedsDisplay:YES];
        return;
    }
    if (vt->mouseMode > 0 && scrollOffset == 0) {
        [self cellForPoint:p row:&row col:&col];
        [self sendMouse:0 row:row col:col press:NO motion:NO];
    }
}

- (void)rightMouseDown:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (vt->mouseMode > 0 && scrollOffset == 0) {
        [self cellForPoint:p row:&row col:&col];
        [self sendMouse:2 row:row col:col press:YES motion:NO];
    } else {
        [super rightMouseDown:e];
    }
}

- (void)rightMouseUp:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (vt->mouseMode > 0 && scrollOffset == 0) {
        [self cellForPoint:p row:&row col:&col];
        [self sendMouse:2 row:row col:col press:NO motion:NO];
    } else {
        [super rightMouseUp:e];
    }
}

- (void)otherMouseDown:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (vt->mouseMode > 0 && scrollOffset == 0) {
        [self cellForPoint:p row:&row col:&col];
        [self sendMouse:1 row:row col:col press:YES motion:NO];
    } else {
        [super otherMouseDown:e];
    }
}

- (void)otherMouseUp:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (vt->mouseMode > 0 && scrollOffset == 0) {
        [self cellForPoint:p row:&row col:&col];
        [self sendMouse:1 row:row col:col press:NO motion:NO];
    } else {
        [super otherMouseUp:e];
    }
}

- (void)mouseMoved:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (vt->mouseMode != 4 || scrollOffset != 0) return;
    [self cellForPoint:p row:&row col:&col];
    [self sendMouse:3 row:row col:col press:YES motion:YES];
}

- (void)scrollWheel:(NSEvent *)e
{
    AQTVT *vt = [session vtPtr];
    int row, col;
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    float dy = [e deltaY];
    if (vt->mouseMode >= 2 && !([e modifierFlags] & NSShiftKeyMask) &&
        scrollOffset == 0 && fabs(dy) > 0.01f) {
        [self cellForPoint:p row:&row col:&col];
        [self sendMouse:(dy > 0 ? 64 : 65) row:row col:col press:YES motion:NO];
        return;
    }
    if (fabs(dy) < 0.01f) {
        dy = [e deltaX];
    }
    [self scrollByLines:(int)(dy * 3.0f)];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
    NSArray *files = [[sender draggingPasteboard]
                      propertyListForType:NSFilenamesPboardType];
    NSMutableString *text = [NSMutableString string];
    NSEnumerator *en = [files objectEnumerator];
    NSString *path;
    while ((path = [en nextObject])) {
        NSString *esc = [[path componentsSeparatedByString:@"'"]
                            componentsJoinedByString:@"'\\''"];
        if ([text length]) [text appendString:@" "];
        [text appendFormat:@"'%@'", esc];
    }
    if ([text length]) {
        [session writeString:text];
        [self scrollToLine:0];
        return YES;
    }
    return NO;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
    (void)sender;
    return NSDragOperationCopy;
}

- (int)modifierNumber:(unsigned)flags
{
    int m = 1;
    if (flags & NSShiftKeyMask) m += 1;
    if (flags & NSAlternateKeyMask) m += 2;
    if (flags & NSControlKeyMask) m += 4;
    return m;
}

- (void)sendArrow:(char)final flags:(unsigned)flags
{
    AQTVT *vt = [session vtPtr];
    int m = [self modifierNumber:flags];
    if (m == 1) {
        if (vt->appCursor)
            [session writeString:[NSString stringWithFormat:@"\033O%c", final]];
        else
            [session writeString:[NSString stringWithFormat:@"\033[%c", final]];
    } else {
        [session writeString:
            [NSString stringWithFormat:@"\033[1;%d%c", m, final]];
    }
}

- (void)sendTilde:(int)code flags:(unsigned)flags
{
    int m = [self modifierNumber:flags];
    if (m == 1)
        [session writeString:[NSString stringWithFormat:@"\033[%d~", code]];
    else
        [session writeString:[NSString stringWithFormat:@"\033[%d;%d~", code, m]];
}

- (void)sendFunction:(int)n flags:(unsigned)flags
{
    static const int tildeCodes[12] = {11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 23, 24};
    static const char ss3[4] = {'P', 'Q', 'R', 'S'};
    int m = [self modifierNumber:flags];
    if (n <= 4) {
        if (m == 1 && [session vtPtr]->appCursor)
            [session writeString:[NSString stringWithFormat:@"\033O%c", ss3[n - 1]]];
        else if (m == 1)
            [session writeString:[NSString stringWithFormat:@"\033[%d~", tildeCodes[n - 1]]];
        else
            [session writeString:[NSString stringWithFormat:@"\033[1;%d%c", m, ss3[n - 1]]];
    } else if (n <= 12) {
        if (m == 1)
            [session writeString:[NSString stringWithFormat:@"\033[%d~", tildeCodes[n - 1]]];
        else
            [session writeString:[NSString stringWithFormat:@"\033[%d;%d~", tildeCodes[n - 1], m]];
    }
}

- (void)keyDown:(NSEvent *)e
{
    unsigned flags = [e modifierFlags];
    unsigned ctrl = flags & NSControlKeyMask;
    unsigned alt = flags & NSAlternateKeyMask;
    unsigned shift = flags & NSShiftKeyMask;
    int kc = (int)[e keyCode];
    AQTVT *vt;
    if (!session) return;
    fastDrawUntil = CFAbsoluteTimeGetCurrent() + 0.4;
    vt = [session vtPtr];
    if (scrollOffset != 0) [self scrollToLine:0];

    if ((flags & NSCommandKeyMask) && (flags & NSAlternateKeyMask) &&
        !(flags & NSControlKeyMask)) {
        if (kc == 123) {
            if (delegate) [delegate terminalViewRequestPreviousPane:self];
            return;
        }
        if (kc == 124) {
            if (delegate) [delegate terminalViewRequestNextPane:self];
            return;
        }
    }

    switch (kc) {
    case 51: /* delete / backspace */
        if (alt) [session writeBytes:"\033\177" length:2];
        else [session writeBytes:"\177" length:1];
        return;
    case 117: /* forward delete */
        [self sendTilde:3 flags:flags]; return;
    case 36: case 76:
        [session writeBytes:"\r" length:1]; return;
    case 48:
        if (shift) [session writeBytes:"\033[Z" length:3];
        else [session writeBytes:"\t" length:1];
        return;
    case 53:
        [session writeBytes:"\033" length:1]; return;
    case 123:
        if (shift && !(flags & NSCommandKeyMask) && !(flags & NSAlternateKeyMask)) {
            if (delegate) [delegate terminalViewRequestPreviousTab:self];
            return;
        }
        [self sendArrow:'D' flags:flags]; return;
    case 124:
        if (shift && !(flags & NSCommandKeyMask) && !(flags & NSAlternateKeyMask)) {
            if (delegate) [delegate terminalViewRequestNextTab:self];
            return;
        }
        [self sendArrow:'C' flags:flags]; return;
    case 125: [self sendArrow:'B' flags:flags]; return;
    case 126: [self sendArrow:'A' flags:flags]; return;
    case 115: /* home */
        if ([self modifierNumber:flags] == 1)
            [session writeString:(vt->appCursor ? @"\033OH" : @"\033[H")];
        else
            [session writeString:[NSString stringWithFormat:@"\033[1;%dH",
                                   [self modifierNumber:flags]]];
        return;
    case 119: /* end */
        if ([self modifierNumber:flags] == 1)
            [session writeString:(vt->appCursor ? @"\033OF" : @"\033[F")];
        else
            [session writeString:[NSString stringWithFormat:@"\033[1;%dF",
                                   [self modifierNumber:flags]]];
        return;
    case 116: /* page up */
        if (shift) { [self scrollByLines:rows]; return; }
        [self sendTilde:5 flags:flags]; return;
    case 121: /* page down */
        if (shift) { [self scrollByLines:-rows]; return; }
        [self sendTilde:6 flags:flags]; return;
    case 122: [self sendFunction:1 flags:flags]; return;
    case 120: [self sendFunction:2 flags:flags]; return;
    case 99:  [self sendFunction:3 flags:flags]; return;
    case 118: [self sendFunction:4 flags:flags]; return;
    case 96:  [self sendFunction:5 flags:flags]; return;
    case 97:  [self sendFunction:6 flags:flags]; return;
    case 98:  [self sendFunction:7 flags:flags]; return;
    case 100: [self sendFunction:8 flags:flags]; return;
    case 101: [self sendFunction:9 flags:flags]; return;
    case 109: [self sendFunction:10 flags:flags]; return;
    case 103: [self sendFunction:11 flags:flags]; return;
    case 111: [self sendFunction:12 flags:flags]; return;
    default: break;
    }

    if (ctrl) {
        NSString *base = [e charactersIgnoringModifiers];
        if ([base length]) {
            unichar c = [base characterAtIndex:0];
            unsigned char out = 0;
            if (c == ' ' || c == '@') {
                char nul = 0;
                [session writeBytes:&nul length:1];
                return;
            }
            if (c >= 'a' && c <= 'z') out = (unsigned char)(c - 'a' + 1);
            else if (c >= 'A' && c <= 'Z') out = (unsigned char)(c - 'A' + 1);
            else if (c == '[') out = 27;
            else if (c == '\\') out = 28;
            else if (c == ']') out = 29;
            else if (c == '^') out = 30;
            else if (c == '_') out = 31;
            else if (c == '?') out = 127;
            if (out) {
                [session writeBytes:(const char *)&out length:1];
                return;
            }
        }
    }

    if (alt && optionAsMeta) {
        NSString *base = [e charactersIgnoringModifiers];
        if ([base length]) {
            [session writeString:[@"\033" stringByAppendingString:base]];
            return;
        }
    }

    /* Fast path for plain printable ASCII.  Going through AppKit's text
       input machinery for every keystroke adds noticeable latency on a
       G3/G4; composed input, dead keys, and non-ASCII still use it. */
    if (!ctrl && !alt && !(flags & NSCommandKeyMask) && ![self hasMarkedText]) {
        NSString *chars = [e characters];
        if ([chars length] == 1) {
            unichar c = [chars characterAtIndex:0];
            if (c >= 0x20 && c < 0x7F) {
                char b = (char)c;
                [session writeBytes:&b length:1];
                return;
            }
        }
    }

    [self interpretKeyEvents:[NSArray arrayWithObject:e]];
}

- (void)insertText:(id)string
{
    NSString *s;
    if ([string isKindOfClass:[NSAttributedString class]])
        s = [(NSAttributedString *)string string];
    else
        s = (NSString *)string;
    if (![s length]) return;
    if (markedText) {
        [markedText release];
        markedText = nil;
    }
    [session writeString:s];
    [self scrollToLine:0];
    [self setNeedsDisplay:YES];
}

- (void)doCommandBySelector:(SEL)sel
{
    if (sel == @selector(insertNewline:)) { [session writeBytes:"\r" length:1]; return; }
    if (sel == @selector(insertTab:)) { [session writeBytes:"\t" length:1]; return; }
    if (sel == @selector(insertBacktab:)) { [session writeBytes:"\033[Z" length:3]; return; }
    if (sel == @selector(deleteBackward:)) { [session writeBytes:"\177" length:1]; return; }
    if (sel == @selector(deleteForward:)) { [self sendTilde:3 flags:0]; return; }
    if (sel == @selector(moveLeft:)) { [self sendArrow:'D' flags:0]; return; }
    if (sel == @selector(moveRight:)) { [self sendArrow:'C' flags:0]; return; }
    if (sel == @selector(moveUp:)) { [self sendArrow:'A' flags:0]; return; }
    if (sel == @selector(moveDown:)) { [self sendArrow:'B' flags:0]; return; }
    if (sel == @selector(moveToBeginningOfLine:)) {
        [session writeString:@"\033[H"]; return;
    }
    if (sel == @selector(moveToEndOfLine:)) {
        [session writeString:@"\033[F"]; return;
    }
    if (sel == @selector(scrollPageUp:)) { [self scrollByLines:rows]; return; }
    if (sel == @selector(scrollPageDown:)) { [self scrollByLines:-rows]; return; }
    if (sel == @selector(cancelOperation:)) { [session writeBytes:"\033" length:1]; return; }
}

- (void)setMarkedText:(id)string selectedRange:(NSRange)r
{
    NSString *s;
    (void)r;
    if ([string isKindOfClass:[NSAttributedString class]])
        s = [(NSAttributedString *)string string];
    else
        s = (NSString *)string;
    [markedText release];
    markedText = [s copy];
    [self setNeedsDisplay:YES];
}

- (void)unmarkText
{
    [markedText release];
    markedText = nil;
    [self setNeedsDisplay:YES];
}

- (BOOL)hasMarkedText { return markedText != nil; }

- (NSRange)markedRange
{
    if (!markedText) return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(0, [markedText length]);
}

- (NSRange)selectedRange { return NSMakeRange(0, 0); }

- (NSRect)firstRectForCharacterRange:(NSRange)r
{
    AQTScreen *s = [session screen];
    NSRect rect, win;
    (void)r;
    rect.origin.x = 4.0f + (float)s->cursorCol * cellW;
    rect.origin.y = NSHeight([self bounds]) - 4.0f - [self topInset] -
                    (float)(s->cursorRow + 1) * cellH;
    rect.size.width = cellW;
    rect.size.height = cellH;
    win = [self convertRect:rect toView:nil];
    win.origin = [[self window] convertBaseToScreen:win.origin];
    return win;
}

- (unsigned int)characterIndexForPoint:(NSPoint)p
{
    (void)p;
    return 0;
}

- (NSArray *)validAttributesForMarkedText { return [NSArray array]; }

- (NSAttributedString *)attributedSubstringFromRange:(NSRange)r
{
    (void)r;
    return nil;
}

- (NSMenu *)menuForEvent:(NSEvent *)e
{
    NSMenu *m = [[[NSMenu alloc] initWithTitle:@"Terminal"] autorelease];
    [m addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@""];
    [m addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@""];
    [m addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@""];
    [m addItem:[NSMenuItem separatorItem]];
    [m addItemWithTitle:@"Clear Scrollback" action:@selector(clearBuffer:) keyEquivalent:@""];
    (void)e;
    return m;
}

@end
