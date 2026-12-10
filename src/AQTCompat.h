#ifndef AQT_COMPAT_H
#define AQT_COMPAT_H

#import <Foundation/Foundation.h>

#ifdef AQT_PUMA
#define AQT_UNDERLINE_STYLE NSSingleUnderlineStyle
#else
#define AQT_UNDERLINE_STYLE NSUnderlineStyleSingle
#endif

#ifdef AQT_PUMA
NSString *AQTTrimString(NSString *s);
void AQTPrepareMainThreadDispatcher(void);

@interface NSObject (AQTPumaMainThread)
- (void)performSelectorOnMainThread:(SEL)aSelector
                         withObject:(id)anArgument
                      waitUntilDone:(BOOL)wait;
@end
#endif

#endif
