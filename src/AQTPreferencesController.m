#import "AQTPreferencesController.h"
#import "AQTTheme.h"

@interface AQTPreferencesController (Private)
- (void)buildUI;
- (void)syncFromDefaults;
- (NSTextField *)labelWithTitle:(NSString *)title frame:(NSRect)frame;
- (void)addFont:(NSString *)name toPopup:(NSPopUpButton *)popup;
- (void)addNumber:(int)value toPopup:(NSPopUpButton *)popup;
- (void)selectTag:(int)value inPopup:(NSPopUpButton *)popup;
@end

@implementation AQTPreferencesController

- (id)init
{
    NSWindow *w;
    NSRect frame = NSMakeRect(0, 0, 460, 360);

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

- (NSTextField *)labelWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSTextField *t = [[NSTextField alloc] initWithFrame:frame];
    [t setStringValue:title];
    [t setBezeled:NO];
    [t setDrawsBackground:NO];
    [t setEditable:NO];
    [t setSelectable:NO];
    [t setAlignment:NSRightTextAlignment];
    [t setFont:[NSFont systemFontOfSize:12.0f]];
    [[[self window] contentView] addSubview:t];
    [t release];
    return t;
}

- (void)addFont:(NSString *)name toPopup:(NSPopUpButton *)popup
{
    if ([NSFont fontWithName:name size:12.0f])
        [popup addItemWithTitle:name];
}

- (void)addNumber:(int)value toPopup:(NSPopUpButton *)popup
{
    NSString *title;
    if (value > 0) title = [NSString stringWithFormat:@"+%d", value];
    else title = [NSString stringWithFormat:@"%d", value];
    [popup addItemWithTitle:title];
    [[popup lastItem] setTag:value];
}

- (void)selectTag:(int)value inPopup:(NSPopUpButton *)popup
{
    int i;
    for (i = 0; i < [popup numberOfItems]; i++) {
        if ([[popup itemAtIndex:i] tag] == value) {
            [popup selectItemAtIndex:i];
            return;
        }
    }
    [popup selectItemAtIndex:0];
}

