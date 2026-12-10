#import "AQTPreferencesController.h"
#import "AQTTheme.h"
#import <math.h>

@interface AQTLabel : NSView {
    NSString *text;
}
- (id)initWithFrame:(NSRect)frame text:(NSString *)t;
@end

@implementation AQTLabel

- (id)initWithFrame:(NSRect)frame text:(NSString *)t
{
    self = [super initWithFrame:frame];
    if (self) text = [t copy];
    return self;
}

- (void)dealloc
{
    [text release];
    [super dealloc];
}

- (void)drawRect:(NSRect)dirty
{
    NSDictionary *a = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSFont systemFontOfSize:12.0f], NSFontAttributeName,
        [NSColor controlTextColor], NSForegroundColorAttributeName, nil];
    NSSize sz = [text sizeWithAttributes:a];
    NSPoint p = NSMakePoint(NSWidth([self bounds]) - sz.width,
                            (NSHeight([self bounds]) - sz.height) / 2.0f);
    [text drawAtPoint:p withAttributes:a];
    (void)dirty;
}

@end

@interface AQTPreferencesController (Private)
- (void)buildUI;
- (void)syncFromDefaults;
- (void)addLabel:(NSString *)title frame:(NSRect)frame;
- (void)reloadThemePopup;
- (void)reloadFontPopup;
- (void)applyValues;
- (void)applyLive:(id)sender;
@end

@implementation AQTPreferencesController

- (id)init
{
    NSWindow *w;
    NSRect frame = NSMakeRect(0, 0, 460, 460);

    w = [[NSWindow alloc] initWithContentRect:frame
        styleMask:(NSTitledWindowMask | NSClosableWindowMask)
        backing:NSBackingStoreBuffered defer:NO];
    [w setTitle:@"AquaTerm Preferences"];
    [w setReleasedWhenClosed:NO];
    [w center];

    self = [super initWithWindow:w];
    if (!self) { [w release]; return nil; }

    [self buildUI];
    [self syncFromDefaults];
    return self;
}

- (void)dealloc
{
    [super dealloc];
}

- (void)addLabel:(NSString *)title frame:(NSRect)frame
{
    AQTLabel *l = [[AQTLabel alloc] initWithFrame:frame text:title];
    [[[self window] contentView] addSubview:l];
    [l release];
}

- (void)reloadThemePopup
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *tn = [d stringForKey:@"AQTThemeName"];
    NSArray *names = [AQTTheme themeNames];
    NSEnumerator *e = [names objectEnumerator];
    NSString *n;
    [themePopup removeAllItems];
    while ((n = [e nextObject])) [themePopup addItemWithTitle:n];
    if (tn && [themePopup indexOfItemWithTitle:tn] >= 0)
        [themePopup selectItemWithTitle:tn];
    else if ([themePopup numberOfItems] > 0)
        [themePopup selectItemAtIndex:0];
}

- (void)reloadFontPopup
{
    static NSArray *fixedFamilies = nil;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *current = [d stringForKey:@"AQTFontName"];
    NSMutableArray *list;
    NSEnumerator *e;
    NSString *family;
    if (!fixedFamilies) {
        NSMutableArray *found = [NSMutableArray array];
        NSFontManager *fm = [NSFontManager sharedFontManager];
        NSArray *families = [fm availableFontFamilies];
        e = [families objectEnumerator];
        while ((family = [e nextObject])) {
            NSFont *f = [fm fontWithFamily:family traits:0 weight:5 size:12.0f];
            BOOL fixed = NO;
            if (!f) f = [NSFont fontWithName:family size:12.0f];
            if (f) {
#ifdef AQT_PUMA
                fixed = [f isFixedPitch];
#else
                {
                    NSFontSymbolicTraits st =
                        [[f fontDescriptor] symbolicTraits];
                    if ((st & NSFontFamilyClassMask) == NSFontSymbolicClass)
                        fixed = NO;
                }
#endif
                if (!fixed) {
                    fixed = ([fm traitsOfFont:f] & NSFixedPitchFontMask) != 0;
                    if (!fixed) {
                        NSDictionary *a = [NSDictionary dictionaryWithObject:f
                            forKey:NSFontAttributeName];
                        float wi = [@"i" sizeWithAttributes:a].width;
                        float wm = [@"M" sizeWithAttributes:a].width;
                        float w0 = [@"0" sizeWithAttributes:a].width;
                        if (fabs(wi - wm) < 0.01f && fabs(wm - w0) < 0.01f)
                            fixed = YES;
                    }
                }
            }
            if (fixed) [found addObject:family];
        }
        [found sortUsingSelector:@selector(caseInsensitiveCompare:)];
        fixedFamilies = [[NSArray alloc] initWithArray:found];
    }
    list = [NSMutableArray arrayWithArray:fixedFamilies];
    if (![list containsObject:@"Monaco"]) [list insertObject:@"Monaco" atIndex:0];
    if (current && ![list containsObject:current]) [list insertObject:current atIndex:0];
    [fontPopup removeAllItems];
    e = [list objectEnumerator];
    while ((family = [e nextObject])) [fontPopup addItemWithTitle:family];
    if (current && [fontPopup indexOfItemWithTitle:current] >= 0)
        [fontPopup selectItemWithTitle:current];
    else if ([fontPopup numberOfItems] > 0)
        [fontPopup selectItemAtIndex:0];
}

