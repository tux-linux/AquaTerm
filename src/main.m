#import <Cocoa/Cocoa.h>
#import "AQTAppDelegate.h"

int main(int argc, const char *argv[])
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSApplication *app;
    AQTAppDelegate *delegate;
    NSDictionary *defaults;

    (void)argc; (void)argv;
    app = [NSApplication sharedApplication];

    defaults = [NSDictionary dictionaryWithObjectsAndKeys:
        @"Light", @"AQTThemeName",
        @"Monaco", @"AQTFontName",
        [NSNumber numberWithFloat:11.0f], @"AQTFontSize",
        @"Regular", @"AQTFontWeight",
        [NSNumber numberWithFloat:0.0f], @"AQTLineSpacing",
        [NSNumber numberWithFloat:0.0f], @"AQTLetterSpacing",
        @"", @"AQTShellPath",
        [NSNumber numberWithInt:5000], @"AQTScrollback",
        [NSNumber numberWithBool:NO], @"AQTOptionAsMeta",
        [NSNumber numberWithBool:YES], @"AQTAllowOSC52",
        [NSNumber numberWithBool:YES], @"AQTConfirmWindowClose",
        [NSNumber numberWithBool:YES], @"AQTConfirmTabClose",
        nil];
    [[NSUserDefaults standardUserDefaults] registerDefaults:defaults];

    delegate = [[AQTAppDelegate alloc] init];
    [app setDelegate:delegate];
    [app run];

    [delegate release];
    [pool release];
    return 0;
}
