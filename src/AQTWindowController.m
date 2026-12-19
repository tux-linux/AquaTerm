#import "AQTWindowController.h"
#import "AQTAppDelegate.h"
#import "AQTSplitView.h"
#import "AQTSession.h"
#import "AQTTheme.h"
#ifdef AQT_PUMA
#import "AQTNativeTabBar.h"
#endif
#import <stdlib.h>

@interface AQTWindowController (Private)
- (void)showTabIndex:(int)index;
- (void)updateTabBar;
- (AQTTerminalView *)createPane;
- (AQTSession *)newSession;
- (void)closeTabIndex:(int)idx;
- (AQTTerminalView *)firstPaneInView:(NSView *)v;
- (void)collectPanes:(NSMutableArray *)arr inView:(NSView *)v;
- (AQTTab *)tabForView:(NSView *)v;
- (void)splitActive:(BOOL)vertical;
- (void)focusPaneByDelta:(int)delta;
- (void)layoutContent;
- (AQTTerminalView *)paneAtScreenPoint:(NSPoint)p;
- (void)swapPane:(AQTTerminalView *)a withPane:(AQTTerminalView *)b;
- (void)rebuildSubviewsOf:(NSView *)parent order:(NSArray *)order
               replacing:(NSView *)oldView with:(NSView *)newView;
- (void)equalizeSplitView:(NSSplitView *)sp;
- (void)busyTick:(NSTimer *)t;
- (void)updateBusyState;
- (void)refreshAllTitles;
- (void)closeSheetDidEnd:(NSWindow *)sheet returnCode:(int)code
             contextInfo:(void *)ctx;
- (void)finishWindowClose;
- (void)closeTabWithConfirmation:(int)idx;
- (BOOL)tabHasBusyProcess:(AQTTab *)tab;
- (void)tabCloseSheetDidEnd:(NSWindow *)sheet returnCode:(int)code
                contextInfo:(void *)ctx;
- (void)closePendingTab;
- (void)closeSplitPaneWithConfirmation:(AQTTerminalView *)pane;
- (void)paneCloseSheetDidEnd:(NSWindow *)sheet returnCode:(int)code
                 contextInfo:(void *)ctx;
- (void)closePendingPane;
- (void)closeSplitPane:(AQTTerminalView *)pane;
@end

@implementation AQTTab

- (id)initWithRoot:(NSView *)root pane:(AQTTerminalView *)pane
             title:(NSString *)t
{
    self = [super init];
    if (!self) return nil;
    rootView = [root retain];
    activePane = pane;
    title = [(t ? t : @"Terminal") copy];
    return self;
}

- (void)dealloc
{
    [title release];
    [rootView release];
    [host release];
    [super dealloc];
}

- (NSString *)title { return title; }
- (void)setTitle:(NSString *)t
{
    if (!t) t = @"Terminal";
    if (title && [title isEqualToString:t]) return;
    [title release];
    title = [t copy];
}
- (NSView *)rootView { return rootView; }
- (void)setRootView:(NSView *)v
{
    if (v == rootView) return;
    [rootView release];
    rootView = [v retain];
}

- (NSView *)host { return host; }
- (void)setHost:(NSView *)v
{
    if (v == host) return;
    [host release];
    host = [v retain];
}
- (AQTTerminalView *)activePane { return activePane; }
- (void)setActivePane:(AQTTerminalView *)v
{
    activePane = v;
    [self refreshTitle];
}
- (BOOL)hasActivity { return hasActivity; }
- (void)setHasActivity:(BOOL)b { hasActivity = b; }
- (void)refreshTitle
{
    if (activePane && [activePane session])
        [self setTitle:[[activePane session] displayTitle]];
}

@end

#ifdef AQT_PUMA
@interface AQTWindowContentView : NSView
@end

@implementation AQTWindowContentView
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)r
{
    NSDrawWindowBackground(r);
}
@end
#endif

@implementation AQTWindowController

