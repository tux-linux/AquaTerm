#import <Cocoa/Cocoa.h>

@interface AQTPreferencesController : NSWindowController {
    NSPopUpButton *themePopup;
    NSPopUpButton *fontPopup;
    NSComboBox *sizeCombo;
    NSPopUpButton *weightPopup;
    NSComboBox *lineCombo;
    NSComboBox *letterCombo;
    NSTextField *shellField;
    NSTextField *scrollField;
    NSButton *metaCheck;
    NSButton *oscCheck;
}
- (void)applySettings:(id)sender;
- (void)closePanel:(id)sender;
@end
