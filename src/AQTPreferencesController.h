#import <Cocoa/Cocoa.h>

@interface AQTPreferencesController : NSWindowController {
    NSPopUpButton *themePopup;
    NSPopUpButton *fontPopup;
    NSPopUpButton *sizePopup;
    NSPopUpButton *weightPopup;
    NSPopUpButton *linePopup;
    NSPopUpButton *letterPopup;
    NSTextField *shellField;
    NSTextField *scrollField;
    NSButton *metaCheck;
    NSButton *oscCheck;
}
- (void)applySettings:(id)sender;
- (void)closePanel:(id)sender;
@end
