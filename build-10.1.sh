#!/bin/sh
# Build AquaTerm for Mac OS X 10.1 / PowerPC with the system gcc 2.95.
set -e

cd "$(dirname "$0")"

CC=${CC:-cc}
APP=build/AquaTerm.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
# 10.1 ignores this key, but set it correctly for documentation.
sed 's#<string>10\.4</string>#<string>10.1</string>#' \
    Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

CFLAGS="-O2 -g -Wall -DAQT_PUMA=1"
INCLUDES="-Isrc"
FRAMEWORKS="-framework Cocoa -framework Carbon"

echo "Compiling AquaTerm for 10.1..."
$CC $CFLAGS $INCLUDES \
    -o "$APP/Contents/MacOS/AquaTerm" \
    src/main.m \
    src/AQTAppDelegate.m \
    src/AQTCompat.m \
    src/AQTPreferencesController.m \
    src/AQTWindowController.m \
    src/AQTTerminalView.m \
    src/AQTSession.m \
    src/AQTTabBarView.m \
    src/AQTNativeTabBar.m \
    src/AQTSplitView.m \
    src/AQTTheme.m \
    src/AQTScreen.c \
    src/AQTVT.c \
    $FRAMEWORKS $LIBS

echo "Built $APP"
