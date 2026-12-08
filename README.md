# AquaTerm

A native Cocoa terminal for **Mac OS X 10.4 Tiger** on PowerPC.

AquaTerm is written in plain Objective-C 1.0 and C. It does not use Python,
Swift, ARC, garbage collection, or modern-only AppKit APIs. The terminal
screen, VT parser, and PTY plumbing are C; the window, tabs, split panes,
menus, and preferences are AppKit.

![AquaTerm running on Tiger](screenshots/light.png)

## Features

- Aqua-style tabbed window with a custom tab strip, close buttons, and `+`.
- Nested split panes (left/right and top/bottom) inside each tab.
- Light (Terminal.app-like white) and Dark themes.
- VT100/xterm parser with:
  - UTF-8 input, wide characters, box drawing, and DEC special graphics.
  - 16-color, 256-color, and 24-bit truecolor SGR.
  - Alternate screen, scroll regions, insert/delete, erase, tabs, cursor save.
  - Bracketed paste, application cursor/keypad, focus events.
  - Mouse reporting (X10, normal, button-motion, any-motion; X10/SGR/urxvt).
  - OSC 0/1/2 window titles, OSC 8 hyperlinks, OSC 52 clipboard writes.
- Scrollback ring buffer (5000 lines by default, configurable).
- Mouse selection, drag selection, Shift+PageUp/PageDown scrolling.
- Standard copy/paste with **Cmd+C** and **Cmd+V**.
- Drag and drop file paths into the terminal (shell-quoted).
- Input method (IME) marked text support.
- Font family, size, weight, line spacing, and letter spacing controls.
- Local shells only. There is deliberately no built-in SSH launcher; type
  `ssh` in the terminal as usual.

## Build

Requirements:

- Mac OS X 10.4.11 (PowerPC tested).
- Xcode 2.5 / gcc 4.0.1.
- The `MacOSX10.4u.sdk`.

```sh
./build.sh
open build/AquaTerm.app
```

If the SDK is not at the default location:

```sh
SDK=/path/to/MacOSX10.4u.sdk ./build.sh
```

`build.sh` produces `build/AquaTerm.app`. Keep it anywhere; it is a normal
double-clickable application bundle. Copy it to `/Applications` if desired.

### Demo mode

The demo opens tabs and split panes and runs a few colorful commands. It is
useful for screenshots and smoke testing:

```sh
build/AquaTerm.app/Contents/MacOS/AquaTerm --demo
build/AquaTerm.app/Contents/MacOS/AquaTerm --demo -AQTDemoTab 1
build/AquaTerm.app/Contents/MacOS/AquaTerm --demo -AQTThemeName Dark
```

`-AQTDemoTab` selects the final tab (0 is the split/info tab, 1 is the color
tab). These are NSUserDefaults argument-domain keys.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| Cmd+N | New window |
| Cmd+T | New tab |
| Cmd+W | Close pane, or tab if the pane is alone |
| Cmd+Shift+W | Close window |
| Cmd+D | Split left/right |
| Cmd+Shift+D | Split top/bottom |
| Cmd+1 … Cmd+9 | Select tab |
| Cmd+Shift+] / Cmd+Shift+[ | Next / previous tab |
| Cmd+Option+Right / Left | Focus next / previous pane |
| Cmd+C / Cmd+V | Copy / paste |
| Cmd+A | Select all scrollback |
| Cmd+K | Clear screen and scrollback |
| Cmd+= / Cmd+- | Bigger / smaller font |
| Cmd+0 | Reset font size to 11 |
| Cmd+, | Preferences |
| Cmd+? | Help |

Terminal keys: arrows, Home/End, PageUp/PageDown, F1–F12, Option-as-Meta
(optional), Ctrl+letter, Shift+Tab, etc.

## Screenshots

| | |
| --- | --- |
| ![Light](screenshots/light.png) | ![Dark](screenshots/dark.png) |
| ![256 colors](screenshots/colors.png) | ![Split panes](screenshots/splits.png) |

![Preferences](screenshots/preferences.png)

## Preferences

Open with **Cmd+,**. Settings apply immediately to existing terminals:

- Theme: Light or Dark.
- Font family and size.
- Weight: Regular or Bold.
- Line spacing: -1 to +8 extra pixels per row.
- Letter spacing: -1 to +4 extra pixels per cell.
- Shell path (empty means `$SHELL`).
- Scrollback line count.
- Option as Meta.
- Allow applications to set the clipboard with OSC 52.

## Testing the core

The VT parser/screen core has a standalone test program:

```sh
gcc -O2 -Isrc tests/vt_test.c src/AQTScreen.c src/AQTVT.c -o /tmp/vt_test
/tmp/vt_test
```

Expected output ends with `ALL TESTS PASSED`.

## Limitations

- Tiger only; no attempt is made to support 10.5+ as a minimum target.
- No tab reordering, torn-off tabs, or native Tiger full-screen mode.
- No inline images (sixel/iTerm2), no ligatures, no transparency/blur.
- The font is a single family; missing glyphs fall back to the system font.
- When the binary is launched directly from a remote SSH shell for testing,
  the WindowServer works but the desktop pasteboard service may not. Launch
  from Finder (double-click) for normal clipboard behavior.

## Layout

```
src/AQTCore.h                 C data structures and public core API
src/AQTScreen.c               cell grid, scrollback ring, selection copy
src/AQTVT.c                   UTF-8 + CSI/OSC/DCS parser
src/AQTSession.h/.m           forkpty, reader thread, main-thread dispatch
src/AQTTerminalView.h/.m      custom renderer, input, mouse, selection, IME
src/AQTWindowController.h/.m  tabs, split trees, focus, theme application
src/AQTTabBarView.h/.m        Aqua tab strip
src/AQTSplitView.h/.m         split divider styling and constraints
src/AQTTheme.h/.m             Light/Dark palettes and color resolution
src/AQTPreferencesController.h/.m  preferences panel
src/AQTAppDelegate.h/.m       menus, windows, demo sequence
src/main.m                    app startup, defaults, NSApplication run loop
Info.plist                    bundle metadata
build.sh                      gcc build script
tests/vt_test.c               standalone parser/screen tests
```

See [DEVELOPMENT.md](DEVELOPMENT.md) for architecture and porting notes.