- (void)buildUI
{
    NSView *cv = [[self window] contentView];
    NSButton *note;
    NSButton *close;

    [self addLabel:@"Theme:" frame:NSMakeRect(20, 413, 88, 26)];
    themePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(118, 413, 320, 26)
                                            pullsDown:NO];
    [themePopup setTarget:self];
    [themePopup setAction:@selector(applyLive:)];
    [cv addSubview:themePopup];
    [themePopup release];

    [self addLabel:@"Font:" frame:NSMakeRect(20, 379, 88, 26)];
    fontPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(118, 379, 210, 26)
                                           pullsDown:NO];
    [fontPopup setTarget:self];
    [fontPopup setAction:@selector(applyLive:)];
    [cv addSubview:fontPopup];
    [fontPopup release];

    [self addLabel:@"Size:" frame:NSMakeRect(20, 345, 88, 26)];
    sizeCombo = [[NSComboBox alloc] initWithFrame:NSMakeRect(118, 345, 90, 26)];
    {
        NSArray *sizes = [NSArray arrayWithObjects:
            @"9", @"10", @"11", @"12", @"13", @"14", @"16",
            @"18", @"20", @"22", @"24", @"28", @"32", @"36", @"48", nil];
        [sizeCombo addItemsWithObjectValues:sizes];
    }
    [sizeCombo setEditable:YES];
    [sizeCombo setCompletes:NO];
    [sizeCombo setDelegate:self];
    [sizeCombo setTarget:self];
    [sizeCombo setAction:@selector(applyLive:)];
    [cv addSubview:sizeCombo];
    [sizeCombo release];

    [self addLabel:@"Weight:" frame:NSMakeRect(220, 345, 70, 26)];
    weightPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(298, 345, 140, 26)
                                             pullsDown:NO];
    [weightPopup addItemWithTitle:@"Regular"];
    [weightPopup addItemWithTitle:@"Bold"];
    [weightPopup setTarget:self];
    [weightPopup setAction:@selector(applyLive:)];
    [cv addSubview:weightPopup];
    [weightPopup release];

    [self addLabel:@"Line spacing:" frame:NSMakeRect(20, 311, 88, 26)];
    lineCombo = [[NSComboBox alloc] initWithFrame:NSMakeRect(118, 311, 90, 26)];
    {
        NSArray *vals = [NSArray arrayWithObjects:
            @"-4", @"-3", @"-2", @"-1", @"0", @"1", @"2", @"3",
            @"4", @"6", @"8", @"12", nil];
        [lineCombo addItemsWithObjectValues:vals];
    }
    [lineCombo setEditable:YES];
    [lineCombo setCompletes:NO];
    [lineCombo setDelegate:self];
    [lineCombo setToolTip:@"Extra pixels per row; -1 tightens the default."];
    [lineCombo setTarget:self];
    [lineCombo setAction:@selector(applyLive:)];
    [cv addSubview:lineCombo];
    [lineCombo release];

    [self addLabel:@"Letter spacing:" frame:NSMakeRect(20, 277, 88, 26)];
    letterCombo = [[NSComboBox alloc] initWithFrame:NSMakeRect(118, 277, 90, 26)];
    {
        NSArray *vals = [NSArray arrayWithObjects:
            @"-2", @"-1", @"0", @"1", @"2", @"3", @"4", @"6", nil];
        [letterCombo addItemsWithObjectValues:vals];
    }
    [letterCombo setEditable:YES];
    [letterCombo setCompletes:NO];
    [letterCombo setDelegate:self];
    [letterCombo setToolTip:@"Extra pixels between cells."];
    [letterCombo setTarget:self];
    [letterCombo setAction:@selector(applyLive:)];
    [cv addSubview:letterCombo];
    [letterCombo release];

    [self addLabel:@"Shell:" frame:NSMakeRect(20, 237, 88, 26)];
    shellField = [[NSTextField alloc] initWithFrame:NSMakeRect(118, 237, 320, 26)];
    [shellField setFont:[NSFont systemFontOfSize:12.0f]];
