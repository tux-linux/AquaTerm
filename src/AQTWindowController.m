#import "AQTWindowController.h"
#import "AQTSplitView.h"
#import "AQTSession.h"
#import "AQTTheme.h"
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
- (AQTTerminalView *)activePane { return activePane; }
- (void)setActivePane:(AQTTerminalView *)v
{
    activePane = v;
    [self refreshTitle];
}
- (void)refreshTitle
{
    if (activePane && [activePane session])
        [self setTitle:[[activePane session] title]];
}

@end

@implementation AQTWindowController

- (id)init
{
    NSWindow *w;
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
    contentView = [[NSView alloc] initWithFrame:frame];
    [w setContentView:contentView];
    tabBar = [[AQTTabBarView alloc] initWithFrame:
        NSMakeRect(0, [contentView bounds].size.height - 26.0f,
                   [contentView bounds].size.width, 26.0f)];
    [tabBar setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin)];
    [tabBar setDelegate:self];
    [contentView addSubview:tabBar];
    container = [[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, [contentView bounds].size.width,
                   [contentView bounds].size.height - 26.0f)];
    [container setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [contentView addSubview:container];
    tabs = [[NSMutableArray alloc] init];
    selectedIndex = -1;
    theme = [[AQTTheme themeNamed:
        ([[NSUserDefaults standardUserDefaults] stringForKey:@"AQTThemeName"]
         ?: @"Light")] retain];
    [self newTabAction];
    return self;
}

- (void)dealloc
{
    [tabs release];
    [tabBar release];
    [container release];
    [contentView release];
    [theme release];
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
    if (!s) return nil;
    v = [[AQTTerminalView alloc] initWithFrame:[container bounds]
                                        session:s delegate:self];
    [v setTheme:theme];
    return [v autorelease];
}

- (void)newTabAction
{
    AQTTerminalView *v = [self createPane];
    AQTTab *t;
    if (!v) { NSBeep(); return; }
    t = [[AQTTab alloc] initWithRoot:v pane:v title:[[v session] title]];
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
    if (old && [old rootView] && [[old rootView] superview] == container)
        [[old rootView] removeFromSuperview];
    selectedIndex = index;
    t = [tabs objectAtIndex:index];
    [[t rootView] setFrame:[container bounds]];
    [[t rootView] setAutoresizingMask:
        (NSViewWidthSizable | NSViewHeightSizable)];
    [container addSubview:[t rootView]];
    [[t rootView] setNeedsDisplay:YES];
    [t refreshTitle];
    if ([t activePane] && [[self window] isVisible])
        [[self window] makeFirstResponder:[t activePane]];
    [self updateTabBar];
}

- (void)selectTabIndex:(int)index
{
    [self showTabIndex:index];
}

- (void)selectNextTab:(id)sender
{
    (void)sender;
    int n = (int)[tabs count];
    if (n > 1) [self showTabIndex:(selectedIndex + 1) % n];
}

- (void)selectPreviousTab:(id)sender
{
    (void)sender;
    int n = (int)[tabs count];
    if (n > 1) [self showTabIndex:(selectedIndex + n - 1) % n];
}

- (void)updateTabBar
{
    NSMutableArray *titles = [NSMutableArray array];
    NSEnumerator *e = [tabs objectEnumerator];
    AQTTab *t;
    while ((t = [e nextObject])) [titles addObject:[t title]];
    [tabBar setTitles:titles selectedIndex:selectedIndex];
    t = [self currentTab];
    if (t && [[t title] length]) [[self window] setTitle:[t title]];
    [self layoutContent];
}