- (id)init
{
    NSWindow *w;
    NSString *themeName;
    NSRect frame = NSMakeRect(0, 0, 860, 540);
    w = [[NSWindow alloc] initWithContentRect:frame
        styleMask:(NSTitledWindowMask | NSClosableWindowMask |
                   NSMiniaturizableWindowMask | NSResizableWindowMask)
        backing:NSBackingStoreBuffered defer:NO];
    [w setTitle:@"AquaTerm"];
    [w setMinSize:NSMakeSize(480, 300)];
    {
        BOOL restored = [w setFrameUsingName:@"AquaTermMainWindow"];
        [w setFrameAutosaveName:@"AquaTermMainWindow"];
        if (!restored) [w center];
    }
    [w setDelegate:self];
    self = [super initWithWindow:w];
    if (!self) { [w release]; return nil; }
    [w setReleasedWhenClosed:NO];
#ifdef AQT_PUMA
    contentView = [[AQTWindowContentView alloc] initWithFrame:frame];
#else
    contentView = [[NSView alloc] initWithFrame:frame];
#endif
    [w setContentView:contentView];
#ifdef AQT_PUMA
    tabBar = [[AQTNativeTabBar alloc] initWithFrame:
        NSMakeRect(0, [contentView bounds].size.height - AQT_TAB_BAR_HEIGHT,
                   [contentView bounds].size.width, AQT_TAB_BAR_HEIGHT)];
#else
    tabBar = [[AQTTabBarView alloc] initWithFrame:
        NSMakeRect(0, [contentView bounds].size.height - AQT_TAB_BAR_HEIGHT,
                   [contentView bounds].size.width, AQT_TAB_BAR_HEIGHT)];
#endif
    [tabBar setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin)];
    [tabBar setDelegate:self];
    [contentView addSubview:tabBar];
#ifdef AQT_PUMA
    container = nil;
#else
    container = [[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, [contentView bounds].size.width,
                   [contentView bounds].size.height - AQT_TAB_BAR_HEIGHT)];
    [container setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [contentView addSubview:container];
#endif

    busyState = NO;
    busyTimer = [[NSTimer timerWithTimeInterval:0.6
        target:self selector:@selector(busyTick:) userInfo:nil repeats:YES] retain];
    [[NSRunLoop currentRunLoop] addTimer:busyTimer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:busyTimer forMode:NSEventTrackingRunLoopMode];
    tabs = [[NSMutableArray alloc] init];
    selectedIndex = -1;
    themeName = [[NSUserDefaults standardUserDefaults]
        stringForKey:@"AQTThemeName"];
    theme = [[AQTTheme themeNamed:(themeName ? themeName : @"Light")] retain];
    [self newTabAction];
    return self;
}

- (void)dealloc
{
    [busyTimer invalidate];
    [busyTimer release];
    [tabs release];
    [tabBar release];
    [container release];
    [contentView release];
    [theme release];
    [pendingPane release];
    [super dealloc];
}

- (AQTTab *)currentTab
{
    if (selectedIndex < 0 || selectedIndex >= (int)[tabs count]) return nil;
    return [tabs objectAtIndex:selectedIndex];
}

- (AQTTerminalView *)activePane
{
    AQTTab *t = [self currentTab];
    return t ? [t activePane] : nil;
}

- (AQTSession *)newSession
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *shell = [d stringForKey:@"AQTShellPath"];
    int sb = (int)[d integerForKey:@"AQTScrollback"];
    AQTSession *s;
    if (!shell || ![shell length]) {
        const char *env = getenv("SHELL");
        shell = env ? [NSString stringWithUTF8String:env] : @"/bin/bash";
    }
    if (sb < 100) sb = 5000;
    s = [[AQTSession alloc] initWithShell:shell cols:80 rows:24 scrollback:sb];
    return [s autorelease];
}

- (AQTTerminalView *)createPane
{
    AQTSession *s = [self newSession];
    AQTTerminalView *v;
    NSView *base;
    if (!s) return nil;
    base = container ? container : contentView;
    v = [[AQTTerminalView alloc] initWithFrame:[base bounds]
                                        session:s delegate:self];
    [v setTheme:theme];
    return [v autorelease];
}