#ifndef AQT_PUMA
    [[shellField cell] setPlaceholderString:@"$SHELL"];
#endif
    [shellField setToolTip:@"Absolute path to the shell. Empty uses $SHELL."];
    [cv addSubview:shellField];
    [shellField release];

    [self addLabel:@"Scrollback:" frame:NSMakeRect(20, 199, 88, 26)];
    scrollField = [[NSTextField alloc] initWithFrame:NSMakeRect(118, 199, 90, 26)];
    [scrollField setFont:[NSFont systemFontOfSize:12.0f]];
    [scrollField setToolTip:@"Number of lines kept above the viewport."];
    [cv addSubview:scrollField];
    [scrollField release];

    windowCloseCheck = [[NSButton alloc] initWithFrame:NSMakeRect(116, 159, 320, 22)];
    [windowCloseCheck setButtonType:NSSwitchButton];
    [windowCloseCheck setTitle:@"Confirm closing a busy window"];
    [windowCloseCheck setToolTip:@"Ask before terminating processes running in this window."];
    [windowCloseCheck setFont:[NSFont systemFontOfSize:12.0f]];
    [cv addSubview:windowCloseCheck];
    [windowCloseCheck release];

    tabCloseCheck = [[NSButton alloc] initWithFrame:NSMakeRect(116, 131, 320, 22)];
    [tabCloseCheck setButtonType:NSSwitchButton];
    [tabCloseCheck setTitle:@"Confirm closing busy tabs and panes"];
    [tabCloseCheck setToolTip:@"Ask before terminating processes in a tab or split pane."];
    [tabCloseCheck setFont:[NSFont systemFontOfSize:12.0f]];
    [cv addSubview:tabCloseCheck];
    [tabCloseCheck release];

    metaCheck = [[NSButton alloc] initWithFrame:NSMakeRect(116, 101, 320, 22)];
    [metaCheck setButtonType:NSSwitchButton];
    [metaCheck setTitle:@"Use Option key as Meta"];
    [metaCheck setFont:[NSFont systemFontOfSize:12.0f]];
    [cv addSubview:metaCheck];
    [metaCheck release];

    oscCheck = [[NSButton alloc] initWithFrame:NSMakeRect(116, 73, 320, 22)];
    [oscCheck setButtonType:NSSwitchButton];
    [oscCheck setTitle:@"Allow applications to set the clipboard (OSC 52)"];
    [oscCheck setFont:[NSFont systemFontOfSize:12.0f]];
    [cv addSubview:oscCheck];
    [oscCheck release];

    note = [[NSButton alloc] initWithFrame:NSMakeRect(20, 45, 418, 20)];
    [note setButtonType:NSMomentaryPushButton];
    [note setBordered:NO];
    [note setTitle:@"Changes apply immediately. Apply closes; restart for theme edits."];
    [note setFont:[NSFont systemFontOfSize:10.0f]];
    [note setEnabled:NO];
    [cv addSubview:note];
    [note release];

    applyButton = [[NSButton alloc] initWithFrame:NSMakeRect(238, 11, 100, 30)];
    [applyButton setTitle:@"Apply"];
    [applyButton setBezelStyle:NSRoundedBezelStyle];
    [applyButton setFont:[NSFont systemFontOfSize:13.0f]];
    [applyButton setKeyEquivalent:@"\r"];
    [applyButton setTarget:self];
    [applyButton setAction:@selector(applySettings:)];
    [cv addSubview:applyButton];
    [[self window] setDefaultButtonCell:[applyButton cell]];
    [applyButton release];

    close = [[NSButton alloc] initWithFrame:NSMakeRect(344, 11, 100, 30)];
    [close setTitle:@"Close"];
    [close setBezelStyle:NSRoundedBezelStyle];
    [close setFont:[NSFont systemFontOfSize:13.0f]];
    [close setTarget:self];
    [close setAction:@selector(closePanel:)];
    [cv addSubview:close];
    [close release];
}