- (void)layoutContent
{
    NSRect cb = [contentView bounds];
    BOOL show = ([tabs count] > 1);
    [tabBar setHidden:!show];
    if (show) {
        [tabBar setFrame:NSMakeRect(0, cb.size.height - 26.0f,
                                    cb.size.width, 26.0f)];
        [container setFrame:NSMakeRect(0, 0, cb.size.width,
                                       cb.size.height - 26.0f)];
    } else {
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
    if ([[t rootView] superview] == container)
        [[t rootView] removeFromSuperview];
    [tabs removeObjectAtIndex:idx];
    if (idx < selectedIndex) selectedIndex--;
    else if (idx == selectedIndex && selectedIndex >= (int)[tabs count])
        selectedIndex = (int)[tabs count] - 1;
    if (selectedIndex < 0) selectedIndex = 0;
    [self layoutContent];
    t = [self currentTab];
    if (t) {
        [[t rootView] setFrame:[container bounds]];
        [[t rootView] setAutoresizingMask:
            (NSViewWidthSizable | NSViewHeightSizable)];
        [container addSubview:[t rootView]];
        [[t rootView] setNeedsDisplay:YES];
        [t refreshTitle];
        if ([t activePane] && [[self window] isVisible])
            [[self window] makeFirstResponder:[t activePane]];
    }
    [self updateTabBar];
}

- (void)splitActive:(BOOL)vertical
{
    AQTTab *tab = [self currentTab];
    AQTTerminalView *pane = [tab activePane];
    AQTTerminalView *nv;
    NSView *parent;
    NSRect f;
    AQTSplitView *sp;
    if (!pane) return;
    parent = [pane superview];
    if (!parent) return;
    nv = [self createPane];
    if (!nv) { NSBeep(); return; }
    f = [pane frame];
    sp = [[AQTSplitView alloc] initWithFrame:f];
    [sp setVertical:vertical];
    [pane retain];
    [pane removeFromSuperview];
    [pane setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [nv setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [sp addSubview:pane];
    [sp addSubview:nv];
    {
        NSRect b = [sp bounds];
        if (vertical) {
            [pane setFrame:NSMakeRect(0, 0, (b.size.width - 1.0f) / 2.0f, b.size.height)];
            [nv setFrame:NSMakeRect((b.size.width + 1.0f) / 2.0f, 0,
                                    (b.size.width - 1.0f) / 2.0f, b.size.height)];
        } else {
            [pane setFrame:NSMakeRect(0, (b.size.height + 1.0f) / 2.0f,
                                      b.size.width, (b.size.height - 1.0f) / 2.0f)];
            [nv setFrame:NSMakeRect(0, 0, b.size.width, (b.size.height - 1.0f) / 2.0f)];
        }
    }
    if (parent == container) {
        [tab setRootView:sp];
        [container addSubview:sp];
        [sp setFrame:f];
        [sp setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    } else {
        [sp setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
        [parent addSubview:sp];
        [sp setFrame:f];
        if ([parent isKindOfClass:[NSSplitView class]])
            [(NSSplitView *)parent adjustSubviews];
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

- (void)closePaneOrTab:(id)sender
{
    AQTTab *tab = [self currentTab];
    AQTTerminalView *pane = [tab activePane];
    NSView *parent;
    (void)sender;
    if (!pane) return;
    parent = [pane superview];
    if (!parent || parent == container || [tab rootView] == (NSView *)pane) {
        [self closeTabIndex:selectedIndex];
        return;
    }
    if ([parent isKindOfClass:[NSSplitView class]]) {
        NSArray *subs = [parent subviews];
        NSView *sibling = nil;
        NSView *grand = [parent superview];
        NSRect f = [parent frame];
        NSEnumerator *e = [subs objectEnumerator];
        NSView *sub;
        while ((sub = [e nextObject])) if (sub != (NSView *)pane) sibling = sub;
        if (!sibling) return;
        [sibling retain];
        [sibling removeFromSuperview];
        [parent removeFromSuperview];
        if (grand == container) {
            [tab setRootView:sibling];
            [container addSubview:sibling];
            [sibling setFrame:[container bounds]];
        } else {
            [grand addSubview:sibling];
            [sibling setFrame:f];
            if ([grand isKindOfClass:[NSSplitView class]])
                [(NSSplitView *)grand adjustSubviews];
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
    [self closeTabIndex:index];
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
    [self closePaneOrTab:nil];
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

- (void)windowDidBecomeKey:(NSNotification *)n
{
    (void)n;
    [[self activePane] focusChanged:YES];
}

- (void)windowDidResignKey:(NSNotification *)n
{
    (void)n;
    [[self activePane] focusChanged:NO];
}

@end
