#import "AQTEmbeddedTerminal.h"
#import "AQTTerminalView.h"
#import "AQTSession.h"
#import "AQTTheme.h"
#import "AQTConfig.h"
#include <stdlib.h>

@interface AQTEmbeddedTerminal (Private)
- (AQTTerminalView *)newPane;
@end

@implementation AQTEmbeddedTerminal

- (id)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        workingDirectory = nil;
        activePane = nil;
        started = NO;
        shuttingDown = NO;
        delegate = nil;
        [self setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    }
    return self;
}

- (void)setDelegate:(id)newDelegate
{
    delegate = newDelegate;
}

- (id)delegate
{
    return delegate;
}

- (void)setWorkingDirectory:(NSString *)dir
{
    NSString *copy = [dir copy];
    [workingDirectory release];
    workingDirectory = copy;
}

- (NSString *)workingDirectory
{
    return workingDirectory;
}

- (BOOL)isStarted
{
    return started;
}

- (AQTTerminalView *)newPane
{
    id defs = AQTUserDefaults();
    NSString *shell = [defs stringForKey:@"AQTShellPath"];
    NSString *themeName;
    int scrollback;
    AQTSession *session;
    AQTTerminalView *view;
    AQTTheme *theme;

    if (!shell || ![shell length]) {
        const char *env = getenv("SHELL");
        shell = (env && *env) ? [NSString stringWithUTF8String:env] : @"/bin/bash";
    }
    scrollback = [defs integerForKey:@"AQTScrollback"];
    if (scrollback < 100) scrollback = 5000;
    themeName = [defs stringForKey:@"AQTThemeName"];
    if (!themeName || ![themeName length]) themeName = @"Light";
    theme = [AQTTheme themeNamed:themeName];
    if (!theme) theme = [AQTTheme themeNamed:@"Light"];

    session = [[AQTSession alloc] initWithShell:shell
                                          cols:80 rows:24
                                    scrollback:scrollback
                              workingDirectory:workingDirectory];
    if (!session) return nil;
    view = [[AQTTerminalView alloc] initWithFrame:[self bounds]
                                          session:session
                                         delegate:self];
    [session release];
    if (!view) return nil;
    [view setTheme:theme];
    return [view autorelease];
}

- (void)startIfNeeded
{
    AQTTerminalView *view;
    if (started || shuttingDown) return;
    started = YES;
    view = [self newPane];
    if (!view) {
        started = NO;
        return;
    }
    [AQTTheme themesDirectory];
    activePane = [view retain];
    [self addSubview:view];
    [self setNeedsDisplay:YES];
}

- (void)focus
{
    if (!started) [self startIfNeeded];
    if (activePane && [self window])
        [[self window] makeFirstResponder:activePane];
}

- (AQTTerminalView *)activePane
{
    return activePane;
}

- (BOOL)hasBusyProcess
{
    AQTSession *s;
    if (!activePane) return NO;
    s = [activePane session];
    return (s && [s isBusy]) ? YES : NO;
}

- (void)applyPreferences
{
    if (activePane) [activePane applyPreferences];
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    if (activePane) [activePane setFrame:[self bounds]];
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    if (activePane) [activePane setFrame:[self bounds]];
}

- (void)shutdown
{
    AQTTerminalView *view;
    if (shuttingDown) return;
    shuttingDown = YES;
    view = activePane;
    activePane = nil;
    started = NO;
    if (view) {
        AQTSession *s = [[view session] retain];
        if (s) {
            [s setDelegate:nil];
            [s terminateSilently];
            [s release];
        }
        [view removeFromSuperview];
        [view release];
    }
}

- (void)dealloc
{
    [self shutdown];
    [workingDirectory release];
    [super dealloc];
}

/* ---------------------- AQTTerminalViewDelegate ---------------------- */

- (void)terminalViewDidBecomeActive:(AQTTerminalView *)view
{
    activePane = view;
    if (delegate &&
        [delegate respondsToSelector:@selector(embeddedTerminalDidBecomeActive:)])
        [delegate embeddedTerminalDidBecomeActive:self];
}

- (void)terminalView:(AQTTerminalView *)view didChangeTitle:(NSString *)title
{
    (void)view;
    if (delegate &&
        [delegate respondsToSelector:
            @selector(embeddedTerminal:didChangeTitle:)])
        [delegate embeddedTerminal:self didChangeTitle:title];
}

- (void)terminalViewDidExit:(AQTTerminalView *)view
{
    (void)view;
    if (delegate &&
        [delegate respondsToSelector:@selector(embeddedTerminalDidExit:)])
        [delegate embeddedTerminalDidExit:self];
}

- (void)terminalViewBeginPaneDrag:(AQTTerminalView *)view
{
    (void)view;
}

- (void)terminalView:(AQTTerminalView *)view
    paneDragMovedToScreen:(NSPoint)p
{
    (void)view; (void)p;
}

- (void)terminalView:(AQTTerminalView *)view
    endPaneDragAtScreen:(NSPoint)p
{
    (void)view; (void)p;
}

- (void)terminalViewRequestNextTab:(AQTTerminalView *)view
{
    (void)view;
}

- (void)terminalViewRequestPreviousTab:(AQTTerminalView *)view
{
    (void)view;
}

- (void)terminalViewRequestNextPane:(AQTTerminalView *)view
{
    (void)view;
}

- (void)terminalViewRequestPreviousPane:(AQTTerminalView *)view
{
    (void)view;
}

- (void)terminalViewDidProduceOutput:(AQTTerminalView *)view
{
    (void)view;
}

@end
