# AquaTerm

A native Cocoa terminal for **Mac OS X 10.4 Tiger** and **Mac OS X 10.1
Puma** on PowerPC.

Tiger is the primary target. The 10.1 Puma build is an experimental
compatibility build: it is expected to work, but it may not be perfect and can
have performance issues, especially with heavy output or large windows.

AquaTerm is written in plain Objective-C 1.0 and C. It does not use Python,
Swift, ARC, garbage collection, or modern-only AppKit APIs. The terminal
screen, VT parser, and PTY plumbing are C; the window, tabs, split panes,
menus, and preferences are AppKit.

![AquaTerm running on Tiger](screenshots/light.png)

## Features

- Aqua-style tabbed window with close buttons and **Cmd+T** new tabs. On
  Tiger, a real HIToolbox metal tab strip hides automatically when there is
  only one tab; inactive tabs fade into the metal and the selected tab stays
  solid and connects to the content. On Puma, the native `NSTabView` tab
  strip is used and also hides when there is only one tab.
- Split panes (left/right and top/bottom) inside each tab. Splitting in the
  same direction adds a pane to the existing split and make all panes equal
  (2, 3, 4, …); a different direction nests a new split.
- Pane headers with a grip: drag a pane onto another pane to swap their
  contents (iTerm2-style rearrangement within a tab). Split dividers are
  slightly thicker and have a grab grip.
- Native Aqua `NSScroller` on the right of every terminal pane, with a
  graphite tint. It updates live with scrollback.
- I-beam text cursor over terminal content, open-hand cursor over the pane
  drag header, and arrow in the window chrome/outside the window.
- Light (Terminal.app-like white), Dark, and user-defined themes.
- Custom themes are loaded from
  `~/Library/Application Support/AquaTerm/Themes/*.theme`.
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
- Font family (all installed fixed-pitch fonts are detected automatically), size, weight, line spacing, and letter spacing controls.
  Size and spacing use editable combo boxes; fractional values are accepted
  and rounded to hundredths.
- A shell that exits closes its pane, or its tab when it is the only pane.
- While a **foreground subprocess** is running (nvim, ssh, less, etc.), the
  native document-edited dot appears inside the red close button. An idle
  login shell does not trigger it.
- Tab and window titles follow the **foreground process** and its CLI
  arguments (`vim file.txt`, `ssh host`, …), truncated with `...` when too
  long. They fall back to the shell/OSC title when the foreground process
  exits.
- A small gray dot appears to the left of an inactive tab's name when that
  tab produces new output. Selecting the tab clears the dot.
- Closing a window or tab shows a window-attached Aqua sheet with **Cancel**
  and **Terminate** (Terminate is on the right and is the default). Separate
  Preferences checkboxes control the window-close and tab-close sheets.
  Cmd+W closes the Preferences window when it is focused.
- Cmd+Q shows a Terminate/Cancel sheet when a foreground subprocess is
  running.
- Cmd+Option+Left/Right focuses the previous/next split pane. Shift+Left and
  Shift+Right select the previous/next tab.
- Local shells only. There is deliberately no built-in SSH launcher; type
  `ssh` in the terminal as usual. `AquaTerm.app` bundles a pinned current
  OpenSSH client (`10.6p2`: `ssh`, `scp`, `sftp`, `ssh-keygen`, `ssh-agent`,
  `ssh-add`, `ssh-keyscan`, `ssh-copy-id`) in `Contents/Resources/bin` and prepends it to
  the shell's `PATH`, keeping it ahead after shell startup config (including
  `tcsh`/`csh` and fish `fish_user_paths`), so the bundled tools are used
  without changing the system installation. Crypto and zlib are statically
  linked into the binaries; they only depend on the system `libSystem`.

### Mouse-reporting note for nvim/vim

Mouse reporting is enabled by the application, not by AquaTerm. In nvim/vim,
run `:set mouse=a` (and put it in your `init.vim`/`.vimrc`). On the nvim 0.12
build tested here, `nvim -u somefile` resets `mouse` during startup even if the
file sets it; a normal `init.vim` with `set mouse=a` keeps it enabled. Check
with `:set mouse?`. With mouse enabled, AquaTerm sends SGR clicks/drags/wheel
events and nvim responds.

## Build

Requirements:

- Mac OS X 10.4.11 (PowerPC) for the Tiger build.
- Mac OS X 10.1 (PowerPC) for the Puma build.
- Tiger build: Xcode 2.5 / gcc 4.0.1 and the `MacOSX10.4u.sdk`.
- Puma build: the system gcc that ships with 10.1; build on the 10.1 machine.
- Optional: `sshpass` on the modern Mac when using `AQT_SSH_PASS` with
  `scripts/deploy-ppc.sh`.
