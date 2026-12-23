#!/bin/sh
# Build AquaTerm for Mac OS X on PowerPC.
#
# Usage:
#   ./build.sh          # Mac OS X 10.4 / Tiger (default, same as before)
#   ./build.sh 10.4     # Mac OS X 10.4 / Tiger
#   ./build.sh 10.1     # Mac OS X 10.1 / Puma
#
# The 10.1 build is intended for a 10.1 system with its system gcc and
# does not use the 10.4 SDK.  The 10.4 build uses the MacOSX10.4u SDK.
set -e

cd "$(dirname "$0")"

VERSION=${1:-10.4}
case "$VERSION" in
    10.1|10.1.5|puma) TARGET=10.1 ;;
    10.4|10.4u|tiger) TARGET=10.4 ;;
    *)
        echo "usage: $0 [10.1|10.4]" >&2
        exit 2
        ;;
esac

APP=build/AquaTerm.app
FRAMEWORKS="-framework Cocoa -framework Carbon"
LIBS=""
COMMON_SOURCES="src/main.m \
    src/AQTAppDelegate.m \
    src/AQTPreferencesController.m \
    src/AQTWindowController.m \
    src/AQTTerminalView.m \
    src/AQTSession.m \
    src/AQTTabBarView.m \
    src/AQTSplitView.m \
    src/AQTTheme.m \
    src/AQTConfig.m \
    src/AQTScreen.c \
    src/AQTVT.c"

if [ "$TARGET" = "10.1" ]; then
    CC=${CC:-cc}
    CFLAGS="-O2 -g -Wall -DAQT_PUMA=1"
    PLATFORM_FLAGS=""
    SOURCES="$COMMON_SOURCES src/AQTCompat.m src/AQTNativeTabBar.m"
    LABEL="Mac OS X 10.1"
else
    SDK=${SDK:-/Developer/SDKs/MacOSX10.4u.sdk}
    CC=${CC:-gcc}
    CFLAGS="-O2 -g -Wall -Wno-unused-parameter -fno-strict-aliasing"
    PLATFORM_FLAGS="-isysroot $SDK -mmacosx-version-min=10.4"
    SOURCES="$COMMON_SOURCES"
    LABEL="Mac OS X 10.4"
    if [ ! -d "$SDK" ]; then
        echo "error: $SDK not found (set SDK=/path/to/MacOSX10.4u.sdk)" >&2
        exit 1
    fi
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
if [ "$TARGET" = "10.1" ]; then
    # 10.1 ignores this key, but set it correctly for documentation.
    sed 's#<string>10\.4</string>#<string>10.1</string>#' \
        Info.plist > "$APP/Contents/Info.plist"
    OPENSSH_BUNDLE="vendor/openssh/puma"
else
    OPENSSH_BUNDLE="vendor/openssh/tiger"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d "$OPENSSH_BUNDLE/bin" ]; then
    mkdir -p "$APP/Contents/Resources/bin"
    cp "$OPENSSH_BUNDLE/bin/"* "$APP/Contents/Resources/bin/"
    chmod 755 "$APP/Contents/Resources/bin/"*
else
    echo "warning: $OPENSSH_BUNDLE/bin not found; building without bundled OpenSSH" >&2
fi
if ls "$OPENSSH_BUNDLE"/LICENSE* >/dev/null 2>&1; then
    mkdir -p "$APP/Contents/Resources/openssh"
    cp "$OPENSSH_BUNDLE"/LICENSE* "$APP/Contents/Resources/openssh/"
fi

echo "Compiling AquaTerm for $LABEL..."
$CC $CFLAGS -Isrc $PLATFORM_FLAGS \
    -o "$APP/Contents/MacOS/AquaTerm" \
    $SOURCES \
    $FRAMEWORKS $LIBS

echo "Built $APP"