- (void)syncFromDefaults
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *fn = [d stringForKey:@"AQTFontName"];
    NSString *fw = [d stringForKey:@"AQTFontWeight"];
    float fs = [d floatForKey:@"AQTFontSize"];

    [self reloadThemePopup];
    [self reloadFontPopup];
    if (fn && [fontPopup indexOfItemWithTitle:fn] >= 0)
        [fontPopup selectItemWithTitle:fn];
    if (fs < 6.0f) fs = 11.0f;
    [sizeCombo setStringValue:[NSString stringWithFormat:@"%g", fs]];
    if (fw && [weightPopup indexOfItemWithTitle:fw] >= 0)
        [weightPopup selectItemWithTitle:fw];
    [lineCombo setStringValue:[NSString stringWithFormat:@"%g",
        [d floatForKey:@"AQTLineSpacing"]]];
    [letterCombo setStringValue:[NSString stringWithFormat:@"%g",
        [d floatForKey:@"AQTLetterSpacing"]]];
    [shellField setStringValue:([d stringForKey:@"AQTShellPath"]
                                ? [d stringForKey:@"AQTShellPath"] : @"")];
    [scrollField setStringValue:[NSString stringWithFormat:@"%d",
        (int)[d integerForKey:@"AQTScrollback"]]];
    [metaCheck setState:([d boolForKey:@"AQTOptionAsMeta"] ? NSOnState : NSOffState)];
    [oscCheck setState:([d boolForKey:@"AQTAllowOSC52"] ? NSOnState : NSOffState)];
    [windowCloseCheck setState:([d boolForKey:@"AQTConfirmWindowClose"] ? NSOnState : NSOffState)];
    [tabCloseCheck setState:([d boolForKey:@"AQTConfirmTabClose"] ? NSOnState : NSOffState)];
}

- (void)showWindow:(id)sender
{
    [self syncFromDefaults];
    [super showWindow:sender];
    [[self window] makeKeyAndOrderFront:sender];
    [[self window] makeFirstResponder:applyButton];
}

- (void)applySettings:(id)sender
{
    (void)sender;
    [self applyValues];
    [[self window] orderOut:self];
}

- (void)applyLive:(id)sender
{
    (void)sender;
    [self applyValues];
}

- (void)applyValues
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    int sb = [[scrollField stringValue] intValue];
    float size = [[sizeCombo stringValue] floatValue];
    float line = [[lineCombo stringValue] floatValue];
    float letter = [[letterCombo stringValue] floatValue];
    if (sb < 100) sb = 5000;
    if (size < 6.0f) size = 11.0f;
    if (size > 72.0f) size = 72.0f;
    if (line < -4.0f) line = -4.0f;
    if (line > 32.0f) line = 32.0f;
    if (letter < -2.0f) letter = -2.0f;
    if (letter > 16.0f) letter = 16.0f;
    size = floor(size * 100.0f + 0.5f) / 100.0f;
    line = floor(line * 100.0f + 0.5f) / 100.0f;
    letter = floor(letter * 100.0f + 0.5f) / 100.0f;

    [d setObject:[[themePopup selectedItem] title] forKey:@"AQTThemeName"];
    [d setObject:[[fontPopup selectedItem] title] forKey:@"AQTFontName"];
    [d setFloat:size forKey:@"AQTFontSize"];
    [d setObject:[[weightPopup selectedItem] title] forKey:@"AQTFontWeight"];
    [d setFloat:line forKey:@"AQTLineSpacing"];
    [d setFloat:letter forKey:@"AQTLetterSpacing"];
    [d setObject:[shellField stringValue] forKey:@"AQTShellPath"];
    [d setInteger:sb forKey:@"AQTScrollback"];
    [d setBool:([metaCheck state] == NSOnState) forKey:@"AQTOptionAsMeta"];
    [d setBool:([oscCheck state] == NSOnState) forKey:@"AQTAllowOSC52"];
    [d setBool:([windowCloseCheck state] == NSOnState) forKey:@"AQTConfirmWindowClose"];
    [d setBool:([tabCloseCheck state] == NSOnState) forKey:@"AQTConfirmTabClose"];
    [d synchronize];

    [sizeCombo setStringValue:[NSString stringWithFormat:@"%g", size]];
    [lineCombo setStringValue:[NSString stringWithFormat:@"%g", line]];
    [letterCombo setStringValue:[NSString stringWithFormat:@"%g", letter]];
    [scrollField setStringValue:[NSString stringWithFormat:@"%d", sb]];

    [[NSNotificationCenter defaultCenter]
        postNotificationName:@"AQTPreferencesChanged" object:self];
}

- (void)closePanel:(id)sender
{
    (void)sender;
    [[self window] orderOut:self];
}

- (void)controlTextDidEndEditing:(NSNotification *)n
{
    id obj = [n object];
    if (obj == sizeCombo || obj == lineCombo || obj == letterCombo ||
        obj == shellField || obj == scrollField)
        [self applyValues];
}

@end
