# AquaTerm development notes

AquaTerm targets Mac OS X 10.4.11 on PowerPC with gcc 4.0.1 and the
`MacOSX10.4u.sdk`. The code is deliberately conservative: Objective-C 1.0,
manual retain/release, plain C for the hot path, and no APIs introduced after
10.4.

## Architecture

```
PTY bytes
   |
   v
AQTVT (C)  -- UTF-8 decoder, CSI/OSC/DCS state machine
   |
   v
AQTScreen (C) -- cell grid + scrollback ring + cursor/scroll region
   |
   v
AQTSession (ObjC) -- forkpty, select() reader thread, main-thread dispatch
   |
   v
AQTTerminalView (ObjC) -- dirty-driven AppKit renderer and input view
   |
   v
AQTWindowController (ObjC) -- tab + split-pane tree, focus, themes
```

### C core

- `AQTCore.h` defines `AQTCell`, `AQTLine`, `AQTScreen`, and `AQTVT`.
  A cell stores two UTF-16 units (surrogate pairs are supported), attributes,
  foreground/background color values, and an OSC 8 link id.
- `AQTScreen.c` owns the scrollback ring (`cap`, `head`, `count`), the visible
  screen, erase/insert/delete/scroll operations, tabs, cursor save/restore,
  and selection-to-UTF-8 conversion. Each line has a stable `seq` id so a
  selection can survive scrolling.
- `AQTVT.c` is a byte-at-a-time parser. It handles UTF-8, C0 controls,
  CSI with private markers, OSC (title, hyperlinks, clipboard), and DCS
  swallowing. Mouse modes, bracketed paste, application cursor/keypad, focus
  events, and cursor visibility/style are tracked in `AQTVT`.

The core has no AppKit dependency. `tests/vt_test.c` exercises cursor
movement, wrapping, erase, scroll regions, SGR, alternate screen, DSR, and
selection copy.

### PTY session

`AQTSession` calls `forkpty()` with `xterm-256color`, `COLORTERM=truecolor`,
`TERM_PROGRAM=AquaTerm`, and a UTF-8 locale if none is set. The child execs
the requested shell as a login shell (`-bash`). The parent:

- sets the master fd non-blocking;
- creates a self-pipe for wakeups;
- runs a `select()` loop on a detached `NSThread`;
- reads at most 32 KiB at a time and forwards `NSData` to the main thread with
  `performSelectorOnMainThread:`;
- writes queued keyboard input from the main thread through the wake pipe.

All screen mutation therefore happens on the main thread; no locks protect the
cell grid. A single `NSLock` protects the pending-write buffer.

### Renderer

`AQTTerminalView` is a custom `NSView`, not an `NSTextView`. At 30 Hz the draw
timer checks a `pendingDraw` flag and calls `setNeedsDisplay:`. `drawRect:`
walks each visible row and:

1. batches adjacent cells with the same background color into one
   `NSRectFill`;
2. batches runs of narrow ASCII text with identical attributes into one
   `NSString drawAtPoint:withAttributes:`;
3. draws wide characters and box/block characters with custom geometry;
4. draws selection overlays and the caret;
5. draws the scrollback indicator.

`aqt_screen_mark_clean()` clears dirty flags after a frame.

The view owns keyboard handling (arrows, function keys, Ctrl combinations,
Option-as-Meta), mouse reporting (X10/SGR/urxvt encodings), drag selection,
scroll wheel, drag/drop, and the `NSTextInput` methods needed for IME.

### Window, tabs, splits

`AQTWindowController` owns a tab bar and a container. Each `AQTTab` holds a
root view and the active pane. Splitting wraps the active terminal in an
`AQTSplitView` with the old pane and a new session. Closing a pane promotes
its sibling; closing the last pane closes the tab. Splits can nest
arbitrarily.

The tab bar is a custom `NSView` that draws Aqua-style rounded tabs, close
buttons, and a `+` button. It uses `NSTrackingRect` instead of
`NSTrackingArea` (10.5+).

### Themes

`AQTTheme` builds Light and Dark palettes once and caches them. Cells store
either a palette index, `AQT_RGB(r,g,b)`, or `AQT_COLOR_DEFAULT`; the view
resolves them lazily. Selection colors, cursor color, and reverse video are
handled at draw time.

## Tiger / gcc 4.0 compatibility notes

These are real issues encountered while building on 10.4.11:

- `NSInteger`, `NSUInteger`, and `CGFloat` do not exist in the 10.4 SDK.
  Use `int`, `unsigned int`, `float`.
- `NSWindowDelegate` is an informal protocol in 10.4. Do not put it in the
  `@interface` protocol list; implement the methods directly.
