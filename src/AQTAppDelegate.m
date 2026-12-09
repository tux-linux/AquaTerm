#import "AQTAppDelegate.h"
#import "AQTWindowController.h"
#import "AQTPreferencesController.h"
#import "AQTTheme.h"

static NSMenuItem *add_item(NSMenu *m, NSString *title, SEL action,
                            NSString *key, unsigned mask, id target)
{
    NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:title
        action:action keyEquivalent:(key ? key : @"")];
    if (mask) [it setKeyEquivalentModifierMask:mask];
    if (target) [it setTarget:target];
    [m addItem:it];
    [it release];
    return it;
}

@interface AQTAppDelegate (Private)
- (void)setThemeName:(NSString *)name;
- (void)quitSheetDidEnd:(NSAlert *)a returnCode:(int)code
            contextInfo:(void *)ctx;
@end

@implementation AQTAppDelegate

- (void)applicationWillFinishLaunching:(NSNotification *)n
{
    NSArray *args = [[NSProcessInfo processInfo] arguments];
    NSEnumerator *ae = [args objectEnumerator];
    NSString *arg;
    (void)n;
    while ((arg = [ae nextObject])) {
        if ([arg isEqualToString:@"--demo"]) demoMode = YES;
        if ([arg isEqualToString:@"--demo-dark"]) {
            demoMode = YES; demoDark = YES;
        }
    }
    if (demoDark)
        [[NSUserDefaults standardUserDefaults] setObject:@"Dark"
                                                 forKey:@"AQTThemeName"];
    [self installMenu];
}

