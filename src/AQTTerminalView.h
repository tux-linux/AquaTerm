#import <Cocoa/Cocoa.h>
#include "AQTCore.h"

@class AQTSession, AQTTheme, AQTTerminalView;

@protocol AQTTerminalViewDelegate
- (void)terminalViewDidBecomeActive:(AQTTerminalView *)view;
- (void)terminalView:(AQTTerminalView *)view didChangeTitle:(NSString *)title;
- (void)terminalViewDidExit:(AQTTerminalView *)view;
- (void)terminalViewBeginPaneDrag:(AQTTerminalView *)view;
- (void)terminalView:(AQTTerminalView *)view paneDragMovedToScreen:(NSPoint)p;
- (void)terminalView:(AQTTerminalView *)view endPaneDragAtScreen:(NSPoint)p;
- (void)terminalViewRequestNextTab:(AQTTerminalView *)view;
- (void)terminalViewRequestPreviousTab:(AQTTerminalView *)view;
- (void)terminalViewRequestNextPane:(AQTTerminalView *)view;
- (void)terminalViewRequestPreviousPane:(AQTTerminalView *)view;
- (void)terminalViewDidProduceOutput:(AQTTerminalView *)view;
@end

@interface AQTTerminalView : NSView {
    AQTSession *session;
    id<AQTTerminalViewDelegate> delegate;
    AQTTheme *theme;
    NSFont *font, *boldFont, *italicFont, *boldItalicFont;
    float cellW, cellH, fontSize;
#ifdef AQT_PUMA
    float cgCharSpacing;
#endif
    int cols, rows;
    NSTimer *drawTimer, *blinkTimer;
    BOOL pendingDraw, caretOn, focused, blinkEnabled;
    int scrollOffset;
    uint64_t lastAppended;
    BOOL selecting;
    uint64_t selAnchorSeq, selHeadSeq;
    int selAnchorCol, selHeadCol;
    NSString *markedText;
    NSTrackingRectTag trackingTag;
    BOOL hasTracking;
    BOOL optionAsMeta;
    BOOL fontWeightBold;
    float lineSpacing;
    float letterSpacing;
    NSScroller *scroller;
    float scrollerValue, scrollerProp;
    BOOL scrollerValid;
    BOOL dropHighlight;
    BOOL paneDragging;
    BOOL cursorOutside;
    int lastCursorRow, lastCursorCol;
    double fastDrawUntil;
}
- (id)initWithFrame:(NSRect)frame session:(AQTSession *)s
           delegate:(id<AQTTerminalViewDelegate>)d;
- (AQTSession *)session;
- (void)setTheme:(AQTTheme *)t;
- (void)setFont:(NSFont *)f;
- (void)sendString:(NSString *)s;
- (BOOL)hasSelection;
- (NSString *)selectedText;
- (void)focusChanged:(BOOL)flag;
- (void)fontBigger:(id)sender;
- (void)fontSmaller:(id)sender;
- (void)fontReset:(id)sender;
- (void)clearBuffer:(id)sender;
- (void)copy:(id)sender;
- (void)paste:(id)sender;
- (void)selectAll:(id)sender;
- (void)applyPreferences;
- (void)refreshLayout;
- (void)setDropHighlight:(BOOL)on;
- (void)takeSession:(AQTSession *)s;
- (void)updateCursorNow;
@end
