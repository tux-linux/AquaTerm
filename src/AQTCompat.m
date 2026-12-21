#import "AQTCompat.h"

#ifdef AQT_PUMA

#include <CoreFoundation/CoreFoundation.h>
#include <string.h>

NSString *AQTTrimString(NSString *s)
{
    unsigned start = 0, end;
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    if (!s) return @"";
    end = [s length];
    while (start < end && [ws characterIsMember:[s characterAtIndex:start]])
        start++;
    while (end > start && [ws characterIsMember:[s characterAtIndex:end - 1]])
        end--;
    return [s substringWithRange:NSMakeRange(start, end - start)];
}

#ifndef AQT_EMBEDDED
@interface AQTMainWork : NSObject {
    id target;
    SEL selector;
    id argument;
}
- (id)initWithTarget:(id)t selector:(SEL)s argument:(id)a;
- (void)perform;
@end

@implementation AQTMainWork
- (id)initWithTarget:(id)t selector:(SEL)s argument:(id)a
{
    self = [super init];
    if (self) {
        target = [t retain];
        selector = s;
        argument = [a retain];
    }
    return self;
}
- (void)dealloc
{
    [target release];
    [argument release];
    [super dealloc];
}
- (void)perform
{
    [target performSelector:selector withObject:argument];
}
@end

static CFRunLoopSourceRef gAQTSource = NULL;
static CFRunLoopRef gAQTRunLoop = NULL;
static NSMutableArray *gAQTQueue = nil;
static NSLock *gAQTLock = nil;

static void aqt_source_perform(void *info)
{
    NSArray *work;
    NSEnumerator *e;
    AQTMainWork *w;
    (void)info;
    [gAQTLock lock];
    work = [[gAQTQueue copy] autorelease];
    [gAQTQueue removeAllObjects];
    [gAQTLock unlock];
    e = [work objectEnumerator];
    while ((w = [e nextObject]))
        [w perform];
}

void AQTPrepareMainThreadDispatcher(void)
{
    CFRunLoopSourceContext ctx;
    if (gAQTSource) return;
    gAQTQueue = [[NSMutableArray alloc] init];
    gAQTLock = [[NSLock alloc] init];
    memset(&ctx, 0, sizeof(ctx));
    ctx.info = NULL;
    ctx.perform = aqt_source_perform;
    gAQTSource = CFRunLoopSourceCreate(NULL, 0, &ctx);
    gAQTRunLoop = CFRunLoopGetCurrent();
    CFRunLoopAddSource(gAQTRunLoop, gAQTSource, kCFRunLoopCommonModes);
}

static void aqt_enqueue_main(id target, SEL selector, id argument)
{
    AQTMainWork *w;
    if (!gAQTSource) AQTPrepareMainThreadDispatcher();
    w = [[AQTMainWork alloc] initWithTarget:target
                                   selector:selector
                                   argument:argument];
    [gAQTLock lock];
    [gAQTQueue addObject:w];
    [gAQTLock unlock];
    [w release];
    CFRunLoopSourceSignal(gAQTSource);
    if (gAQTRunLoop) CFRunLoopWakeUp(gAQTRunLoop);
}

@implementation NSObject (AQTPumaMainThread)
- (void)performSelectorOnMainThread:(SEL)aSelector
                         withObject:(id)anArgument
                      waitUntilDone:(BOOL)wait
{
    (void)wait;
    aqt_enqueue_main(self, aSelector, anArgument);
}
@end

#endif /* !AQT_EMBEDDED */

#endif
