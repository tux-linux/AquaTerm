#import "AQTTheme.h"

static NSColor *rgb(float r, float g, float b)
{
    return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:1.0];
}

@implementation AQTTheme

static NSMutableDictionary *gThemeCache = nil;

+ (NSArray *)themeNames
{
    return [NSArray arrayWithObjects:@"Light", @"Dark", nil];
}

+ (AQTTheme *)themeNamed:(NSString *)n
{
    AQTTheme *t;
    if (!gThemeCache) gThemeCache = [[NSMutableDictionary alloc] init];
    t = [gThemeCache objectForKey:n];
    if (!t) {
        t = [[[AQTTheme alloc] initWithName:n] autorelease];
        [gThemeCache setObject:t forKey:n];
    }
    return t;
}

- (id)initWithName:(NSString *)n
{
    self = [super init];
    if (!self) return nil;
    name = [n copy];
    if ([n isEqualToString:@"Dark"]) {
        background = [rgb(0.09, 0.09, 0.10) retain];
        foreground = [rgb(0.90, 0.90, 0.90) retain];
        cursor = [rgb(0.92, 0.92, 0.92) retain];
        selection = [rgb(0.20, 0.33, 0.52) retain];
        selectionFg = [rgb(1.00, 1.00, 1.00) retain];
        ansi[0]  = [rgb(0.12, 0.12, 0.12) retain];
        ansi[1]  = [rgb(0.82, 0.22, 0.22) retain];
        ansi[2]  = [rgb(0.30, 0.72, 0.32) retain];
        ansi[3]  = [rgb(0.86, 0.76, 0.28) retain];
        ansi[4]  = [rgb(0.28, 0.48, 0.88) retain];
        ansi[5]  = [rgb(0.72, 0.36, 0.78) retain];
        ansi[6]  = [rgb(0.24, 0.72, 0.76) retain];
        ansi[7]  = [rgb(0.76, 0.76, 0.76) retain];
        ansi[8]  = [rgb(0.45, 0.45, 0.45) retain];
        ansi[9]  = [rgb(1.00, 0.38, 0.38) retain];
        ansi[10] = [rgb(0.46, 0.92, 0.46) retain];
        ansi[11] = [rgb(1.00, 0.90, 0.42) retain];
        ansi[12] = [rgb(0.48, 0.68, 1.00) retain];
        ansi[13] = [rgb(0.92, 0.52, 0.96) retain];
        ansi[14] = [rgb(0.50, 0.92, 0.96) retain];
        ansi[15] = [rgb(1.00, 1.00, 1.00) retain];
    } else {
        background = [rgb(1.00, 1.00, 1.00) retain];
        foreground = [rgb(0.05, 0.05, 0.05) retain];
        cursor = [rgb(0.10, 0.10, 0.10) retain];
        selection = [rgb(0.70, 0.84, 1.00) retain];
        selectionFg = [rgb(0.00, 0.00, 0.00) retain];
        ansi[0]  = [rgb(0.00, 0.00, 0.00) retain];
        ansi[1]  = [rgb(0.78, 0.11, 0.00) retain];
        ansi[2]  = [rgb(0.00, 0.65, 0.00) retain];
        ansi[3]  = [rgb(0.78, 0.77, 0.00) retain];
        ansi[4]  = [rgb(0.01, 0.15, 0.78) retain];
        ansi[5]  = [rgb(0.79, 0.19, 0.78) retain];
        ansi[6]  = [rgb(0.00, 0.77, 0.78) retain];
        ansi[7]  = [rgb(0.78, 0.78, 0.78) retain];
        ansi[8]  = [rgb(0.42, 0.42, 0.42) retain];
        ansi[9]  = [rgb(1.00, 0.43, 0.40) retain];
        ansi[10] = [rgb(0.37, 0.98, 0.41) retain];
        ansi[11] = [rgb(1.00, 0.99, 0.40) retain];
        ansi[12] = [rgb(0.41, 0.44, 1.00) retain];
        ansi[13] = [rgb(1.00, 0.47, 1.00) retain];
        ansi[14] = [rgb(0.38, 0.99, 1.00) retain];
        ansi[15] = [rgb(1.00, 1.00, 1.00) retain];
    }
    return self;
}

- (void)buildPalette
{
    int i;
    static const int levels[6] = {0, 95, 135, 175, 215, 255};
    for (i = 0; i < 16; i++) palette[i] = [ansi[i] retain];
    for (i = 16; i < 232; i++) {
        int n = i - 16;
        int r = levels[n / 36], g = levels[(n / 6) % 6], b = levels[n % 6];
        palette[i] = [rgb(r / 255.0f, g / 255.0f, b / 255.0f) retain];
    }
    for (i = 232; i < 256; i++) {
        float v = (float)(8 + (i - 232) * 10) / 255.0f;
        palette[i] = [rgb(v, v, v) retain];
    }
    paletteBuilt = YES;
}

- (void)dealloc
{
    int i;
    [name release];
    [background release]; [foreground release];
    [cursor release]; [selection release]; [selectionFg release];
    for (i = 0; i < 16; i++) [ansi[i] release];
    if (paletteBuilt) for (i = 0; i < 256; i++) [palette[i] release];
    [super dealloc];
}

- (NSString *)name { return name; }
- (NSColor *)background { return background; }
- (NSColor *)foreground { return foreground; }
- (NSColor *)cursorColor { return cursor; }
- (NSColor *)selectionColor { return selection; }
- (NSColor *)selectionForeground { return selectionFg; }
- (NSColor *)ansiColor:(int)i { return ansi[i & 15]; }

- (NSColor *)colorForValue:(uint32_t)v foreground:(BOOL)isFg
{
    int r, g, b;
    if (v == AQT_COLOR_DEFAULT) return isFg ? foreground : background;
    if (AQT_IS_RGB(v)) {
        r = (v >> 16) & 0xFF; g = (v >> 8) & 0xFF; b = v & 0xFF;
        return rgb(r / 255.0f, g / 255.0f, b / 255.0f);
    }
    if (!paletteBuilt) [self buildPalette];
    if (v < 256) return palette[v];
    return isFg ? foreground : background;
}

@end
