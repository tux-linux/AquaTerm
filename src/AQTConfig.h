/*
 * AQTConfig.h -- configurable preferences and application-support paths.
 *
 * The standalone AquaTerm app keeps its traditional keys and
 * ~/Library/Application Support/AquaTerm directory.  Embedding hosts can
 * redirect both so the embedded terminal has its own preferences/themes
 * without colliding with AquaTerm.app.
 */
#ifndef AQT_CONFIG_H
#define AQT_CONFIG_H

#import <Foundation/Foundation.h>

/* Set a prefix for AQT* NSUserDefaults keys.  Example prefix
   @"AQXTerminal" maps AQTThemeName -> AQXTerminalThemeName.  Pass nil/empty
   to restore standard NSUserDefaults key names. */
void AQTSetDefaultsPrefix(NSString *prefix);

/* Either [NSUserDefaults standardUserDefaults] or a proxy that maps AQT*
   keys through the configured prefix.  Return type is id so callers can use
   either object without casts. */
id AQTUserDefaults(void);

/* Override the per-user AquaTerm application-support directory.  Default is
   ~/Library/Application Support/AquaTerm. */
void AQTSetConfigBaseDirectory(NSString *directory);
NSString *AQTConfigBaseDirectory(void);

/* Create a directory and any missing parents (Puma's NSFileManager has no
   withIntermediateDirectories: API). */
void AQTEnsureDirectory(NSString *path);

#endif /* AQT_CONFIG_H */