- OpenSSH binaries are prebuilt into `vendor/openssh/{tiger,puma}/` by
  `tools/build-openssh.sh` (see `DEVELOPMENT.md`). Rebuild them when updating
  OpenSSH; run the script from a modern Mac while the needed build VM is
  reachable. Rebuilding OpenSSH also needs MacPorts' static OpenSSL/zlib on
  Tiger and the GCC 3.3.6 toolchain on Puma; see `DEVELOPMENT.md`.

The build script selects the target:

```sh
./build.sh          # Tiger / 10.4 (default)
./build.sh 10.4     # Tiger / 10.4
./build.sh 10.1     # Puma / 10.1
open build/AquaTerm.app
```

The default with no argument is the Tiger build, so a plain `./build.sh` on
the Tiger machine keeps working as before. The 10.1 target uses the same
sources with `AQT_PUMA` enabled.

For a Tiger build with the SDK in another location:

```sh
SDK=/path/to/MacOSX10.4u.sdk ./build.sh
```

`build.sh` produces `build/AquaTerm.app`. Keep it anywhere; it is a normal
double-clickable application bundle. Copy it to `/Applications` if desired.
It copies the target's bundled OpenSSH binaries from `vendor/openssh/` into
`Contents/Resources/bin` (and their licenses into
`Contents/Resources/openssh`); if those binaries are absent the build warns
and still produces an app using the system `ssh`. `scripts/deploy-ppc.sh`
refuses to deploy without the matching OpenSSH bundle and tells you which
`tools/build-openssh.sh --target ...` command to run.

To deploy and build from a modern Mac over SSH (using the legacy SSH options
needed by 10.1/10.4):

```sh
AQT_SSH_PASS=password sh scripts/deploy-ppc.sh nicolas@192.168.64.2  # Puma
AQT_SSH_PASS=password sh scripts/deploy-ppc.sh nicolas@192.168.1.32  # Tiger
```

The script uploads the current source tree (including `vendor/openssh/`),
detects Puma vs Tiger from `uname -r`, runs `./build.sh 10.1` or
`./build.sh 10.4` there, and installs to `~/Applications/AquaTerm.app`. It
requires the matching prebuilt OpenSSH bundle locally; if missing, run
`tools/build-openssh.sh --target puma` or `--target tiger` first. Overrides
include `AQT_SSH_SOCKET` (reuse an existing ControlMaster socket),
`AQT_REMOTE_SRC`, and `AQT_REMOTE_APP_DIR`.

The Puma build is a compatibility port, not a universal binary. It is
expected to be imperfect and may be slower than the Tiger build on the same
hardware, particularly during heavy terminal output, though Puma text
rendering, resizing, tab repainting, and idle CPU usage have been improved.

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
| Cmd+W | Close pane, tab, or window; closes Preferences when it is focused |
| Cmd+Shift+W | Close window |
| Shift+Left / Shift+Right | Previous / next tab |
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
| Cmd+Q | Quit AquaTerm (Terminate/Cancel sheet if a foreground subprocess is running) |
| Cmd+? | Help |

Terminal keys: arrows, Home/End, PageUp/PageDown, F1–F12, Option-as-Meta
(optional), Ctrl+letter, Shift+Tab, etc.

Drag a split divider to resize panes. Drag a pane's header (the grip + title
strip) onto another pane in the same tab to swap the two panes. The native
scrollbar on the right scrolls the scrollback; Shift+PageUp/PageDown also work.

## Screenshots

The first three rows are from the Tiger 10.4 build; the last row shows the
Puma 10.1 build.

| | |
| --- | --- |
| ![Light](screenshots/light.png) | ![Dark](screenshots/dark.png) |
| ![256 colors](screenshots/colors.png) | ![Split panes](screenshots/splits.png) |
| ![One tab](screenshots/one-tab.png) | ![Preferences](screenshots/preferences.png) |
| ![Puma 10.1](screenshots/puma-light.png) | ![Puma 10.1 colors](screenshots/puma-colors.png) |

## Custom themes

Create `~/Library/Application Support/AquaTerm/Themes/YourName.theme`
(AquaTerm creates the folder and a `README.txt` on first launch). The
filename without `.theme` is the name shown in **View → Theme** and in
Preferences. Restart AquaTerm after adding or editing a theme.

Example:

