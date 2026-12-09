#!/bin/sh
# Build AquaTerm for Mac OS X 10.4 / PowerPC with gcc 4.0.
set -e

cd "$(dirname "$0")"

SDK=${SDK:-/Developer/SDKs/MacOSX10.4u.sdk}
CC=${CC:-gcc}
APP=build/AquaTerm.app

if [ ! -d "$SDK" ]; then
    echo "error: $SDK not found (set SDK=/path/to/MacOSX10.4u.sdk)" >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

CFLAGS="-O2 -g -Wall -Wno-unused-parameter -fno-strict-aliasing"
INCLUDES="-Isrc"
FRAMEWORKS="-framework Cocoa -framework Carbon"
LIBS=""

echo "Compiling AquaTerm..."
$CC $CFLAGS $INCLUDES -isysroot "$SDK" -mmacosx-version-min=10.4 \
    -o "$APP/Contents/MacOS/AquaTerm" \
    src/main.m \
    src/AQTAppDelegate.m \
    src/AQTPreferencesController.m \
    src/AQTWindowController.m \
    src/AQTTerminalView.m \
    src/AQTSession.m \
    src/AQTTabBarView.m \
    src/AQTSplitView.m \
    src/AQTTheme.m \
    src/AQTScreen.c \
    src/AQTVT.c \
    $FRAMEWORKS $LIBS

echo "Built $APP"