- (void)buildUI
{
    NSView *cv = [[self window] contentView];
    NSTextField *label;
    NSButton *note;
    NSButton *apply, *close;

    label = [self labelWithTitle:@"Theme:" frame:NSMakeRect(20, 318, 90, 20)];
    (void)label;
    themePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(118, 313, 210, 26)
                                            pullsDown:NO];
    {
        NSArray *names = [AQTTheme themeNames];
        NSEnumerator *e = [names objectEnumerator];
        NSString *n;
        while ((n = [e nextObject])) [themePopup addItemWithTitle:n];
    }
    [themePopup setTarget:self];
    [themePopup setAction:@selector(applySettings:)];
    [cv addSubview:themePopup];
    [themePopup release];

    label = [self labelWithTitle:@"Font:" frame:NSMakeRect(20, 284, 90, 20)];
    (void)label;
    fontPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(118, 279, 210, 26)
                                           pullsDown:NO];
    [self addFont:@"Monaco" toPopup:fontPopup];
    [self addFont:@"Courier New" toPopup:fontPopup];
    [self addFont:@"Courier" toPopup:fontPopup];
    [self addFont:@"Andale Mono" toPopup:fontPopup];
    [self addFont:@"Lucida Console" toPopup:fontPopup];
    [self addFont:@"Menlo" toPopup:fontPopup];
    if ([fontPopup numberOfItems] == 0)
        [fontPopup addItemWithTitle:@"Monaco"];
    [fontPopup setTarget:self];
    [fontPopup setAction:@selector(applySettings:)];
    [cv addSubview:fontPopup];
    [fontPopup release];

    label = [self labelWithTitle:@"Size:" frame:NSMakeRect(20, 250, 90, 20)];
    (void)label;
    sizePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(118, 245, 90, 26)
                                           pullsDown:NO];
    {
        static const int sizes[] = {9, 10, 11, 12, 13, 14, 16, 18, 20, 22, 24};
        int i;
        for (i = 0; i < (int)(sizeof(sizes) / sizeof(sizes[0])); i++) {
            NSString *s = [NSString stringWithFormat:@"%d", sizes[i]];
            [sizePopup addItemWithTitle:s];
            [[sizePopup lastItem] setTag:sizes[i]];
        }
    }
    [sizePopup setTarget:self];
    [sizePopup setAction:@selector(applySettings:)];
    [cv addSubview:sizePopup];
    [sizePopup release];

    label = [self labelWithTitle:@"Weight:" frame:NSMakeRect(220, 250, 70, 20)];
    (void)label;
    weightPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(298, 245, 110, 26)
                                             pullsDown:NO];
    [weightPopup addItemWithTitle:@"Regular"];
    [weightPopup addItemWithTitle:@"Bold"];
    [weightPopup setTarget:self];
    [weightPopup setAction:@selector(applySettings:)];
    [cv addSubview:weightPopup];
    [weightPopup release];

    label = [self labelWithTitle:@"Line spacing:" frame:NSMakeRect(20, 216, 90, 20)];
    (void)label;
    linePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(118, 211, 90, 26)
                                           pullsDown:NO];
    {
        static const int vals[] = {-1, 0, 1, 2, 3, 4, 6, 8};
        int i;
        for (i = 0; i < (int)(sizeof(vals) / sizeof(vals[0])); i++)
            [self addNumber:vals[i] toPopup:linePopup];
    }
    [linePopup setTarget:self];
    [linePopup setAction:@selector(applySettings:)];
    [linePopup setToolTip:@"Extra pixels per row; -1 tightens the default."];
    [cv addSubview:linePopup];
    [linePopup release];

    label = [self labelWithTitle:@"Letter spacing:" frame:NSMakeRect(220, 216, 70, 20)];
    (void)label;
    letterPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(298, 211, 90, 26)
                                             pullsDown:NO];
    {
        static const int vals[] = {-1, 0, 1, 2, 3, 4};
        int i;
        for (i = 0; i < (int)(sizeof(vals) / sizeof(vals[0])); i++)
            [self addNumber:vals[i] toPopup:letterPopup];
    }
    [letterPopup setTarget:self];
    [letterPopup setAction:@selector(applySettings:)];
    [letterPopup setToolTip:@"Extra pixels between cells."];
    [cv addSubview:letterPopup];
    [letterPopup release];

    label = [self labelWithTitle:@"Shell:" frame:NSMakeRect(20, 176, 90, 20)];
    (void)label;
    shellField = [[NSTextField alloc] initWithFrame:NSMakeRect(118, 171, 320, 26)];
    [shellField setFont:[NSFont userFixedPitchFontOfSize:11.0f]];
    [shellField setToolTip:@"Absolute path to the shell. Empty uses $SHELL."];
    [cv addSubview:shellField];
    [shellField release];

    label = [self labelWithTitle:@"Scrollback:" frame:NSMakeRect(20, 138, 90, 20)];
    (void)label;
    scrollField = [[NSTextField alloc] initWithFrame:NSMakeRect(118, 133, 90, 26)];
    [scrollField setFont:[NSFont userFixedPitchFontOfSize:11.0f]];
    [scrollField setToolTip:@"Number of lines kept above the viewport."];
    [cv addSubview:scrollField];
    [scrollField release];

    metaCheck = [[NSButton alloc] initWithFrame:NSMakeRect(116, 98, 320, 22)];
    [metaCheck setButtonType:NSSwitchButton];
    [metaCheck setTitle:@"Use Option key as Meta"];
    [metaCheck setFont:[NSFont systemFontOfSize:12.0f]];
    [cv addSubview:metaCheck];
    [metaCheck release];

    oscCheck = [[NSButton alloc] initWithFrame:NSMakeRect(116, 70, 320, 22)];
    [oscCheck setButtonType:NSSwitchButton];
    [oscCheck setTitle:@"Allow applications to set the clipboard (OSC 52)"];
    [oscCheck setFont:[NSFont systemFontOfSize:12.0f]];
    [cv addSubview:oscCheck];
    [oscCheck release];

    note = [[NSButton alloc] initWithFrame:NSMakeRect(118, 42, 320, 20)];
    [note setButtonType:NSMomentaryPushButton];
    [note setBordered:NO];
    [note setTitle:@"Changes apply to existing terminals immediately."];
    [note setFont:[NSFont systemFontOfSize:10.0f]];
    [note setEnabled:NO];
    [cv addSubview:note];
    [note release];

    apply = [[NSButton alloc] initWithFrame:NSMakeRect(238, 8, 100, 30)];
    [apply setTitle:@"Apply"];
    [apply setBezelStyle:NSRoundedBezelStyle];
    [apply setKeyEquivalent:@"\r"];
    [apply setTarget:self];
    [apply setAction:@selector(applySettings:)];
    [cv addSubview:apply];
    [apply release];

    close = [[NSButton alloc] initWithFrame:NSMakeRect(344, 8, 100, 30)];
    [close setTitle:@"Close"];
    [close setBezelStyle:NSRoundedBezelStyle];
    [close setTarget:self];
    [close setAction:@selector(closePanel:)];
    [cv addSubview:close];
    [close release];
}

