/*
 * AQTEmbeddedTerminal.h -- reusable single-pane terminal view for embedding
 * AquaTerm's PTY/rendering widget in another Cocoa application.
 *
 * The host configures AQTConfig paths/defaults prefix before creating this
 * view, sets a working directory, and calls -startIfNeeded when the terminal
 * first becomes visible.  The shell stays alive until -shutdown (window close
 * or app quit).  AquaTerm's own tab bar, splits and preferences window are
 * not included.
 */
#ifndef AQT_EMBEDDED_TERMINAL_H
#define AQT_EMBEDDED_TERMINAL_H

#import <Cocoa/Cocoa.h>
#import "AQTTerminalView.h"

@class AQTEmbeddedTerminal;

@protocol AQTEmbeddedTerminalDelegate
- (void)embeddedTerminalDidBecomeActive:(AQTEmbeddedTerminal *)term;
- (void)embeddedTerminalDidExit:(AQTEmbeddedTerminal *)term;
- (void)embeddedTerminal:(AQTEmbeddedTerminal *)term
         didChangeTitle:(NSString *)title;
@end

@interface AQTEmbeddedTerminal : NSView <AQTTerminalViewDelegate> {
    NSString *workingDirectory;
    AQTTerminalView *activePane;
    BOOL started;
    BOOL shuttingDown;
    id delegate;
}
- (id)initWithFrame:(NSRect)frame;
- (void)setDelegate:(id)newDelegate;
- (id)delegate;
- (void)setWorkingDirectory:(NSString *)dir;
- (NSString *)workingDirectory;
- (BOOL)isStarted;
- (void)startIfNeeded;
- (void)focus;
- (AQTTerminalView *)activePane;
- (BOOL)hasBusyProcess;
- (void)applyPreferences;
- (void)shutdown;
@end

#endif /* AQT_EMBEDDED_TERMINAL_H */