```ini
background = #0b1020
foreground = #d8e0f0
cursor = #ffcc66
selection = #2a4a78
selectionForeground = #ffffff

color0 = #101828
color1 = #ff6b6b
color2 = #6bff95
color3 = #ffd166
color4 = #6bb6ff
color5 = #d58cff
color6 = #5ff0e0
color7 = #d8e0f0
color8 = #4a5878
color9 = #ff9a9a
color10 = #9affb5
color11 = #ffe08a
color12 = #9acbff
color13 = #e6b3ff
color14 = #a0fff5
color15 = #ffffff
```

Colors may be `#rgb`, `#rrggbb`, or `r,g,b` with components 0–255.
Themes whose filename contains `dark` start from the Dark palette;
others start from Light. A ready-to-copy sample is in
[`themes/Midnight Aqua.theme`](themes/Midnight%20Aqua.theme). The
`View → Theme → Reveal Themes Folder` menu item opens the folder in Finder.

## Preferences

Open with **Cmd+,**. Changes apply immediately; the **Apply** button applies and closes the Preferences window:

- Theme (including custom themes).
- Font family (fixed-pitch fonts installed on the system are listed automatically) and size.
- Weight: Regular or Bold.
- Line spacing: editable, extra pixels per row.
- Letter spacing: editable, extra pixels per cell.
- Shell path (empty means `$SHELL`).
- Scrollback line count.
- Option as Meta.
- Allow applications to set the clipboard with OSC 52.
- Confirm closing a busy window.
- Confirm closing busy tabs and split panes.

## Testing the core

The VT parser/screen core has a standalone test program:

```sh
gcc -O2 -Isrc tests/vt_test.c src/AQTScreen.c src/AQTVT.c -o /tmp/vt_test
/tmp/vt_test
```

Expected output ends with `ALL TESTS PASSED`.

The bundled OpenSSH compatibility patches (including the Puma 10.1 monotime
fix for pre-1970 clocks) have their own regression test:

```sh
sh tests/openssh_puma_test.sh
```

## Limitations

- Tiger is the primary target; no attempt is made to support 10.5+ as a
  minimum target. The 10.1 Puma build is an experimental compatibility build
  and may be less polished or slower.
- No tab reordering, torn-off tabs, or native Tiger full-screen mode.
- Pane drag rearranges panes within the current tab by swapping sessions;
  it does not move tabs between windows or reorder tabs.
- No inline images (sixel/iTerm2), no ligatures, no transparency/blur.
- The font is a single family; missing glyphs fall back to the system font.
- When the binary is launched directly from a remote SSH shell for testing,
  the WindowServer works but the desktop pasteboard service may not. Launch
  from Finder (double-click) for normal clipboard behavior.

## Credits

This project was made with **AI assistance**. The implementation, debugging,
and documentation were produced with **DeepSeek V4.1 Flash** running in the
[OpenCode](https://opencode.ai) coding agent, under human direction, design
feedback, testing, and review. The terminal core, AppKit UI, and Tiger/Puma
workarounds were iterated against real PowerPC Mac OS X 10.4.11 and 10.1
machines.

## Layout

```
src/AQTCore.h                 C data structures and public core API
src/AQTScreen.c               cell grid, scrollback ring, selection copy
src/AQTVT.c                   UTF-8 + CSI/OSC/DCS parser
src/AQTSession.h/.m           forkpty, reader thread, main-thread dispatch
src/AQTTerminalView.h/.m      custom renderer, input, mouse, selection, IME
src/AQTWindowController.h/.m  tabs, split trees, focus, theme application
src/AQTTabBarView.h/.m        Aqua tab strip
src/AQTNativeTabBar.h/.m      native Puma tab strip
src/AQTCompat.h/.m            10.1 compatibility helpers
src/AQTSplitView.h/.m         split divider styling and constraints
src/AQTTheme.h/.m             Light/Dark palettes and color resolution
src/AQTPreferencesController.h/.m  preferences panel
src/AQTAppDelegate.h/.m       menus, windows, demo sequence
src/main.m                    app startup, defaults, NSApplication run loop
Info.plist                    bundle metadata
build.sh                      unified Tiger/Puma build script
scripts/deploy-ppc.sh         modern-Mac SSH deploy/build/install script
tools/build-openssh.sh        fetch and rebuild bundled OpenSSH on the VMs
tools/openssh/                Puma/Tiger compatibility patches and licenses
tools/puma-sendkeys.c         Puma GUI synthetic-key test helper
vendor/openssh/{tiger,puma}/  prebuilt OpenSSH client binaries + licenses
tests/vt_test.c               standalone parser/screen tests
themes/Midnight Aqua.theme    sample custom theme
```

See [DEVELOPMENT.md](DEVELOPMENT.md) for architecture and porting notes.