- (void)syncFromDefaults
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *tn = [d stringForKey:@"AQTThemeName"];
    NSString *fn = [d stringForKey:@"AQTFontName"];
    NSString *fw = [d stringForKey:@"AQTFontWeight"];
    float fs = [d floatForKey:@"AQTFontSize"];
    int size = (int)(fs + 0.5f);

    if (tn) [themePopup selectItemWithTitle:tn];
    if (fn && [fontPopup indexOfItemWithTitle:fn] >= 0)
        [fontPopup selectItemWithTitle:fn];
    if (size < 6) size = 11;
    [self selectTag:size inPopup:sizePopup];
    if (fw && [weightPopup indexOfItemWithTitle:fw] >= 0)
        [weightPopup selectItemWithTitle:fw];
    [self selectTag:(int)[d integerForKey:@"AQTLineSpacing"] inPopup:linePopup];
    [self selectTag:(int)[d integerForKey:@"AQTLetterSpacing"] inPopup:letterPopup];
    [shellField setStringValue:([d stringForKey:@"AQTShellPath"]
                                ? [d stringForKey:@"AQTShellPath"] : @"")];
    [scrollField setStringValue:[NSString stringWithFormat:@"%d",
        (int)[d integerForKey:@"AQTScrollback"]]];
    [metaCheck setState:([d boolForKey:@"AQTOptionAsMeta"] ? NSOnState : NSOffState)];
    [oscCheck setState:([d boolForKey:@"AQTAllowOSC52"] ? NSOnState : NSOffState)];
}

- (void)showWindow:(id)sender
{
    [self syncFromDefaults];
    [super showWindow:sender];
    [[self window] makeKeyAndOrderFront:sender];
}

- (void)applySettings:(id)sender
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    int sb = [[scrollField stringValue] intValue];
    (void)sender;
    if (sb < 100) sb = 5000;

    [d setObject:[[themePopup selectedItem] title] forKey:@"AQTThemeName"];
    [d setObject:[[fontPopup selectedItem] title] forKey:@"AQTFontName"];
    [d setInteger:[[sizePopup selectedItem] tag] forKey:@"AQTFontSize"];
    [d setObject:[[weightPopup selectedItem] title] forKey:@"AQTFontWeight"];
    [d setInteger:[[linePopup selectedItem] tag] forKey:@"AQTLineSpacing"];
    [d setInteger:[[letterPopup selectedItem] tag] forKey:@"AQTLetterSpacing"];
    [d setObject:[shellField stringValue] forKey:@"AQTShellPath"];
    [d setInteger:sb forKey:@"AQTScrollback"];
    [d setBool:([metaCheck state] == NSOnState) forKey:@"AQTOptionAsMeta"];
    [d setBool:([oscCheck state] == NSOnState) forKey:@"AQTAllowOSC52"];
    [d synchronize];
    [scrollField setStringValue:[NSString stringWithFormat:@"%d", sb]];

    [[NSNotificationCenter defaultCenter]
        postNotificationName:@"AQTPreferencesChanged" object:self];
}

- (void)closePanel:(id)sender
{
    (void)sender;
    [[self window] orderOut:self];
}

@end
