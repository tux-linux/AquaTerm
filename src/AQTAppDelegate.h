#import <Cocoa/Cocoa.h>

@class AQTWindowController, AQTPreferencesController;

@interface AQTAppDelegate : NSObject {
    NSMutableArray *controllers;
    AQTPreferencesController *prefs;
    BOOL demoMode;
    BOOL demoDark;
    BOOL quitting;
    BOOL quitSheetVisible;
}
- (AQTWindowController *)keyController;
- (BOOL)isQuitting;
- (void)installMenu;
- (void)newWindow:(id)sender;
- (void)newTab:(id)sender;
- (void)splitVertical:(id)sender;
- (void)splitHorizontal:(id)sender;
- (void)closePaneOrTab:(id)sender;
- (void)closeWindowAction:(id)sender;
- (void)selectTab:(id)sender;
- (void)nextTab:(id)sender;
- (void)previousTab:(id)sender;
- (void)focusNextPane:(id)sender;
- (void)focusPreviousPane:(id)sender;
- (void)selectTheme:(id)sender;
- (void)revealThemes:(id)sender;
- (void)showPreferences:(id)sender;
- (void)showAbout:(id)sender;
- (void)showHelp:(id)sender;
@end