- (void)newTabAction
{
    AQTTerminalView *v = [self createPane];
    AQTTab *t;
    if (!v) { NSBeep(); return; }
    t = [[AQTTab alloc] initWithRoot:v pane:v title:[[v session] displayTitle]];
#ifdef AQT_PUMA
    {
        NSView *hostView = [[NSView alloc] initWithFrame:[v frame]];
        [hostView setAutoresizingMask:
            (NSViewWidthSizable | NSViewHeightSizable)];
        [v setFrame:[hostView bounds]];
        [v setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
        [hostView addSubview:v];
        [t setHost:hostView];
        [hostView release];
    }
#endif
    [tabs addObject:t];
    [t release];
    [self showTabIndex:(int)[tabs count] - 1];
}

- (void)newTab:(id)sender
{
    (void)sender;
    [self newTabAction];
}

- (void)showTabIndex:(int)index
{
    AQTTab *old = [self currentTab];
    AQTTab *t;
    if (index < 0 || index >= (int)[tabs count]) return;
    [self layoutContent];
    selectedIndex = index;
    t = [tabs objectAtIndex:index];
#ifdef AQT_PUMA
    (void)old;
    container = [t host];
    [[t rootView] setFrame:[container bounds]];
    [[t rootView] setAutoresizingMask:
        (NSViewWidthSizable | NSViewHeightSizable)];
#else
    if (old && [old rootView] && [[old rootView] superview] == container)
        [[old rootView] removeFromSuperview];
    [[t rootView] setFrame:[container bounds]];
    [[t rootView] setAutoresizingMask:
        (NSViewWidthSizable | NSViewHeightSizable)];
    [container addSubview:[t rootView]];
#endif
    [t setHasActivity:NO];
    [[t rootView] setNeedsDisplay:YES];
    [t refreshTitle];
    if ([t activePane] && [[self window] isVisible])
        [[self window] makeFirstResponder:[t activePane]];
    [self updateTabBar];
#ifdef AQT_PUMA
    [[t rootView] setNeedsDisplay:YES];
    [[t rootView] displayIfNeeded];
    [[self window] displayIfNeeded];
#endif
}

- (void)selectTabIndex:(int)index
{
    [self showTabIndex:index];
}

- (void)selectNextTab:(id)sender
{
    int n;
    (void)sender;
    n = (int)[tabs count];
    if (n > 1) [self showTabIndex:(selectedIndex + 1) % n];
}

- (void)selectPreviousTab:(id)sender
{
    int n;
    (void)sender;
    n = (int)[tabs count];
    if (n > 1) [self showTabIndex:(selectedIndex + n - 1) % n];
}

- (void)updateTabBar
{
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableArray *acts = [NSMutableArray array];
    NSMutableArray *hosts = [NSMutableArray array];
    NSEnumerator *e = [tabs objectEnumerator];
    AQTTab *t;
    while ((t = [e nextObject])) {
        [titles addObject:[t title]];
        [acts addObject:[NSNumber numberWithBool:[t hasActivity]]];
        [hosts addObject:([t host] ? [t host] : (NSView *)[NSNull null])];
    }
#ifdef AQT_PUMA
    [tabBar setTitles:titles selectedIndex:selectedIndex
           activities:acts hosts:hosts];
#else
    [tabBar setTitles:titles selectedIndex:selectedIndex activities:acts];
#endif
    t = [self currentTab];
    if (t && [[t title] length]) {
        NSString *wt = [t title];
        if (![[[self window] title] isEqualToString:wt])
            [[self window] setTitle:wt];
    }
    [self layoutContent];
}

- (void)layoutContent
{
    NSRect cb = [contentView bounds];
    BOOL show = ([tabs count] > 1);
#ifdef AQT_PUMA
    {
        NSTabViewType tt = show ? NSTopTabsBezelBorder : NSNoTabsNoBorder;
        BOOL relayout = NO;
        if ([tabBar tabViewType] != tt) {
            relayout = YES;
            [tabBar setTabViewType:tt];
            if (!show) {
                AQTTab *t = [self currentTab];
                if (t && [t host])
                    [[t host] setFrame:cb];
            }
        }
        if (!show) {
            if (!NSEqualRects([tabBar frame], cb)) {
                relayout = YES;
                [tabBar setFrame:cb];
            }
            if (relayout) {
                [contentView setNeedsDisplay:YES];
                [tabBar setNeedsDisplay:YES];
                {
                    AQTTab *t = [self currentTab];
                    if (t && [t rootView])
                        [[t rootView] setNeedsDisplay:YES];
                }
            }
            return;
        }
        if (relayout) {
            [contentView setNeedsDisplay:YES];
            [tabBar setNeedsDisplay:YES];
        }
    }
#else
    [tabBar setHidden:!show];
#endif
    if (show) {
#ifdef AQT_PUMA
        /* Native NSTabView insets its content by 10 px on the left/right and
           13 px on the bottom.  Offset the tab view so the terminal has
           consistent visible outer margins on all sides; the top margin is
           intentionally 2 px tighter than the sides/bottom. */
        {
            NSRect f = NSMakeRect(1.0f, -2.0f,
                                  cb.size.width - 2.0f,
                                  cb.size.height - 5.0f);
            if (!NSEqualRects([tabBar frame], f)) {
                [tabBar setFrame:f];
                [contentView setNeedsDisplay:YES];
                [tabBar setNeedsDisplay:YES];
            }
        }
#else
        {
            NSRect tf = NSMakeRect(0, cb.size.height - AQT_TAB_BAR_HEIGHT,
                                   cb.size.width, AQT_TAB_BAR_HEIGHT);
            NSRect cf = NSMakeRect(0, 0, cb.size.width,
                                   cb.size.height - AQT_TAB_BAR_HEIGHT);
            if (!NSEqualRects([tabBar frame], tf))
                [tabBar setFrame:tf];
            if (!NSEqualRects([container frame], cf))
                [container setFrame:cf];
        }
#endif
    } else {
        if (!NSEqualRects([container frame], cb))
            [container setFrame:cb];
    }
}


- (void)showWindow:(id)sender
{
    [super showWindow:sender];
    [[self window] makeKeyAndOrderFront:self];
    if ([self activePane])
        [[self window] makeFirstResponder:[self activePane]];
}

- (AQTTab *)tabForView:(NSView *)view
{
    NSView *v = view;
    while (v) {
        NSEnumerator *e = [tabs objectEnumerator];
        AQTTab *t;
        while ((t = [e nextObject]))
            if ([t rootView] == v) return t;
        v = [v superview];
    }
    return nil;
}

- (AQTTerminalView *)firstPaneInView:(NSView *)v
{
    NSEnumerator *e;
    NSView *sub;
    AQTTerminalView *p;
    if ([v isKindOfClass:[AQTTerminalView class]])
        return (AQTTerminalView *)v;
    e = [[v subviews] objectEnumerator];
    while ((sub = [e nextObject])) {
        p = [self firstPaneInView:sub];
        if (p) return p;
    }
    return nil;
}

- (void)collectPanes:(NSMutableArray *)arr inView:(NSView *)v
{
    NSEnumerator *e;
    NSView *sub;
    if ([v isKindOfClass:[AQTTerminalView class]]) {
        [arr addObject:v];
        return;
    }
    e = [[v subviews] objectEnumerator];
    while ((sub = [e nextObject])) [self collectPanes:arr inView:sub];
}


- (void)makeActivePane:(AQTTerminalView *)v
{
    AQTTab *t = [self tabForView:v];
    if (!t) return;
    [t setActivePane:v];
    [self updateTabBar];
}

- (void)closeTabIndex:(int)idx
{
    AQTTab *t;
    if (idx < 0 || idx >= (int)[tabs count]) return;
    if ([tabs count] == 1) {
        [[self window] performClose:self];
        return;
    }
    t = [tabs objectAtIndex:idx];
#ifndef AQT_PUMA
    if ([[t rootView] superview] == container)
        [[t rootView] removeFromSuperview];
#endif
    [tabs removeObjectAtIndex:idx];
    if (idx < selectedIndex) selectedIndex--;
    else if (idx == selectedIndex && selectedIndex >= (int)[tabs count])
        selectedIndex = (int)[tabs count] - 1;
    if (selectedIndex < 0) selectedIndex = 0;
    [self layoutContent];
    t = [self currentTab];
    if (t) {
#ifdef AQT_PUMA
        container = [t host];
        [[t rootView] setFrame:[container bounds]];
#else
        [[t rootView] setFrame:[container bounds]];
        [[t rootView] setAutoresizingMask:
            (NSViewWidthSizable | NSViewHeightSizable)];
        [container addSubview:[t rootView]];
#endif
        [[t rootView] setNeedsDisplay:YES];
        [t refreshTitle];
        if ([t activePane] && [[self window] isVisible])
            [[self window] makeFirstResponder:[t activePane]];
    }
    [self updateTabBar];
#ifdef AQT_PUMA
    [[t rootView] setNeedsDisplay:YES];
    [[t rootView] displayIfNeeded];
    [[self window] displayIfNeeded];
#endif
}

- (void)splitActive:(BOOL)vertical
{
    AQTTab *tab = [self currentTab];
    AQTTerminalView *pane = [tab activePane];
    AQTTerminalView *nv;
    NSView *parent;
    NSRect f;
    AQTSplitView *sp;
    NSArray *parentSubs = nil;
    if (!pane) return;
    parent = [pane superview];
    if (!parent) return;
    nv = [self createPane];
    if (!nv) { NSBeep(); return; }
    [nv setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    f = [pane frame];

    if ([parent isKindOfClass:[NSSplitView class]] &&
        [(NSSplitView *)parent isVertical] == (BOOL)vertical) {
        NSArray *old = [[parent subviews] copy];
        NSMutableArray *order = [NSMutableArray array];
        NSEnumerator *e = [old objectEnumerator];
        NSView *v;
        BOOL inserted = NO;
        while ((v = [e nextObject])) {
            [order addObject:v];
            if (v == (NSView *)pane) {
                [order addObject:nv];
                inserted = YES;
            }
        }
        if (!inserted) [order addObject:nv];
        [self rebuildSubviewsOf:parent order:order replacing:nil with:nil];
        [old release];
        [self equalizeSplitView:(NSSplitView *)parent];
        [pane setNeedsDisplay:YES];
        [nv setNeedsDisplay:YES];
        [pane refreshLayout];
        [nv refreshLayout];
        [tab setActivePane:nv];
        [self updateTabBar];
        [[self window] makeFirstResponder:nv];
        [nv setNeedsDisplay:YES];
        return;
    }

    sp = [[AQTSplitView alloc] initWithFrame:f];
    [sp setVertical:vertical];
    if (parent != container) parentSubs = [[parent subviews] copy];
    [pane retain];
    [pane removeFromSuperview];
    [pane setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [sp addSubview:pane];
    [sp addSubview:nv];
    [self equalizeSplitView:sp];
    if (parent == container) {
        [tab setRootView:sp];
        [container addSubview:sp];
        [sp setFrame:f];
        [sp setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    } else {
        [sp setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
        [sp setFrame:f];
        [self rebuildSubviewsOf:parent order:parentSubs replacing:pane with:sp];
        [parentSubs release];
    }
    [pane setNeedsDisplay:YES];
    [nv setNeedsDisplay:YES];
    [sp setNeedsDisplay:YES];
    [pane refreshLayout];
    [nv refreshLayout];
    [pane release];
    [sp release];
    [tab setActivePane:nv];
    [self updateTabBar];
    [[self window] makeFirstResponder:nv];
    [nv setNeedsDisplay:YES];
}

- (void)splitVertical:(id)sender
{
    (void)sender;
    [self splitActive:YES];
}

- (void)splitHorizontal:(id)sender
{
    (void)sender;
    [self splitActive:NO];
}

- (void)rebuildSubviewsOf:(NSView *)parent order:(NSArray *)order
               replacing:(NSView *)oldView with:(NSView *)newView
{
    NSArray *current = [[parent subviews] copy];
    NSEnumerator *e;
    NSView *v;
    for (e = [current objectEnumerator]; (v = [e nextObject]); )
        [v removeFromSuperview];
    [current release];
    for (e = [order objectEnumerator]; (v = [e nextObject]); ) {
        if (v == oldView) [parent addSubview:newView];
        else [parent addSubview:v];
    }
    if ([parent isKindOfClass:[NSSplitView class]])
        [(NSSplitView *)parent adjustSubviews];
}

- (void)equalizeSplitView:(NSSplitView *)sp
{
    NSArray *subs = [sp subviews];
    int n = (int)[subs count];
    int i;
    NSRect b;
    float div;
    if (n < 1) return;
    b = [sp bounds];
    div = [sp dividerThickness];
    if ([sp isVertical]) {
        float w = (b.size.width - (float)(n - 1) * div) / (float)n;
        if (w < 1.0f) w = 1.0f;
        for (i = 0; i < n; i++) {
            NSView *v = [subs objectAtIndex:i];
            [v setFrame:NSMakeRect((float)i * (w + div), 0,
                                   w, b.size.height)];
        }
    } else {
        float h = (b.size.height - (float)(n - 1) * div) / (float)n;
        if (h < 1.0f) h = 1.0f;
        for (i = 0; i < n; i++) {
            NSView *v = [subs objectAtIndex:i];
            [v setFrame:NSMakeRect(0,
                b.size.height - (float)(i + 1) * h - (float)i * div,
                b.size.width, h)];
        }
    }
    [sp adjustSubviews];
}

- (void)closePaneOrTab:(id)sender
{
    AQTTab *tab = [self currentTab];
    AQTTerminalView *pane = [tab activePane];
    NSView *parent;
    (void)sender;
    if (!pane) return;
    parent = [pane superview];
    if (!parent) {
        [self closeTabIndex:selectedIndex];
        return;
    }
    if (parent == container || [tab rootView] == (NSView *)pane) {
        if ([tabs count] <= 1) {
            [self closeTabIndex:selectedIndex];
            return;
        }
        if (autoClosing) {
            [self closeTabIndex:selectedIndex];
            return;
        }
        [self closeTabWithConfirmation:selectedIndex];
        return;
    }
    if ([parent isKindOfClass:[NSSplitView class]]) {
        [self closeSplitPaneWithConfirmation:pane];
        return;
    }
    [self updateTabBar];
}

- (void)closeSplitPaneWithConfirmation:(AQTTerminalView *)pane
{
    AQTSession *s;
    if (!pane || paneCloseSheetVisible) return;
    s = [pane session];
    if (!s || ![s isBusy] ||
        ![[NSUserDefaults standardUserDefaults] boolForKey:@"AQTConfirmTabClose"]) {
        [self closeSplitPane:pane];
        return;
    }
    pendingPane = [pane retain];
    paneCloseSheetVisible = YES;
    [NSApp activateIgnoringOtherApps:YES];
    NSBeginAlertSheet(@"Close split pane?", @"Terminate", @"Cancel", nil,
        [self window], self,
        @selector(paneCloseSheetDidEnd:returnCode:contextInfo:),
        NULL, NULL,
        @"All processes in this pane will be terminated.");
}

- (void)paneCloseSheetDidEnd:(NSWindow *)sheet returnCode:(int)code
                 contextInfo:(void *)ctx
{
    (void)sheet; (void)ctx;
    paneCloseSheetVisible = NO;
    if (code == NSAlertDefaultReturn) {
        [self performSelector:@selector(closePendingPane)
                   withObject:nil afterDelay:0.0];
    } else {
        [pendingPane release];
        pendingPane = nil;
    }
}

- (void)closePendingPane
{
    AQTTerminalView *p = pendingPane;
    pendingPane = nil;
    if (p) {
        [self closeSplitPane:p];
        [p release];
    }
}

- (void)closeSplitPane:(AQTTerminalView *)pane
{
    AQTTab *tab = [self tabForView:pane];
    NSView *parent;
    NSArray *subs;
    NSView *sibling = nil;
    NSView *grand;
    NSRect f;
    NSArray *grandSubs = nil;
    NSEnumerator *e;
    NSView *sub;
    if (!tab || !pane) return;
    parent = [pane superview];
    if (!parent || ![parent isKindOfClass:[NSSplitView class]]) return;
    subs = [parent subviews];
    grand = [parent superview];
    f = [parent frame];
    if ([subs count] > 2) {
        [pane removeFromSuperview];
        [self equalizeSplitView:(NSSplitView *)parent];
        {
            NSArray *left = [parent subviews];
            if ([left count] > 0) {
                AQTTerminalView *np =
                    [self firstPaneInView:[left objectAtIndex:0]];
                if (np) {
                    [tab setActivePane:np];
                    [[self window] makeFirstResponder:np];
                    [np refreshLayout];
                }
            }
        }
        [self updateTabBar];
        return;
    }
    e = [subs objectEnumerator];
    while ((sub = [e nextObject])) if (sub != (NSView *)pane) sibling = sub;
    if (!sibling) return;
    if (grand != container && [grand isKindOfClass:[NSSplitView class]])
        grandSubs = [[grand subviews] copy];
    [sibling retain];
    [sibling removeFromSuperview];
    if (grand == container) {
        [parent removeFromSuperview];
        [tab setRootView:sibling];
        [container addSubview:sibling];
        [sibling setFrame:[container bounds]];
    } else {
        [sibling setFrame:f];
        [parent removeFromSuperview];
        if (grandSubs) {
            [self rebuildSubviewsOf:grand order:grandSubs replacing:parent
                                with:sibling];
            [grandSubs release];
        } else {
            [grand addSubview:sibling];
            if ([grand isKindOfClass:[NSSplitView class]])
                [(NSSplitView *)grand adjustSubviews];
        }
    }
    [sibling setNeedsDisplay:YES];
    if ([sibling isKindOfClass:[AQTTerminalView class]])
        [(AQTTerminalView *)sibling refreshLayout];
    [sibling release];
    {
        AQTTerminalView *np = [self firstPaneInView:sibling];
        if (np) {
            [tab setActivePane:np];
            [[self window] makeFirstResponder:np];
        }
    }
    [self updateTabBar];
}

- (void)closeWindowAction:(id)sender
{
    [[self window] performClose:sender];
}

- (void)focusPaneByDelta:(int)delta
{
    AQTTab *tab = [self currentTab];
    NSMutableArray *panes = [NSMutableArray array];
    AQTTerminalView *cur;
    int i, n;
    if (!tab) return;
    [self collectPanes:panes inView:[tab rootView]];
    n = (int)[panes count];
    if (n < 2) return;
    cur = [tab activePane];
    for (i = 0; i < n; i++) if ([panes objectAtIndex:i] == cur) break;
    i = (i + delta + n) % n;
    [[self window] makeFirstResponder:[panes objectAtIndex:i]];
}

- (void)focusNextPane:(id)sender
{
    (void)sender;
    [self focusPaneByDelta:1];
}

- (void)focusPreviousPane:(id)sender
{
    (void)sender;
    [self focusPaneByDelta:-1];
}

- (void)applyThemeName:(NSString *)name
{
    AQTTheme *t = [AQTTheme themeNamed:name];
    NSEnumerator *te;
    AQTTab *tab;
    if (!t) return;
    [theme release];
    theme = [t retain];
    te = [tabs objectEnumerator];
    while ((tab = [te nextObject])) {
        NSMutableArray *panes = [NSMutableArray array];
        NSEnumerator *pe;
        AQTTerminalView *v;
        [self collectPanes:panes inView:[tab rootView]];
        pe = [panes objectEnumerator];
        while ((v = [pe nextObject])) [v setTheme:theme];
    }
    [self updateTabBar];
}

- (void)applyPreferencesToAll
{
    NSEnumerator *te;
    AQTTab *tab;
    NSString *tn = [[NSUserDefaults standardUserDefaults]
                    stringForKey:@"AQTThemeName"];
    if (tn) [self applyThemeName:tn];
    te = [tabs objectEnumerator];
    while ((tab = [te nextObject])) {
        NSMutableArray *panes = [NSMutableArray array];
        NSEnumerator *pe;
        AQTTerminalView *v;
        [self collectPanes:panes inView:[tab rootView]];
        pe = [panes objectEnumerator];
        while ((v = [pe nextObject])) [v applyPreferences];
    }
}

- (void)tabBar:(AQTTabBarView *)bar didSelectTab:(int)index
{
    (void)bar;
    [self showTabIndex:index];
}

- (void)tabBar:(AQTTabBarView *)bar didCloseTab:(int)index
{
    (void)bar;
    [self closeTabWithConfirmation:index];
}

- (void)tabBarDidRequestNewTab:(AQTTabBarView *)bar
{
    (void)bar;
    [self newTabAction];
}

- (void)terminalViewDidBecomeActive:(AQTTerminalView *)view
{
    [self makeActivePane:view];
}

- (void)terminalView:(AQTTerminalView *)view didChangeTitle:(NSString *)title
{
    AQTTab *t = [self tabForView:view];
    (void)title;
    if (!t) return;
    [t refreshTitle];
    if (t == [self currentTab]) [self updateTabBar];
}

- (void)terminalViewDidExit:(AQTTerminalView *)view
{
    AQTTab *t = [self tabForView:view];
    int idx;
    if (!t) return;
    [t setActivePane:view];
    idx = (int)[tabs indexOfObject:t];
    if (idx >= 0) [self showTabIndex:idx];
    [self retain];
    autoClosing = YES;
    [self closePaneOrTab:nil];
    autoClosing = NO;
    [self release];
}

- (void)terminalViewRequestNextTab:(AQTTerminalView *)view
{
    (void)view;
    [self selectNextTab:nil];
}

- (void)terminalViewRequestPreviousTab:(AQTTerminalView *)view
{
    (void)view;
    [self selectPreviousTab:nil];
}

- (void)terminalViewRequestNextPane:(AQTTerminalView *)view
{
    (void)view;
    [self focusNextPane:nil];
}

- (void)terminalViewRequestPreviousPane:(AQTTerminalView *)view
{
    (void)view;
    [self focusPreviousPane:nil];
}

- (void)terminalViewDidProduceOutput:(AQTTerminalView *)view
{
    AQTTab *t = [self tabForView:view];
    if (!t) return;
    if (t == [self currentTab]) {
        if ([t hasActivity]) [t setHasActivity:NO];
        return;
    }
    if (![t hasActivity]) {
        [t setHasActivity:YES];
        [self updateTabBar];
    }
}

- (AQTTerminalView *)paneAtScreenPoint:(NSPoint)p
{
    NSPoint win = [[self window] convertScreenToBase:p];
    NSView *hit = [[[self window] contentView] hitTest:win];
    while (hit && ![hit isKindOfClass:[AQTTerminalView class]])
        hit = [hit superview];
    return (AQTTerminalView *)hit;
}

- (void)terminalViewBeginPaneDrag:(AQTTerminalView *)view
{
    dragSource = view;
    dragTarget = nil;
}

- (void)terminalView:(AQTTerminalView *)view paneDragMovedToScreen:(NSPoint)p
{
    AQTTerminalView *t = [self paneAtScreenPoint:p];
    if (t == view) t = nil;
    if (t && [self tabForView:t] != [self tabForView:view]) t = nil;
    if (t != dragTarget) {
        [dragTarget setDropHighlight:NO];
        dragTarget = t;
        [dragTarget setDropHighlight:YES];
    }
}

- (void)terminalView:(AQTTerminalView *)view endPaneDragAtScreen:(NSPoint)p
{
    AQTTerminalView *t = [self paneAtScreenPoint:p];
    if (t == view) t = nil;
    if (t && [self tabForView:t] != [self tabForView:view]) t = nil;
    [dragTarget setDropHighlight:NO];
    [t setDropHighlight:NO];
    if (t) {
        [self swapPane:view withPane:t];
    }
    dragTarget = nil;
    dragSource = nil;
}

- (void)swapPane:(AQTTerminalView *)a withPane:(AQTTerminalView *)b
{
    AQTTab *t = [self tabForView:a];
    AQTSession *sa, *sb;
    if (!t || a == b || t != [self tabForView:b]) return;
    sa = [[a session] retain];
    sb = [[b session] retain];
    [a takeSession:sb];
    [b takeSession:sa];
    /* takeSession: clears the old session's delegate.  Because the sessions
       are exchanged, the second call clears the delegate the first call
       installed on the other view.  Reinstall both after the swap. */
    [sb setDelegate:(id)a];
    [sa setDelegate:(id)b];
    [a setNeedsDisplay:YES];
    [b setNeedsDisplay:YES];
    [sa release];
    [sb release];
    [t setActivePane:b];
    [t refreshTitle];
    [[self window] makeFirstResponder:b];
    [self updateTabBar];
}

- (void)windowDidResize:(NSNotification *)n
{
    (void)n;
    [self layoutContent];
}

- (BOOL)tabHasBusyProcess:(AQTTab *)tab
{
    NSMutableArray *panes;
    NSEnumerator *pe;
    AQTTerminalView *v;
    if (!tab) return NO;
    panes = [NSMutableArray array];
    [self collectPanes:panes inView:[tab rootView]];
    pe = [panes objectEnumerator];
    while ((v = [pe nextObject])) {
        AQTSession *s = [v session];
        if (s && [s isBusy]) return YES;
    }
    return NO;
}

- (BOOL)hasBusyProcess
{
    NSEnumerator *te = [tabs objectEnumerator];
    AQTTab *tab;
    while ((tab = [te nextObject])) {
        if ([self tabHasBusyProcess:tab]) return YES;
    }
    return NO;
}

- (void)busyTick:(NSTimer *)t
{
    (void)t;
    [self updateBusyState];
    [self refreshAllTitles];
}

- (void)refreshAllTitles
{
    NSEnumerator *e = [tabs objectEnumerator];
    AQTTab *tab;
    while ((tab = [e nextObject])) [tab refreshTitle];
    [self updateTabBar];
}

- (void)updateBusyState
{
    BOOL busy = [self hasBusyProcess];
    if (busy == busyState) return;
    busyState = busy;
    [[self window] setDocumentEdited:busy];
}

- (BOOL)windowShouldClose:(NSWindow *)sender
{
    id delegate = [NSApp delegate];
    if (autoClosing) return YES;
    if ([delegate respondsToSelector:@selector(isQuitting)] &&
        [(AQTAppDelegate *)delegate isQuitting])
        return YES;
    if (closeConfirmed) return YES;
    if (closeSheetVisible) return NO;
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"AQTConfirmWindowClose"])
        return YES;
    if (![self hasBusyProcess]) return YES;
    closeSheetVisible = YES;
    [NSApp activateIgnoringOtherApps:YES];
    NSBeginAlertSheet(@"Close window?", @"Terminate", @"Cancel", nil,
        sender, self,
        @selector(closeSheetDidEnd:returnCode:contextInfo:),
        NULL, NULL,
        @"All processes in this window will be terminated.");
    return NO;
}

- (void)closeSheetDidEnd:(NSWindow *)sheet returnCode:(int)code
             contextInfo:(void *)ctx
{
    (void)sheet; (void)ctx;
    closeSheetVisible = NO;
    if (code == NSAlertDefaultReturn) {
        closeConfirmed = YES;
        [self performSelector:@selector(finishWindowClose)
                   withObject:nil afterDelay:0.0];
    }
}

- (void)finishWindowClose
{
    [[self window] close];
}

- (void)closeTabWithConfirmation:(int)idx
{
    if (idx < 0 || idx >= (int)[tabs count]) return;
    if ([tabs count] <= 1) {
        [self closeTabIndex:idx];
        return;
    }
    if (autoClosing ||
        ![[NSUserDefaults standardUserDefaults] boolForKey:@"AQTConfirmTabClose"] ||
        ![self tabHasBusyProcess:[tabs objectAtIndex:idx]]) {
        [self closeTabIndex:idx];
        return;
    }
    if (tabCloseSheetVisible) return;
    pendingTabIndex = idx;
    tabCloseSheetVisible = YES;
    [NSApp activateIgnoringOtherApps:YES];
    NSBeginAlertSheet(@"Close tab?", @"Terminate", @"Cancel", nil,
        [self window], self,
        @selector(tabCloseSheetDidEnd:returnCode:contextInfo:),
        NULL, NULL,
        @"All processes in this tab will be terminated.");
}

- (void)tabCloseSheetDidEnd:(NSWindow *)sheet returnCode:(int)code
                contextInfo:(void *)ctx
{
    (void)sheet; (void)ctx;
    tabCloseSheetVisible = NO;
    if (code == NSAlertDefaultReturn) {
        [self performSelector:@selector(closePendingTab)
                   withObject:nil afterDelay:0.0];
    } else {
        pendingTabIndex = -1;
    }
}

- (void)closePendingTab
{
    int idx = pendingTabIndex;
    pendingTabIndex = -1;
    if (idx >= 0 && idx < (int)[tabs count])
        [self closeTabIndex:idx];
}

- (void)windowWillClose:(NSNotification *)n
{
    (void)n;
    if (busyTimer) {
        [busyTimer invalidate];
        [busyTimer release];
        busyTimer = nil;
    }
}

- (void)windowDidBecomeKey:(NSNotification *)n
{
    (void)n;
    [[self activePane] focusChanged:YES];
    [[self activePane] updateCursorNow];
}

- (void)windowDidResignKey:(NSNotification *)n
{
    (void)n;
    [[self activePane] focusChanged:NO];
}

@end
