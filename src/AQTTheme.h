#import <Cocoa/Cocoa.h>
#include "AQTCore.h"

@interface AQTTheme : NSObject {
    NSString *name;
    NSColor *background, *foreground, *cursor, *selection, *selectionFg;
    NSColor *ansi[16];
    NSColor *palette[256];
    BOOL paletteBuilt;
}
+ (NSArray *)themeNames;
+ (NSString *)themesDirectory;
+ (AQTTheme *)themeNamed:(NSString *)n;
- (NSString *)name;
- (NSColor *)background;
- (NSColor *)foreground;
- (NSColor *)cursorColor;
- (NSColor *)selectionColor;
- (NSColor *)selectionForeground;
- (NSColor *)ansiColor:(int)i;
- (id)initWithName:(NSString *)n;
/* Resolves a cell color (palette index, 24-bit RGB, or default). */
- (NSColor *)colorForValue:(uint32_t)v foreground:(BOOL)isFg;
@end
