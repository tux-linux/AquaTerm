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
`TERM_PROGRAM=AquaTerm`, a UTF-8 locale if none is set, and prepends
`Contents/Resources/bin` to `PATH`. The child execs the requested shell as a
login shell (`-bash`), with two exceptions: `tcsh`/`csh` run as non-login
interactive shells (10.1's `/etc/csh.login` replaces `PATH`), and fish runs
with `--init-command` to re-prepend the bundled bin after fish config and
`fish_user_paths` (Tiger's `/opt/local/bin/ssh` otherwise outranks it). The
parent:

- sets the master fd non-blocking;
- creates a self-pipe for wakeups;
- runs a `select()` loop on a detached `NSThread`;
- reads at most 32 KiB at a time and forwards `NSData` to the main thread with
  `performSelectorOnMainThread:`;
- writes keyboard input directly to the non-blocking master fd under the write
  lock, queuing only the unsent remainder when the PTY buffer is full; the
  reader thread drains that queue through the wake pipe.

All screen mutation therefore happens on the main thread; no locks protect the
cell grid. A single `NSLock` protects the pending-write buffer and serializes
writes to the PTY master.

### Renderer

`AQTTerminalView` is a custom opaque `NSView`, not an `NSTextView`. At 30 Hz
the draw timer checks a `pendingDraw` flag and displays the accumulated dirty
region. `sessionDidUpdate:` never talks to the WindowServer; it marks only the
rows whose line is dirty plus the old/new cursor rows. Scrollback appends and
scroll-offset changes still require a full redraw. This avoids a
`setAcceptsMouseMovedEvents:` round trip for every PTY read, which was the main
source of CPU use during command output.

For 0.4 s after a key event, small dirty regions are drawn synchronously with
`displayIfNeeded` instead of waiting for the timer. Large redraws (a full-screen
TUI refresh or a scrollback append) stay on the 30 Hz path so a burst of output
does not cause one synchronous window flush per read. The key path also skips a
redundant full redraw when the view is already at the bottom. This keeps the
key-event queue from falling behind during fast typing on G4 hardware.

The scrollbar is updated only when its value or knob proportion changes, and
the caret blink timer invalidates only the cursor row. Previously both ran for
every output update and forced unnecessary scroller/window drawing.

`drawRect:` clips to the dirty rectangle, skips rows outside it, and walks each
visible row and:

1. batches adjacent cells with the same background color into one
   `NSRectFill`;
2. batches runs of narrow ASCII text with identical attributes into one
   `NSString drawAtPoint:withAttributes:` (on Puma, ASCII runs use
   `CGContextShowTextAtPoint` with character spacing equal to the cell width
   minus Quartz's unhinted Monaco advance, so glyphs land on the cell grid);
3. draws wide characters and box/block characters with custom geometry;
4. draws selection overlays and the caret;
5. draws the scrollback indicator.

`aqt_screen_mark_clean()` clears dirty flags after a frame. When
`aqt_screen_resize` reflows lines into a wider grid, newly exposed columns and
blank lines are explicitly initialized as default-background cells:
`calloc` zeroes are palette colour 0 (black), which otherwise paints vertical
black strips on resize/tab close.

Typing has a fast path: plain printable ASCII is written straight to the PTY
without invoking AppKit's text-input machinery. Composed input, dead keys, and
non-ASCII still go through `NSTextInput`, so IME works normally. This removes
most of the per-keystroke latency on G3/G4 hardware.

Pasting normalizes CR, LF, and CRLF to CR before writing to the PTY. Tiger's
pasteboard commonly supplies CR line endings; dropping them flattens a
multi-line paste into a single line.

The view owns keyboard handling (arrows, function keys, Ctrl combinations,
Option-as-Meta), mouse reporting (X10/SGR/urxvt encodings), drag selection,
scroll wheel, drag/drop, and the `NSTextInput` methods needed for IME.

When a terminal is part of a split, it draws a 14 px pane header with a grip
and the session title. The header is the drag handle for pane rearrangement.
A native graphite `NSScroller` is a subview on the right; the grid width
reserves its width, and the scroller's knob proportion tracks
`rows / scrollback line count`. Internally `scrollOffset` is 0 at the live
bottom, so the value written to `NSScroller` is `1 - scrollOffset/maxOffset`
and `scrollerChanged:` reverses that mapping. The knob sits at the bottom for
the live screen and at the top for the oldest scrollback.

`resetCursorRects` installs an I-beam over terminal content, an open hand over
the pane header, and an arrow over the scroller. `mouseEntered:` and
`mouseMoved:` set the cursor from the event point, and the 30 Hz draw timer
checks whether the pointer has left the window and restores the arrow. This
handles launch-time hover, the menu bar, and moving back in from outside.

Mouse reporting sends raw bytes for X10 encoding (not `%c`/`stringWithFormat`,
which would UTF-8-expand high coordinates) and SGR/urxvt strings for those
encodings. The view accepts the first mouse click and enables mouse-moved
events for button-drag/any-motion modes.

### Window, tabs, splits

`AQTWindowController` owns a tab bar and a container. Each `AQTTab` holds a
root view and the active pane. The tab bar hides itself when there is only one
tab; the container then occupies the full content area. On Puma the tab bar is
a native `NSTabView` that hosts the terminal pages, so it cannot be hidden:
with one tab its type switches to `NSNoTabsNoBorder` and it fills the content
view. The content view is an opaque view that draws the window background so
strips vacated by the tab view are erased cleanly when switching between the
single-tab and multi-tab layouts.

`AQTSession -isBusy` compares `tcgetpgrp(masterFD)` with the login shell's
process group (`getpgid(childPID)`). It is true only for a foreground
subprocess, not an idle shell. `AQTWindowController` polls every 0.6 s and
uses the native `[window setDocumentEdited:busy]` API, which draws Tiger's
darker document-edited dot inside the red close button.

The same poll refreshes tab/window titles through `AQTSession
-displayTitle`. For a busy session it reads the foreground command line,
caches the result per foreground pid, strips the directory from argv[0], and
truncates to 80 chars with `...`; otherwise it returns the shell/OSC title.
On Tiger/Linux it runs `/bin/ps -ww -p <fg-pgrp> -o command=`, while Puma
reads the argument block directly from `sysctl(KERN_PROCARGS)` to avoid
spawning `/bin/ps` on every 0.6 s tick. `sessionDidProduceOutput:` marks a
non-selected tab as having activity, and the tab bar draws a gray dot left of
its title until the tab is selected.

`windowShouldClose:` shows a window-attached sheet when the
`AQTConfirmWindowClose` default is on and at least one pane has a foreground
process (`hasBusyProcess`); a plain shell prompt closes without a prompt. The
`Terminate` button is first (right/default), `Cancel` second.
`closeTabWithConfirmation:` is shared by Cmd+W and the tab strip's X; it
shows a sheet when `AQTConfirmTabClose` is on and that tab has a foreground
process (`tabHasBusyProcess:`). `closeSplitPaneWithConfirmation:` handles
closing one pane inside a split view, using the same preference and `isBusy`
check. All sheets defer the actual close to the next run loop so the sheet is
fully dismissed before `-[NSWindow close]`, `closeTabIndex:`, or
`closeSplitPane:` runs. Automatic closes caused by a shell exiting set
`autoClosing` and bypass both sheets. Cmd+W in the Preferences window is
routed to `closePanel:` instead of the terminal.

`applicationShouldTerminate:` shows the same kind of sheet on the key window
and returns `NSTerminateLater`, replying with
`replyToApplicationShouldTerminate:` when the sheet ends. A `quitting` flag
prevents a second prompt while the app is already terminating.

Splitting is orientation-aware. If the active pane is already in a split with
the same orientation, the new pane is added to that split and
`equalizeSplitView:` makes every pane equal (2, 3, 4, … equal columns/rows).
If the orientation differs, the active pane is wrapped in a new nested split
with two equal panes. Closing a pane in a split with more than two panes
removes it and re-equalizes the remaining panes; closing one of two panes
promotes the sibling. Closing the last pane closes the tab; a shell that exits
closes its pane/tab through `terminalViewDidExit:`.

Pane rearrangement is a session swap: dragging a pane header onto another
pane in the same tab swaps the two `AQTSession` objects between the
`AQTTerminalView`s (`takeSession:`), resizes each PTY to its new view, and
updates the tab title/focus. Because `takeSession:` clears the old session's
delegate, the two delegates are reinstalled after both calls; otherwise the
drag-source pane parses output without drawing until focus changes. This
avoids reparenting the view tree and keeps nested layouts intact. A blue 2 px
border highlights the drop target.

The tab bar is a custom `NSView`. It uses the real Tiger metal texture via
`HIThemeDrawBackground` with `kThemeBackgroundMetal`, then draws rounded Aqua
tabs, a grayer 8 px bottom fade on inactive tabs, close buttons, and a `+`
button. It uses `NSTrackingRect` instead of `NSTrackingArea` (10.5+). The
window itself uses the standard gray Aqua title bar.

### Themes

`AQTTheme` builds Light and Dark palettes once and caches them. Cells store
either a palette index, `AQT_RGB(r,g,b)`, or `AQT_COLOR_DEFAULT`; the view
resolves them lazily. Selection colors, cursor color, and reverse video are
handled at draw time. If a cell's effective background has too little contrast
with the theme's cursor color (for example a dark TUI painting explicit cell
backgrounds under the Light theme), the cursor falls back to the cell's
foreground color or an opposite-luminance color, and the block-cursor glyph is
drawn in the cell background color.

Custom themes live in `~/Library/Application Support/AquaTerm/Themes/*.theme`.
`+themeNames` scans the folder; `-initWithName:` starts from Light (or Dark if
the name contains "dark") and applies `background`, `foreground`, `cursor`,
`selection`, `selectionForeground`, and `color0`–`color15` overrides. Colors
accept `#rgb`, `#rrggbb`, or `r,g,b` (0–255). The Theme menu is built from
`+themeNames` at launch, and the Preferences popup reloads the list each time
it is shown. A `README.txt` is written into the folder on first access.

The Preferences font popup enumerates installed font families and keeps the
fixed-pitch ones, using the fixed-pitch trait plus an advance-width comparison
for families such as Monaco and Courier that do not set the trait. Symbolic
and dingbat fonts are excluded. Font and theme changes apply live; the Apply
button also closes the window.

The tab strip is a custom `NSView`. The metal background comes from
`HIThemeDrawBackground` with `kThemeBackgroundMetal`; inactive tabs use a
grayer 8 px bottom fade so they dissolve into the metal. The window itself
uses the standard Aqua title bar.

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
- The authentic brushed-metal texture is available through Carbon's
  `HIThemeDrawBackground` with `kThemeBackgroundMetal`; link `-framework
  Carbon`. This is more accurate than a hand-drawn pattern.
- `NSRectFill()` uses the copy compositing operation, so an `NSColor` with
  alpha will punch a transparent hole rather than blend. Use
  `NSRectFillUsingOperation(rect, NSCompositeSourceOver)` for translucent
  header/highlight fills.
- gcc 4.0 warns about non-ASCII characters in CFString literals. Use octal
  escapes or `%C` formatting for characters such as the ellipsis.
- `NSUInteger`/`CGFloat` in source will compile on modern SDKs but fail on
  Tiger; keep the source 10.4-clean.

## Build

`build.sh` takes the target OS version. With no argument it builds Tiger:
`./build.sh` and `./build.sh 10.4` are the Tiger build; `./build.sh 10.1`
builds the Puma compatibility target with `AQT_PUMA` enabled.

The Tiger build compiles every `.m` and `.c` file directly with gcc:

```sh
gcc -O2 -g -Wall -Wno-unused-parameter -fno-strict-aliasing \
    -Isrc -isysroot /Developer/SDKs/MacOSX10.4u.sdk \
    -mmacosx-version-min=10.4 \
    -framework Cocoa -framework Carbon \
    -o build/AquaTerm.app/Contents/MacOS/AquaTerm ...
```

The 10.1 build runs on a 10.1 system with its system compiler and does not
use the 10.4 SDK. It is expected to be less polished and slower than the
Tiger build.

It writes `Info.plist` and `PkgInfo` into the bundle. The resulting app is a
normal double-clickable `.app`. For Puma, `build.sh` rewrites the minimum
system version in the copied plist to `10.1`; for Tiger it remains `10.4`.

The pure C core (`AQTScreen.c` + `AQTVT.c`) also compiles on the development
Mac with its host compiler, so parser/screen bugs can be reproduced without a
PowerPC VM. The AppKit app itself still has to be built on the target OS
(the 10.1/10.4 toolchains are not available on modern macOS).

### Deploying from a modern Mac

`scripts/deploy-ppc.sh` pushes the current source tree to a Puma or Tiger
host, builds there, and installs `~/Applications/AquaTerm.app` (modeled on
AquaTeX's deploy script):

```sh
AQT_SSH_PASS=password sh scripts/deploy-ppc.sh nicolas@192.168.64.2  # Puma
AQT_SSH_PASS=password sh scripts/deploy-ppc.sh nicolas@192.168.1.32  # Tiger
```

The target needs no git, only its stock developer tools. `sshpass` is needed
on the modern Mac only when `AQT_SSH_PASS` is used. The script opens one
legacy-algorithm SSH ControlMaster (or reuses one via `AQT_SSH_SOCKET`),
checks that the target's `vendor/openssh/{puma,tiger}/bin/ssh` exists locally,
packs a clean `ustar` source archive, uploads it over SSH with a byte-count
check, replaces `~/Development/AquaTerm` on the target with the uploaded
snapshot, detects the target OS from `uname -r`, runs `./build.sh 10.1` or
`./build.sh 10.4`, and copies the built app to `~/Applications/AquaTerm.app`.
Build output is saved on the target as `/tmp/aquaterm-build.log`.

If the local OpenSSH bundle is missing, the script exits with the matching
`tools/build-openssh.sh --target ...` command instead of deploying an app
without bundled OpenSSH. Other environment overrides are `AQT_DEPLOY_HOST`
(default host when no argument is given), `AQT_SSH_OPTS`, `AQT_REMOTE_SRC`
(default `~/Development/AquaTerm`), and `AQT_REMOTE_APP_DIR` (default
`~/Applications`).

## Bundled OpenSSH

`AquaTerm.app` ships pinned current OpenSSH client binaries (`10.6p2`) for
each target. At session start `AQTSession` prepends
`Contents/Resources/bin` to the child
shell's existing `PATH` (only when `Contents/Resources/bin/ssh` is
executable), so `ssh`/`scp`/`sftp`/`ssh-keygen`/`ssh-agent`/`ssh-add`/
`ssh-keyscan`/`ssh-copy-id` resolve to the bundled versions. `ssh-copy-id` is
OpenSSH's `contrib/ssh-copy-id` shell script rather than a compiled binary.
The Puma bundle also includes a minimal `mktemp` helper because 10.1 has no
`mktemp(1)` and `ssh-copy-id` needs `mktemp -d`. `tcsh`/`csh` are started as
non-login interactive shells because 10.1's `/etc/csh.login` replaces `PATH`;
they still read `/etc/csh.cshrc` and `~/.tcshrc`. `fish` is started with
`--init-command` to prepend the bundled directory again after fish processes
its config and `fish_user_paths`, so `/opt/local/bin` or `/usr/bin` cannot
outrank the bundled clients. The binaries are statically linked against
crypto and zlib and depend only on `/usr/lib/libSystem.B.dylib` on Tiger (and
the equivalent system library on Puma).

They live in `vendor/openssh/{tiger,puma}/bin`, with license files (`LICENSE*`)
and a `VERSION` note alongside. `build.sh` copies the selected target's
binaries into `Contents/Resources/bin` and its licenses into
`Contents/Resources/openssh/`.

To rebuild them, run `tools/build-openssh.sh` on a modern Mac with SSH access
to the two PowerPC build VMs. It fetches and caches the source tarballs on the
host, builds on each VM, and downloads the stripped binaries into `vendor/`:

```sh
tools/build-openssh.sh                 # pinned release, both targets
tools/build-openssh.sh --target tiger  # only Tiger (10.4)
tools/build-openssh.sh --target puma   # only Puma (10.1)
tools/build-openssh.sh --latest        # opt-in: newest upstream release
tools/build-openssh.sh --version 10.6p2
```

The default is the pinned, known-working OpenSSH `10.6p2` (with its SHA-256
checked). `--latest` is deliberately opt-in because a newer upstream release
may not build on 10.1/10.4; use it to test new releases, not as the default.
`--jobs N` controls parallel make. Hosts and SSH options can be overridden
with `AQT_TIGER_HOST`, `AQT_PUMA_HOST`, `AQT_TIGER_SSH_OPTS`,
`AQT_PUMA_SSH_OPTS` (or `AQT_SSH_OPTS`), e.g.
`AQT_TIGER_SSH_OPTS="-S /tmp/tiger.sock" tools/build-openssh.sh`.

Target specifics:

- **Tiger (10.4):** uses the static OpenSSL 3.x, zlib,
  `libMacportsLegacySupport.a` and `libgcc.a` installed under `/opt/local`.
  `tools/openssh/tiger-compat.h` is force-included for missing 10.4/SDK
  declarations (`openat`, `clock_gettime`, `getline`, `strndup`, etc.). The
  crypto/channel link lines keep those support archives after `-lcrypto -lz`.
  The build is configured with `--sysconfdir=/etc`, so the existing
  `/etc/ssh_config` (and `/etc/ssh_config.d` if configured there) is honored.
- **Puma (10.1):** uses the PowerPC GCC 3.3.6 compiler from
  `~/Development/aqx/toolchain` (with 10.1's system `ar`/`ranlib`). Because
  10.1's OpenSSL 0.9.6b is too old, the script builds static LibreSSL 4.4.1
  `libcrypto` and zlib 1.3.1 there. Puma compatibility patches are applied
  from `tools/openssh/puma/`: `OSByteOrder.h` (big-endian byte order macros),
  `patch-libressl.sh` (header/type shims, internal `getnameinfo`/
  `inet_pton`/`inet_ntop` and 64-bit `strtoq` fallbacks, `/dev/urandom`
  entropy, no `pthread_atfork`), and `puma-compat.h` (`socklen_t`, system
  `CIRCLEQ`/`ctype` declarations, `_NSIG` for OpenSSH). OpenSSH's configure
  probes are pointed at the explicit static archives because 10.1's `ld`
  does not support `-search_paths_first` and would otherwise pick the old
  system `libcrypto`/`libz` dylibs. The generated libcrux ML-KEM/ML-DSA code
  is compiled at `-O1` because GCC 3.3.6 miscompiles ML-KEM decapsulation at
  `-O2` on PowerPC. The Puma VM is single-CPU and often emulated, so LibreSSL
  is compiled at `-O1`; a full build takes a while. 10.1 lacks
  `clock_gettime()`, and OpenSSH's `gettimeofday()` monotime fallback becomes
  negative when the VM clock is set before 1970; since 0.0 is used as an unset
  channel deadline, every SSH session passed a huge timeout to `select()`,
  which returns `EINVAL` and makes ssh exit with `poll: Invalid argument`.
  `tools/openssh/puma/puma-monotime.h` switches that fallback to
  `mach_absolute_time()`, and `patch-monotime.awk` applies it to `misc.c`.
  10.1's zsh-based `/bin/sh` also rejects autoconf's `if (exec 3>&2)`; the
  LibreSSL/OpenSSH configure scripts are patched to `if (: 3>&2)`. Old Puma curl cannot do
  modern HTTPS, which is why the host downloads and uploads tarballs. The
  Puma build is also configured with `--sysconfdir=/etc` to use
  `/etc/ssh_config`.

License texts copied next to each target's binaries come from the OpenSSH
release (`LICENSE`), plus `tools/openssh/licenses/LICENSE.openssl` (Tiger),
`LICENSE.libressl` (Puma), and `LICENSE.zlib` (both). Keep these in sync if
the pinned dependency versions change.

## Testing

- Core tests:

  ```sh
  gcc -O2 -Isrc tests/vt_test.c src/AQTScreen.c src/AQTVT.c -o /tmp/vt_test
  /tmp/vt_test
  ```

- Bundled OpenSSH Puma compatibility patches (monotime / pre-1970 clock bug):

  ```sh
  sh tests/openssh_puma_test.sh
  ```

- Manual GUI smoke test on Tiger:
  - `--demo` creates tabs, a vertical split, and a horizontal split.
  - `--demo -AQTDemoTab 1` shows 256-color and truecolor output.
  - `--demo -AQTThemeName Dark` checks the dark palette.
  - Cmd+T / Cmd+D / Cmd+Shift+D / Cmd+W / Cmd+Shift+] / Cmd+1 smoke-test the
    tab and pane actions.
  - Cmd+, opens Preferences; changing font size/weight/line spacing should
    reflow every open terminal immediately.
  - With one tab the tab strip is hidden; Cmd+T shows it, and `exit` in the
    new shell closes the tab again.
  - Drag a split divider to resize. Drag a pane header onto the other pane to
    swap their sessions. After several swaps, type in each pane (especially
    the drag-source pane); every keystroke must echo immediately.
  - Cmd+D twice gives three equal columns; Cmd+D again gives four equal
    columns. Cmd+W in a 3+-pane split re-equalizes the remaining panes.
  - Run `jot 50000` in one pane: the app must stay responsive, repaint the
    incoming lines, and return to a low idle CPU after the command. Type and
    move the cursor in `nvim`; only dirty rows and the cursor row should
    repaint, with no full-window background flash.
  - Run `jot 100`, then press Shift+PageUp. The content moves toward older
    lines and the scrollbar knob moves toward the top. Shift+PageDown returns
    toward the live bottom and the knob returns to the bottom.
  - In `nvim` or `vim` with `:set mouse=a`, click to position the cursor,
    select with the mouse, and scroll. Check `:set mouse?` reports `mouse=a`.
    On the nvim 0.12 build tested here, `nvim -u file` resets `mouse` during
    startup; a normal `init.vim` with `set mouse=a` keeps it enabled. A quick
    raw terminal test is:
    `printf '\033[?1002h\033[?1006h'; cat -v` and click; it should print
    `^[[<0;x;yM` / `^[[<0;x;ym`.
  - Add `~/Library/Application Support/AquaTerm/Themes/Test.theme`, restart,
    and confirm it appears under View → Theme and in Preferences.
  - With the shell at a prompt, the close button has no dot; run `sleep 20`
    and the native document-edited dot appears. Press Cmd+W or Cmd+Q while it
    runs and confirm the attached sheet shows Cancel (left) and Terminate
    (right, default). Cancel keeps the window/app running; Terminate closes
    the window or quits the app.
  - With a plain shell prompt, Cmd+W closes the last tab/window immediately;
    it shows the window-close sheet only when a foreground process is running
    and `AQTConfirmWindowClose` is on. Cmd+W on a tab with other tabs likewise
    closes immediately at a prompt, and shows the tab-close sheet only when
    that tab has a foreground process and `AQTConfirmTabClose` is on. Split
    the pane, run `sleep 20` in one side, and press Cmd+W: the split-pane sheet
    must appear; Cancel keeps it open. Clicking the red close button and
    choosing Terminate must close the window.
  - Cmd+Option+Left/Right moves focus across split panes. Shift+Left/Right
    selects the previous/next tab.
  - Run `vim file.txt`: the selected tab and window title show `vim
    file.txt`; switch to another tab and let a command produce output; a gray
    activity dot appears left of that tab's title.
  - Cmd+W in Preferences closes only the Preferences window; the terminal
    window stays.

Note: when the app is launched directly from an SSH shell rather than Finder,
the WindowServer is reachable but the desktop pasteboard service may not be.
Copy/paste code is still exercised; test clipboard behavior from a normal
Finder launch.

### Debugging playbook

These shortcuts saved the most time while debugging the Puma port:

- **Reproduce core bugs headless first.** Add a tiny failing case to
  `tests/vt_test.c` instead of chasing a GUI symptom. The resize bug in
  `aqt_screen_resize` and the uninitialized-column bug were both pinned down
  by feeding a known screen, resizing, and checking visible rows and newly
  exposed cells directly. Run the test locally before touching a VM:
  `gcc -O2 -Isrc tests/vt_test.c src/AQTScreen.c src/AQTVT.c -o /tmp/vt_test &&
  /tmp/vt_test`.
- **Use deterministic commands for GUI before/after checks.** Prefer
  `clear; echo TAG`, `clear; repeat 5 ls -lg /usr/bin`, and
  `clear; repeat 3 echo 0123456789...` (long line) over random shells. They
  make stale output, wrapping, cursor alignment, and missing pixel columns
  easy to spot in a screenshot. For tab lifecycle checks: run a command,
  `Cmd+T`, run a second tagged command, `Cmd+W`, then screenshot the restored
  single-tab layout.
- **Never stop at "process is running".** Always read the app's stderr log
  (`/tmp/aquaterm.log` on the 10.1 test guest). A missing selector or
  exception can be logged and swallowed by the timer while the process stays
  alive: we hit this with `-[AQTTerminalView getRectsBeingDrawn:count:]`, which
  does not exist in the 10.1 AppKit. Older guests may also log unrelated `pbs`
  / `RulebookServer` warnings; selector exceptions and crashes are the ones
  that matter.
- **Keep temporary instrumentation simple and remove it.** On Puma prefer
  plain `NSLog` with ivars/frames (`bounds`, `dirty`, `cols`, `rows`) and
  guard it with `getenv(...)`. `CGContextGetClipBoundingBox` and
  `NSRectFromCGRect` are not available in the 10.1 SDK and
  `getRectsBeingDrawn:count:` throws at runtime. Before committing, `grep`
  for debug environment variables (e.g. `AQT_DEBUG_DRAW`,
  `AQT_DEBUG_FULLFILL`) and remove them; don't leave a `needsFullRedraw`
  experiment in the release path.
- **Measure idle CPU with a delta, not a snapshot.** `ps -o %cpu` is averaged
  over the process lifetime. Record `ps -p PID -o pid,time` before and after
  ~10 seconds of idle; e.g. `0:07.61 -> 0:07.64` is about 0.3% CPU, near idle.
  This exposed the old Puma per-tick `/bin/ps` title lookup.
- **For pixel/repaint bugs, check the actual screenshot pixels.** A black
  strip can be only a few pixels wide (we saw a 21 px / 3-cell strip on the
  right edge after tab close). Inspect the PNG, and if needed decode it with
  Python's stdlib `struct` + `zlib` to scan rows/columns for pure-black runs
  in the terminal content area; don't rely only on the window looking mostly
  white at a glance.
- **Verify the fix against the same sequence, not just a fresh launch.**
  Relaunching hides stale-frame bugs; rerun the exact tab/close or resize
  sequence, wait for the app to settle, and capture a new screenshot.

### Puma 10.1 compatibility notes

- Prefer direct drawing/invalidation over trying to make 10.4 AppKit calls
  behave. On Puma, a terminal view that grew while detached from the window
  was not reliably repainted on reattach; `AQTWindowController` explicitly
  calls `setNeedsDisplay:YES` + `displayIfNeeded` on the active root view and
  window after showing/closing a tab. Delayed selector workarounds were not
  needed in the final code and were removed.
- Newly exposed cells after resize were the real source of black vertical
  strips: `calloc` zeroes fill fields with 0, which is palette colour 0
  (black), not the default background. `AQTScreen` now initializes exposed
  columns and blank lines with `fg = bg = AQT_COLOR_DEFAULT`; keep that
  invariant when changing line allocation/resize.
- Puma's Quartz Mono advance (`6.6pt` at 11pt Monaco) does not match AppKit's
  rounded cell width (`7pt`). Puma ASCII text is drawn with
  `CGContextShowTextAtPoint` and `CGContextSetCharacterSpacing(cg, cellW -
  advance)` (measured once per font) so glyphs land on the grid. Non-ASCII,
  wide, box/block, selection, and caret paths still use the existing AppKit
  drawing.
- Puma title updates read `KERN_PROCARGS` directly instead of spawning
  `/bin/ps` every 0.6 s. The buffer contains possible junk/NULs before the
  executable path; scan for the argument block, skip environment entries
  (containing `=`), and fall back to the shell/OSC title when the lookup
  fails.
- On Puma `NSTabView` cannot be hidden. With one tab its type is
  `NSNoTabsNoBorder` and it fills the content view; switch back for multiple
  tabs. Newly exposed columns and the reattached page both need the resize +
  display handling above.
- Puma's `CGContextShowTextAtPoint` fast path must reset the CG text matrix
  with `CGContextSetTextMatrix` before **every** ASCII run. It advances the
  matrix, so without the reset consecutive one-cell runs (for example colored
  TUI spans in opencode) drift across the row and look mangled. Also invalidate
  the cached CG font/color after custom box-character fills.
- Switching the terminal to or from the alternate screen must mark all rows of
  the new screen dirty (`vt_set_alt`). The renderer only repaints dirty rows;
  otherwise leaving a full-screen TUI (opencode, fish's temporary probe) leaves
  stale alternate-screen pixels over the restored shell. `CSI ? u` is a Kitty
  keyboard-protocol query and must not be treated as cursor restore (`CSI u`).
- Private `CSI ? Pm s` / `CSI ? Pm r` save and restore DEC private modes (the
  Homebrew progress spinner uses `?7s`/`?7l` around its no-wrap progress line,
  then `?7h`/`?7r`), not the cursor or scroll region. Treating `CSI ?7r` as
  `CSI r` set a scroll region starting at row 7 and homed the cursor, so brew
  output overwrote earlier shell lines. Private `s`/`r` now only save/restore
  autowrap; `CSI s`/`CSI r` still handle cursor and scroll margins.
- Sequence numbers must stay strictly increasing across the line ring,
  including blank rows exposed by growing the screen in `aqt_screen_resize`;
  collision/out-of-order seq values can make selection seq lookup return an
  invalid range. `aqt_screen_copy_selection` also sizes its UTF-16 buffer for
  up to two units per cell (surrogate pairs) plus newlines, not one unit per
  cell. ASan fuzzing the parser/resize/selection paths caught the old overflow.
- Only plain `CSI ... m` is SGR. Fish sends `CSI > 4;1 m` to enable xterm
  modifyOtherKeys; treating it as SGR left fish prompts bold+underlined. On
  Puma that forced the slow AppKit attributed-text fallback on every cursor
  blink, making the app appear hung after the next command. Other private
  final bytes that collide with standard handlers must likewise be ignored or
  handled as private sequences.

### Puma GUI testing over SSH

The Puma (10.1) guest has no `screencapture` or accessibility scripting, and
`TIOCSTI` injection into the app's pty returns `EPERM`. Two small things make
remote GUI checks possible:

- `tools/puma-sendkeys.c` posts US-keyboard events with Carbon
  `CGPostKeyboardEvent` after bringing the app to the front with
  `SetFrontProcess`. Compile it on the Puma guest:

  ```sh
  cc -Wall -o puma-sendkeys tools/puma-sendkeys.c \
      -framework Carbon -framework ApplicationServices
  ```

  Usage:
  `./puma-sendkeys <pid> [-a] '<text>'`. `-a` appends Return, so
  `./puma-sendkeys 2395 -a 'l'` types a shell command and runs it. Chords cover
  the GUI shortcuts, e.g. `./puma-sendkeys 2395 '{cmd+t}'`,
  `'{cmd+w}'`, `'{cmd+shift+d}'`, `'{cmd+1}'`, `'{cmd+shift+3}'`. It supports
  ASCII letters, digits, and US punctuation; special keys such as `{enter}`,
  `{tab}`, `{esc}`, `{up}`, `{down}`, `{left}`, `{right}`, `{space}`,
  `{delete}`, `{home}`, `{end}`, `{pageup}`, `{pagedown}` are available.

- Screenshots: a synthetic `{cmd+shift+3}` makes Puma's system-wide shortcut
  write `~/Desktop/Picture N.tiff` (edge-to-edge capture, may take a few
  seconds to finish writing; check that the size is non-zero). Copy it to a
  space-free filename on the guest before `scp`:

  ```sh
  cp "$HOME/Desktop/Picture 1.tiff" ~/shot.tiff
  ```

  Then fetch `shot.tiff` and convert locally with
  `sips -s format png shot.tiff --out shot.png`.

Launch the app detached from SSH with its output redirected (Puma's shell is
`tcsh`, so use `>&`, not `2>&1`). Puma's `ps` lacks `-ef`; use
`ps axww | grep AquaTerm` to find the pid, and `kill -9` when finished.

Puma's old `scp` does not truncate an existing destination file: copying over
a longer file leaves its old tail appended and breaks the next build. Always
`rm -f` the target on the guest before `scp`, and compare `wc -c` on both
sides afterwards. `scripts/deploy-ppc.sh` avoids `scp` by streaming the source
tarball over SSH with `cat >`, verifying the byte count, and removing remote
temp tarballs after extraction.

**SSH/build loop used on Puma.** The 10.1 guest runs OpenSSH 2.9p2, so keep
the legacy negotiation options and a persistent master socket for repeated
commands (the logic used by `scripts/deploy-ppc.sh`):

```sh
sshpass -p "$PW" ssh -M -S /tmp/puma.sock -o ControlPersist=3600 \
  -o KexAlgorithms=diffie-hellman-group-exchange-sha1,diffie-hellman-group1-sha1 \
  -o HostKeyAlgorithms=ssh-rsa -o Ciphers=aes128-cbc \
  -o StrictHostKeyChecking=no -f -N user@host
```

If commands hang, kill stale local `ssh`/master processes, remove the socket,
and recreate the master; don't leave old background SSH commands running.
Compile on the guest with `cd ~/Development/AquaTerm && ./build.sh 10.1` (it
uses Puma's system `cc` and needs no SDK), or from a modern Mac with
`scripts/deploy-ppc.sh`. Launch the app detached with its log redirected
(`tcsh`, so use `>&`, not `2>&1`):

```sh
ssh ... 'cd ~/Development/AquaTerm && ./build/AquaTerm.app/Contents/MacOS/AquaTerm >& /tmp/aquaterm.log'
```

Find the pid with `ps axww | grep "MacOS/AquaTerm" | grep -v grep` (Puma `ps`
lacks `-ef`). Puma's `sendkeys` needs the app to be frontmost and a short
settle delay before/after commands; `{cmd+shift+3}` can take several seconds
to finish writing `~/Desktop/Picture N.tiff`. Wait ~7 s and check the file is
non-empty before copying it to a space-free name and fetching it.

**Cleanup and old-tool gotchas on 10.1.** Puma's `find` has no `-maxdepth`, so
delete screenshots with
`find ~/Desktop -name "Picture *.tiff" -exec rm -f {} \;` rather than trying
to nest escaped globs through `tcsh` and `ssh` quotes (backslashes before
spaces get eaten). Avoid a failing `kill` of a nonexistent pid in a tcsh
one-liner; it can stop the rest of the command line — wrap cleanup in
`sh -c` or kill only the live pids. When tarring from the modern Mac, use
`COPYFILE_DISABLE=1 COPY_EXTENDED_ATTRIBUTES_DISABLE=1 tar --format ustar -czf ...`
(as `scripts/deploy-ppc.sh` does) to avoid `._*` AppleDouble files and
`PaxHeader` directories; remove the remote tarball after extracting it.
Clean up test PIDs, temp logs, and `Picture *.tiff` files after validation.

**Other PowerPC 10.1 host (G3 iMac).** The G3 test machine has no developer
tools (`gcc`/`make` missing), so it can run the Puma-built PPC app but cannot
build it. In our session `tools/puma-sendkeys.c` returned success but
synthetic key events did not reach Terminal or AquaTerm and no screenshot was
produced; treat automated GUI input as validated on the Puma VM only unless
retested on that host. For copy-only deployment, make a clean tar with
`COPYFILE_DISABLE=1` and install `AquaTerm.app` under `/Applications`.

## Release checklist

1. Update `Info.plist` (`CFBundleVersion` and `CFBundleShortVersionString`),
   refresh README/release notes if needed, run the C tests, and commit with
   the project's author/committer convention.
2. Build both targets on their real OSes: `./build.sh 10.4` on Tiger
   (PowerBook G4, 10.4.11, gcc 4.0.1 + `MacOSX10.4u.sdk`) and
   `./build.sh 10.1` on Puma (or run `scripts/deploy-ppc.sh` against each
   host). Kill a running old copy first if it holds `build/AquaTerm.app`.
   Confirm the packaged plist has the new version and `LSMinimumSystemVersion`
   `10.4` (Tiger) or `10.1` (Puma).
3. Stage each `AquaTerm.app` at the zip root and package with executable
   permissions preserved, e.g.
   `(cd staging/tiger && zip -qrX ../AquaTerm-X.Y-tiger-ppc.zip AquaTerm.app)`.
   Keep only the `.app` contents (no `.DS_Store`, `__MACOSX`, or `._*`).
   Verify with `zipinfo -l` (binary is `-rwxr-xr-x`), `shasum -a 256`, and
   `unzip -p ... AquaTerm.app/Contents/Info.plist | grep -E '<string>(X\.Y|10\.)'`.
4. Create an annotated tag on the release commit:
   `git tag -a vX.Y -m "AquaTerm X.Y"`, then push both `master` and the tag.
5. Publish with `gh release create vX.Y --repo tux-linux/AquaTerm --verify-tag
   --title "AquaTerm X.Y" --notes-file notes.md
   AquaTerm-X.Y-tiger-ppc.zip AquaTerm-X.Y-puma-ppc.zip`. Include both
   SHA-256 sums and the `compare/vPREV...vX.Y` link in the notes. The asset
   names omit the leading `v` from the tag (`AquaTerm-1.3-tiger-ppc.zip` for
   tag `v1.3`).
6. Verify the published release: `gh release list`, `gh release view vX.Y
   --json ...`, re-download the assets with `gh release download`, and check
   the checksums/plists. A non-draft, non-prerelease release becomes Latest.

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
| `scripts/deploy-ppc.sh` | modern-Mac SSH deploy/build/install to Puma/Tiger |
| `tools/build-openssh.sh` | fetch and build bundled OpenSSH on the PowerPC VMs |
