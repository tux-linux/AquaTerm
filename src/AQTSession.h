#import <Cocoa/Cocoa.h>
#include "AQTCore.h"

@class AQTSession;

@protocol AQTSessionDelegate
- (void)sessionDidUpdate:(AQTSession *)session;
- (void)sessionDidProduceOutput:(AQTSession *)session;
- (void)session:(AQTSession *)session didSetTitle:(NSString *)title;
- (void)sessionDidExit:(AQTSession *)session;
@end

@interface AQTSession : NSObject {
    AQTVT vt;
    int masterFD, wakeRead, wakeWrite;
    pid_t childPID;
    volatile int stopping;
    BOOL alive;
    NSLock *writeLock;
    NSMutableData *pending;
    BOOL localPending;
    id<AQTSessionDelegate> delegate;
    NSString *title;
    NSString *shellPath;
    NSString *workingDirectory;
    int cols, rows;
    pid_t titlePid;
    NSString *processTitleCache;
}
- (id)initWithShell:(NSString *)shell cols:(int)c rows:(int)r
           scrollback:(int)sb;
- (id)initWithShell:(NSString *)shell cols:(int)c rows:(int)r
           scrollback:(int)sb workingDirectory:(NSString *)dir;
- (AQTVT *)vtPtr;
- (AQTScreen *)screen;
- (void)resizeCols:(int)c rows:(int)r;
- (void)writeString:(NSString *)s;
- (void)writeBytes:(const char *)bytes length:(int)len;
- (void)clearScreenAndScrollback;
- (NSString *)title;
- (NSString *)displayTitle;
- (NSString *)shellPath;
- (int)cols;
- (int)rows;
- (pid_t)childPID;
- (BOOL)isAlive;
- (BOOL)isBusy;
- (void)stop;
- (void)terminateSilently;
- (void)setDelegate:(id<AQTSessionDelegate>)d;
@end