- `NSRunLoopCommonModes` does not exist. Register timers in both
  `NSDefaultRunLoopMode` and `NSEventTrackingRunLoopMode`.
- `+[NSBezierPath bezierPathWithRoundedRect:xRadius:yRadius:]` is 10.5+.
  `AQTTabBarView` builds rounded paths from arcs instead.
- `NSString stringByReplacingOccurrencesOfString:withString:` is 10.5+.
  Use `componentsSeparatedByString:` + `componentsJoinedByString:`.
- `NSTrackingArea` and `NSGradient` are 10.5+. Use `NSTrackingRect` and
  explicit fills.
- `NSRunLoopCommonModes`, `NSTextInputClient`, and fast enumeration are not
  available/portable. Use `NSEnumerator`.
- A programmatic main menu needs Tiger's private `NSMenu._name` set to
  `NSMainMenu` for the menu bar and `NSAppleMenu` for the application menu.
  Without it, the WindowServer displays an extra phantom application menu.
  The code sets it with KVC:

  ```objc
  [mainMenu setValue:@"NSMainMenu" forKey:@"name"];
  [appMenu setValue:@"NSAppleMenu" forKey:@"name"];
  ```

  This is why the app menu item and submenu titles are empty strings; the
  system substitutes the application name in bold.
- `forkpty()` is in libc on Tiger; there is no `-lutil` to link.
- gcc 4.0 warns about non-ASCII characters in CFString literals. Use octal
  escapes or `%C` formatting for characters such as the ellipsis.
- `NSUInteger`/`CGFloat` in source will compile on modern SDKs but fail on
  Tiger; keep the source 10.4-clean.

## Build

`build.sh` compiles every `.m` and `.c` file directly with gcc:

```sh
gcc -O2 -g -Wall -Wno-unused-parameter -fno-strict-aliasing \
    -Isrc -isysroot /Developer/SDKs/MacOSX10.4u.sdk \
    -mmacosx-version-min=10.4 \
    -framework Cocoa \
    -o build/AquaTerm.app/Contents/MacOS/AquaTerm ...
```

It writes `Info.plist` and `PkgInfo` into the bundle. The resulting app is a
normal double-clickable `.app`.

## Testing

- Core tests:

  ```sh
  gcc -O2 -Isrc tests/vt_test.c src/AQTScreen.c src/AQTVT.c -o /tmp/vt_test
  /tmp/vt_test
  ```

- Manual GUI smoke test on Tiger:
  - `--demo` creates tabs, a vertical split, and a horizontal split.
  - `--demo -AQTDemoTab 1` shows 256-color and truecolor output.
  - `--demo -AQTThemeName Dark` checks the dark palette.
  - Cmd+T / Cmd+D / Cmd+Shift+D / Cmd+W / Cmd+Shift+] / Cmd+1 smoke-test the
    tab and pane actions.
  - Cmd+, opens Preferences; changing font size/weight/line spacing should
    reflow every open terminal immediately.

Note: when the app is launched directly from an SSH shell rather than Finder,
the WindowServer is reachable but the desktop pasteboard service may not be.
Copy/paste code is still exercised; test clipboard behavior from a normal
Finder launch.

## Future work

- Tab reordering and a tab overflow menu.
- Per-tab working-directory titles via OSC 7 or `tcgetpgrp`.
- Bell preferences and visual bell.
- Search-in-scrollback.
- Encoding selection (currently UTF-8).
- Inline images if a sane Tiger-compatible format is chosen.
- More complete terminfo coverage and a few more xterm private modes.

## Source map

| File | Responsibility |
| --- | --- |
| `src/AQTCore.h` | C types and API |
| `src/AQTScreen.c` | cell grid, scrollback, erase/scroll, selection copy |
| `src/AQTVT.c` | UTF-8/CSI/OSC/DCS parser and terminal modes |
| `src/AQTSession.m` | `forkpty`, reader thread, write queue, title/clipboard callbacks |
| `src/AQTTerminalView.m` | rendering, keyboard, mouse, selection, IME, drag/drop |
| `src/AQTWindowController.m` | tab model, split tree, focus, theme/prefs application |
| `src/AQTTabBarView.m` | tab strip drawing and hit testing |
| `src/AQTSplitView.m` | divider drawing and minimum pane sizes |
| `src/AQTTheme.m` | Light/Dark palettes and color resolution |
| `src/AQTPreferencesController.m` | preferences UI and defaults |
| `src/AQTAppDelegate.m` | menus, window lifecycle, demo mode |
| `src/main.m` | startup and default values |