- (void)installMenu
{
    NSMenu *mainMenu, *appMenu, *shell, *edit, *view, *win, *help;
    NSMenuItem *item, *sub;

    mainMenu = [[NSMenu alloc] initWithTitle:@"AquaTerm"];
    [mainMenu setValue:@"NSMainMenu" forKey:@"name"];
    item = [[NSMenuItem alloc] initWithTitle:@"" action:nil keyEquivalent:@""];
    [mainMenu addItem:item];
    appMenu = [[NSMenu alloc] initWithTitle:@""];
    [appMenu setValue:@"NSAppleMenu" forKey:@"name"];
    add_item(appMenu, @"About AquaTerm", @selector(showAbout:), @"", 0, self);
    [appMenu addItem:[NSMenuItem separatorItem]];
    add_item(appMenu, [NSString stringWithFormat:@"Preferences%C", (unichar)0x2026],
             @selector(showPreferences:), @",",
             NSCommandKeyMask, self);
    [appMenu addItem:[NSMenuItem separatorItem]];
    add_item(appMenu, @"Hide AquaTerm", @selector(hide:), @"h", NSCommandKeyMask, nil);
    add_item(appMenu, @"Hide Others", @selector(hideOtherApplications:), @"h",
             NSCommandKeyMask | NSAlternateKeyMask, nil);
    add_item(appMenu, @"Show All", @selector(unhideAllApplications:), @"", 0, nil);
    [appMenu addItem:[NSMenuItem separatorItem]];
    add_item(appMenu, @"Quit AquaTerm", @selector(terminate:), @"q", NSCommandKeyMask, nil);
    [item setSubmenu:appMenu];
    [appMenu release];
    [item release];

    item = [[NSMenuItem alloc] initWithTitle:@"Shell" action:nil keyEquivalent:@""];
    [mainMenu addItem:item];
    shell = [[NSMenu alloc] initWithTitle:@"Shell"];
    add_item(shell, @"New Window", @selector(newWindow:), @"n", NSCommandKeyMask, self);
    add_item(shell, @"New Tab", @selector(newTab:), @"t", NSCommandKeyMask, self);
    add_item(shell, @"Close Tab / Pane", @selector(closePaneOrTab:), @"w",
             NSCommandKeyMask, self);
    add_item(shell, @"Close Window", @selector(closeWindowAction:), @"W",
             NSCommandKeyMask | NSShiftKeyMask, self);
    [shell addItem:[NSMenuItem separatorItem]];
    add_item(shell, @"Split Pane Left/Right", @selector(splitVertical:), @"d",
             NSCommandKeyMask, self);
    add_item(shell, @"Split Pane Top/Bottom", @selector(splitHorizontal:), @"D",
             NSCommandKeyMask | NSShiftKeyMask, self);
    [shell addItem:[NSMenuItem separatorItem]];
    add_item(shell, @"Clear Scrollback", @selector(clearBuffer:), @"k",
             NSCommandKeyMask, nil);
    [item setSubmenu:shell];
    [shell release];
    [item release];

    item = [[NSMenuItem alloc] initWithTitle:@"Edit" action:nil keyEquivalent:@""];
    [mainMenu addItem:item];
    edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    add_item(edit, @"Copy", @selector(copy:), @"c", NSCommandKeyMask, nil);
    add_item(edit, @"Paste", @selector(paste:), @"v", NSCommandKeyMask, nil);
    add_item(edit, @"Select All", @selector(selectAll:), @"a", NSCommandKeyMask, nil);
    [item setSubmenu:edit];
    [edit release];
    [item release];

    item = [[NSMenuItem alloc] initWithTitle:@"View" action:nil keyEquivalent:@""];
    [mainMenu addItem:item];
    view = [[NSMenu alloc] initWithTitle:@"View"];
    sub = [[NSMenuItem alloc] initWithTitle:@"Theme" action:nil keyEquivalent:@""];
    [view addItem:sub];
    {
        NSMenu *tm = [[NSMenu alloc] initWithTitle:@"Theme"];
        NSArray *names = [AQTTheme themeNames];
        NSEnumerator *ne = [names objectEnumerator];
        NSString *tn;
        while ((tn = [ne nextObject])) {
            NSMenuItem *ti = add_item(tm, tn, @selector(selectTheme:), @"", 0, self);
            [ti setRepresentedObject:tn];
        }
        [tm addItem:[NSMenuItem separatorItem]];
        add_item(tm, @"Reveal Themes Folder", @selector(revealThemes:), @"", 0, self);
        [sub setSubmenu:tm];
        [tm release];
    }
    [sub release];
    [view addItem:[NSMenuItem separatorItem]];
    add_item(view, @"Bigger", @selector(fontBigger:), @"=", NSCommandKeyMask, nil);
    add_item(view, @"Smaller", @selector(fontSmaller:), @"-", NSCommandKeyMask, nil);
    add_item(view, @"Actual Size", @selector(fontReset:), @"0", NSCommandKeyMask, nil);
    [view addItem:[NSMenuItem separatorItem]];
    sub = [[NSMenuItem alloc] initWithTitle:@"Tabs" action:nil keyEquivalent:@""];
    [view addItem:sub];
    {
        NSMenu *tm = [[NSMenu alloc] initWithTitle:@"Tabs"];
        int i;
        for (i = 0; i < 9; i++) {
            NSString *t = [NSString stringWithFormat:@"Tab %d", i + 1];
            NSMenuItem *ti = add_item(tm, t, @selector(selectTab:),
                [NSString stringWithFormat:@"%d", i + 1], NSCommandKeyMask, self);
            [ti setTag:i];
        }
        [tm addItem:[NSMenuItem separatorItem]];
        add_item(tm, @"Next Tab", @selector(nextTab:), @"}",
                 NSCommandKeyMask | NSShiftKeyMask, self);
        add_item(tm, @"Previous Tab", @selector(previousTab:), @"{",
                 NSCommandKeyMask | NSShiftKeyMask, self);
        [sub setSubmenu:tm];
        [tm release];
    }
    [sub release];
    sub = [[NSMenuItem alloc] initWithTitle:@"Panes" action:nil keyEquivalent:@""];
    [view addItem:sub];
    {
        NSMenu *pm = [[NSMenu alloc] initWithTitle:@"Panes"];
        NSString *right = [NSString stringWithFormat:@"%C", NSRightArrowFunctionKey];
        NSString *left = [NSString stringWithFormat:@"%C", NSLeftArrowFunctionKey];
        add_item(pm, @"Focus Next Pane", @selector(focusNextPane:), right,
                 NSCommandKeyMask | NSAlternateKeyMask, self);
        add_item(pm, @"Focus Previous Pane", @selector(focusPreviousPane:), left,
                 NSCommandKeyMask | NSAlternateKeyMask, self);
        [sub setSubmenu:pm];
        [pm release];
    }
    [sub release];
    [item setSubmenu:view];
    [view release];
    [item release];

    item = [[NSMenuItem alloc] initWithTitle:@"Window" action:nil keyEquivalent:@""];
    [mainMenu addItem:item];
    win = [[NSMenu alloc] initWithTitle:@"Window"];
    add_item(win, @"Minimize", @selector(performMiniaturize:), @"m",
             NSCommandKeyMask, nil);
    add_item(win, @"Zoom", @selector(performZoom:), @"", 0, nil);
    [win addItem:[NSMenuItem separatorItem]];
    add_item(win, @"Bring All to Front", @selector(arrangeInFront:), @"", 0, nil);
    [item setSubmenu:win];
    [NSApp setWindowsMenu:win];
    [win release];
    [item release];

    item = [[NSMenuItem alloc] initWithTitle:@"Help" action:nil keyEquivalent:@""];
    [mainMenu addItem:item];
    help = [[NSMenu alloc] initWithTitle:@"Help"];
    add_item(help, @"AquaTerm Help", @selector(showHelp:), @"?", NSCommandKeyMask, self);
    [item setSubmenu:help];
    [help release];
    [item release];

    [NSApp setMainMenu:mainMenu];
    [mainMenu release];
}

- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    AQTWindowController *wc;
    (void)n;
    controllers = [[NSMutableArray alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(windowWillClose:)
        name:NSWindowWillCloseNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(preferencesChanged:)
        name:@"AQTPreferencesChanged" object:nil];
    wc = [[AQTWindowController alloc] init];
    [controllers addObject:wc];
    [wc showWindow:nil];
    [wc release];
    [NSApp activateIgnoringOtherApps:YES];
    if (demoMode)
        [self performSelector:@selector(runDemo) withObject:nil afterDelay:0.8];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"AQTShowPrefs"])
        [self performSelector:@selector(showPreferences:) withObject:nil afterDelay:1.2];
}

- (void)applicationWillTerminate:(NSNotification *)n
{
    (void)n;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender
                    hasVisibleWindows:(BOOL)flag
{
    (void)sender;
    (void)flag;
    if ([controllers count] == 0) {
        [self newWindow:nil];
    } else {
        AQTWindowController *wc = [self keyController];
        if ([[wc window] isMiniaturized]) [[wc window] deminiaturize:nil];
        [wc showWindow:nil];
        [NSApp activateIgnoringOtherApps:YES];
    }
    return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return NO;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    NSEnumerator *e;
    AQTWindowController *wc;
    BOOL busy = NO;
    (void)sender;
    e = [controllers objectEnumerator];
    while ((wc = [e nextObject])) {
        if ([wc hasBusyProcess]) {
            busy = YES;
            break;
        }
    }
    if (!busy) {
        quitting = YES;
        return NSTerminateNow;
    }
    if (quitSheetVisible) return NSTerminateCancel;
    {
        NSAlert *a = [[[NSAlert alloc] init] autorelease];
        [a setMessageText:@"Quit AquaTerm?"];
        [a setInformativeText:
            @"All running processes will be terminated."];
        [a addButtonWithTitle:@"Terminate"];
        [a addButtonWithTitle:@"Cancel"];
        {
            AQTWindowController *k = [self keyController];
            NSWindow *w = k ? [k window] : nil;
            if (w && [w isVisible]) {
                [NSApp activateIgnoringOtherApps:YES];
                quitSheetVisible = YES;
                [a beginSheetModalForWindow:w modalDelegate:self
                    didEndSelector:@selector(quitSheetDidEnd:returnCode:contextInfo:)
                    contextInfo:NULL];
                return NSTerminateLater;
            }
        }
        if ([a runModal] == NSAlertFirstButtonReturn) {
            quitting = YES;
            return NSTerminateNow;
        }
        return NSTerminateCancel;
    }
}

- (void)quitSheetDidEnd:(NSAlert *)a returnCode:(int)code
            contextInfo:(void *)ctx
{
    (void)a; (void)ctx;
    quitSheetVisible = NO;
    if (code == NSAlertFirstButtonReturn) {
        quitting = YES;
        [NSApp replyToApplicationShouldTerminate:YES];
    } else {
        [NSApp replyToApplicationShouldTerminate:NO];
    }
}

- (BOOL)isQuitting
{
    return quitting;
}

- (AQTWindowController *)keyController
{
    NSWindow *key = [NSApp keyWindow];
    NSEnumerator *e;
    AQTWindowController *wc;
    if (key && [key windowController] &&
        [[key windowController] isKindOfClass:[AQTWindowController class]])
        return (AQTWindowController *)[key windowController];
    e = [controllers objectEnumerator];
    while ((wc = [e nextObject]))
        if ([[wc window] isVisible]) return wc;
    return [controllers count] ? [controllers objectAtIndex:0] : nil;
}

- (void)windowWillClose:(NSNotification *)note
{
    NSWindow *w = [note object];
    unsigned int i;
    for (i = 0; i < [controllers count]; i++) {
        AQTWindowController *wc = [controllers objectAtIndex:i];
        if ([wc window] == w) {
            [controllers removeObjectAtIndex:i];
            break;
        }
    }
}

- (void)preferencesChanged:(NSNotification *)n
{
    NSEnumerator *e;
    AQTWindowController *wc;
    (void)n;
    e = [controllers objectEnumerator];
    while ((wc = [e nextObject])) [wc applyPreferencesToAll];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)newWindow:(id)sender
{
    AQTWindowController *wc = [[AQTWindowController alloc] init];
    (void)sender;
    [controllers addObject:wc];
    [wc showWindow:nil];
    [wc release];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)newTab:(id)sender { [[self keyController] newTab:sender]; }
- (void)splitVertical:(id)sender { [[self keyController] splitVertical:sender]; }
- (void)splitHorizontal:(id)sender { [[self keyController] splitHorizontal:sender]; }
- (void)closePaneOrTab:(id)sender
{
    AQTWindowController *wc;
    (void)sender;
    if (prefs && [NSApp keyWindow] == [prefs window]) {
        [prefs closePanel:nil];
        return;
    }
    wc = [self keyController];
    [wc closePaneOrTab:nil];
}
- (void)closeWindowAction:(id)sender { [[self keyController] closeWindowAction:sender]; }
- (void)nextTab:(id)sender { [[self keyController] selectNextTab:sender]; }
- (void)previousTab:(id)sender { [[self keyController] selectPreviousTab:sender]; }
- (void)focusNextPane:(id)sender { [[self keyController] focusNextPane:sender]; }
- (void)focusPreviousPane:(id)sender { [[self keyController] focusPreviousPane:sender]; }

- (void)selectTab:(id)sender
{
    AQTWindowController *wc = [self keyController];
    if (wc) [wc selectTabIndex:(int)[sender tag]];
}

- (void)setThemeName:(NSString *)name
{
    NSEnumerator *e;
    AQTWindowController *wc;
    [[NSUserDefaults standardUserDefaults] setObject:name forKey:@"AQTThemeName"];
    e = [controllers objectEnumerator];
    while ((wc = [e nextObject])) [wc applyThemeName:name];
}

- (void)selectTheme:(id)sender
{
    NSString *n = [sender representedObject];
    if (!n) n = [sender title];
    if (n) [self setThemeName:n];
}

- (void)revealThemes:(id)sender
{
    (void)sender;
    [[NSWorkspace sharedWorkspace] openFile:[AQTTheme themesDirectory]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL a = [item action];
    if (a == @selector(selectTheme:)) {
        NSString *t = [[NSUserDefaults standardUserDefaults] stringForKey:@"AQTThemeName"];
        BOOL on = [[item representedObject] isEqualToString:t];
        [item setState:(on ? NSOnState : NSOffState)];
        return YES;
    }
    return YES;
}

- (void)showPreferences:(id)sender
{
    (void)sender;
    if (!prefs) prefs = [[AQTPreferencesController alloc] init];
    [prefs showWindow:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)showAbout:(id)sender
{
    (void)sender;
    [NSApp orderFrontStandardAboutPanel:nil];
}

- (void)showHelp:(id)sender
{
    NSAlert *a;
    (void)sender;
    a = [[[NSAlert alloc] init] autorelease];
    [a setMessageText:@"AquaTerm"];
    [a setInformativeText:@"A native Cocoa terminal for Mac OS X Tiger.\n\n"
        @"Cmd+T new tab, Cmd+D split left/right, Cmd+Shift+D split top/bottom, "
        @"Cmd+W close pane or tab, Cmd+1..9 select tab, "
        @"Cmd+Option+Left/Right focus panes, Cmd+= / Cmd+- change font size, "
        @"Cmd+K clear scrollback.\n\n"
        @"Mouse reporting, bracketed paste, 256-color and 24-bit color, "
        @"OSC 8 links (Cmd+click), OSC 52 clipboard and scrollback are supported."];
    [a addButtonWithTitle:@"OK"];
    [a runModal];
}

- (void)runDemo
{
    AQTWindowController *wc = [self keyController];
    AQTTerminalView *v = [wc activePane];
    [v sendString:
        @"clear; printf '\\033[1;36m  AquaTerm\\033[0m  "
        @"\\033[1m- native Cocoa terminal for Mac OS X Tiger\\033[0m\\n\\n'; "
        @"printf '  \\033[33mtabs\\033[0m | \\033[33msplits\\033[0m | "
        @"256 / 16m colors | mouse | scrollback\\n\\n'; "
        @"ls -G /System/Library/Frameworks | head -22\n"];
    [self performSelector:@selector(demoStep2) withObject:nil afterDelay:1.4];
}

- (void)demoStep2
{
    AQTWindowController *wc = [self keyController];
    AQTTerminalView *v;
    [wc splitVertical:nil];
    v = [wc activePane];
    [v sendString:
        @"clear; printf '\\033[1mSplit pane\\033[0m - Cmd+D / Cmd+Shift+D\\n\\n'; "
        @"uname -a; echo; uptime; echo; df -h | head -4; echo; vm_stat | head -4\n"];
    [self performSelector:@selector(demoStep3) withObject:nil afterDelay:1.4];
}

- (void)demoStep3
{
    AQTWindowController *wc = [self keyController];
    AQTTerminalView *v;
    [wc newTab:nil];
    v = [wc activePane];
    [v sendString:
        @"clear; printf '\\033[1m256-color palette\\033[0m\\n\\n'; "
        @"perl -e 'for $i (16..231){printf \"\\e[48;5;%dm  \",$i} print \"\\e[0m\\n\"'; "
        @"echo; printf '\\033[1mTruecolor\\033[0m\\n\\n'; "
        @"perl -e 'for $i (0..47){printf \"\\e[48;2;%d;%d;%dm  \",$i*5,255-$i*5,128} print \"\\e[0m\\n\"'\n"];
    [self performSelector:@selector(demoStep4) withObject:nil afterDelay:1.5];
}

- (void)demoStep4
{
    AQTWindowController *wc = [self keyController];
    int idx = (int)[[NSUserDefaults standardUserDefaults] integerForKey:@"AQTDemoTab"];
    if (idx < 0) idx = 0;
    [wc selectTabIndex:idx];
    [[wc window] makeFirstResponder:[wc activePane]];
}

@end
