#import "AQTTheme.h"
#import "AQTCompat.h"

static NSColor *rgb(float r, float g, float b)
{
    return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:1.0];
}

static NSColor *rgb255(float r, float g, float b)
{
    return rgb(r / 255.0f, g / 255.0f, b / 255.0f);
}

static NSString *trim(NSString *s)
{
#ifdef AQT_PUMA
    return AQTTrimString(s);
#else
    return [s stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
#endif
}

static NSColor *parse_color(NSString *s)
{
    unsigned int v;
    NSArray *parts;
    s = trim(s);
    if ([s hasPrefix:@"#"]) {
        const char *c = [s UTF8String];
        if (sscanf(c, "#%x", &v) == 1) {
            if ([s length] == 4) { /* #rgb */
                unsigned int r = (v >> 8) & 0xF;
                unsigned int g = (v >> 4) & 0xF;
                unsigned int b = v & 0xF;
                return rgb255(r * 17, g * 17, b * 17);
            }
            return rgb255((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF);
        }
        return nil;
    }
    parts = [s componentsSeparatedByString:@","];
    if ([parts count] >= 3) {
        int r = [[parts objectAtIndex:0] intValue];
        int g = [[parts objectAtIndex:1] intValue];
        int b = [[parts objectAtIndex:2] intValue];
        return rgb255((float)r, (float)g, (float)b);
    }
    return nil;
}

static void replace_color(NSColor **slot, NSColor *c)
{
    if (!c) return;
    [*slot release];
    *slot = [c retain];
}

@implementation AQTTheme

static NSMutableDictionary *gThemeCache = nil;

+ (NSString *)themesDirectory
{
    NSString *base;
    NSString *appDir;
    NSString *themes;
    NSFileManager *fm = [NSFileManager defaultManager];

#ifdef AQT_PUMA
    {
        NSArray *paths = NSSearchPathForDirectoriesInDomains(
            NSLibraryDirectory, NSUserDomainMask, YES);
        if ([paths count] > 0)
            base = [[paths objectAtIndex:0]
                stringByAppendingPathComponent:@"Application Support"];
        else
            base = [@"~/Library/Application Support"
                stringByExpandingTildeInPath];
    }
#else
    {
        NSArray *paths = NSSearchPathForDirectoriesInDomains(
            NSApplicationSupportDirectory, NSUserDomainMask, YES);
        if ([paths count] > 0)
            base = [paths objectAtIndex:0];
        else
            base = [@"~/Library/Application Support"
                stringByExpandingTildeInPath];
    }
#endif

    appDir = [base stringByAppendingPathComponent:@"AquaTerm"];
    themes = [appDir stringByAppendingPathComponent:@"Themes"];

    if (![fm fileExistsAtPath:base])
        [fm createDirectoryAtPath:base attributes:nil];
    if (![fm fileExistsAtPath:appDir])
        [fm createDirectoryAtPath:appDir attributes:nil];
    if (![fm fileExistsAtPath:themes])
        [fm createDirectoryAtPath:themes attributes:nil];

    {
        NSString *readme = [themes stringByAppendingPathComponent:@"README.txt"];
        if (![fm fileExistsAtPath:readme]) {
            NSString *text =
                @"AquaTerm custom themes\n"
                @"======================\n\n"
                @"Each file in this folder ending in .theme defines a theme.\n"
                @"The filename without .theme is the theme name, for example\n"
                @"Midnight.theme shows up as \"Midnight\" in the Theme menu.\n\n"
                @"Format (one key per line, #RRGGBB or r,g,b with 0-255):\n\n"
                @"  background = #101014\n"
                @"  foreground = #e8e8e8\n"
                @"  cursor = #ffffff\n"
                @"  selection = #284a74\n"
                @"  selectionForeground = #ffffff\n"
                @"  color0 = #202020\n"
                @"  color1 = #cc4444\n"
                @"  ...\n"
                @"  color15 = #ffffff\n\n"
                @"Themes whose filename contains \"dark\" start from the Dark\n"
                @"palette; other custom themes start from the Light palette.\n"
                @"Restart AquaTerm after adding or editing a theme file.\n";
            [text writeToFile:readme atomically:YES];
        }
    }
    return themes;
}

+ (NSArray *)themeNames
{
    NSMutableArray *names = [NSMutableArray arrayWithObjects:@"Light", @"Dark", nil];
    NSMutableArray *custom = [NSMutableArray array];
    NSString *dir = [self themesDirectory];
    NSArray *files = [[NSFileManager defaultManager] directoryContentsAtPath:dir];
    NSEnumerator *e = [files objectEnumerator];
    NSString *f;
    while ((f = [e nextObject])) {
        if ([[f pathExtension] isEqualToString:@"theme"]) {
            NSString *n = [f stringByDeletingPathExtension];
            if ([n length] && ![n isEqualToString:@"Light"] && ![n isEqualToString:@"Dark"])
                [custom addObject:n];
        }
    }
    [custom sortUsingSelector:@selector(caseInsensitiveCompare:)];
    [names addObjectsFromArray:custom];
    return names;
}

+ (AQTTheme *)themeNamed:(NSString *)n
{
    AQTTheme *t;
    if (!n || ![n length]) n = @"Light";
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

    {
        BOOL dark = [n isEqualToString:@"Dark"] ||
            [n rangeOfString:@"dark" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (dark) {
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
    }

    if (![n isEqualToString:@"Light"] && ![n isEqualToString:@"Dark"]) {
        NSString *path = [[AQTTheme themesDirectory]
            stringByAppendingPathComponent:[n stringByAppendingPathExtension:@"theme"]];
        NSString *text = [NSString stringWithContentsOfFile:path];
        if (text) {
            NSArray *lines = [text componentsSeparatedByString:@"\n"];
            NSEnumerator *le = [lines objectEnumerator];
            NSString *line;
            while ((line = [le nextObject])) {
                NSRange eq;
                NSString *key, *val;
                NSColor *c;
                line = trim(line);
                if (![line length] || [line hasPrefix:@"#"]) continue;
                eq = [line rangeOfString:@"="];
                if (eq.location == NSNotFound) continue;
                key = trim([line substringToIndex:eq.location]);
                val = trim([line substringFromIndex:eq.location + 1]);
                c = parse_color(val);
                if (!c) continue;

                if ([key isEqualToString:@"background"]) replace_color(&background, c);
                else if ([key isEqualToString:@"foreground"]) replace_color(&foreground, c);
                else if ([key isEqualToString:@"cursor"]) replace_color(&cursor, c);
                else if ([key isEqualToString:@"selection"]) replace_color(&selection, c);
                else if ([key isEqualToString:@"selectionForeground"])
                    replace_color(&selectionFg, c);
                else if ([key hasPrefix:@"color"]) {
                    int idx = [[key substringFromIndex:5] intValue];
                    if (idx >= 0 && idx < 16) replace_color(&ansi[idx], c);
                }
            }
        }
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
