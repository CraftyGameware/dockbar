# dockbar

A Windows-style taskbar for macOS, written entirely in Swift. It runs in the
background, replaces the Dock, and changes what the yellow window button does.

![dockbar](docs/screenshot.png)

**Status:** beta. It was built and tested on one Apple Silicon Mac running a macOS 27
beta. It relies on Accessibility and window-server behavior that Apple can change, so
expect to adjust things after OS updates. Intel Macs and older macOS versions are
untested.

## What it does

**Windows**

- The **yellow button hides one window** with a scale-and-fade animation into the app's
  icon on the bar (no genie effect). The app's other windows stay where they are.
- **Option-click** the yellow button for the normal macOS minimize.
- Red and green buttons are untouched.

**The bar**

- A bar locked to the bottom of **every display**. Each bar reserves its space, so
  windows stop above it. Kept apps are shared between bars.
- **First button** (menu button): an Apple-menu style menu with About This Mac, System
  Settings, an Applications submenu with icons, Force Quit, Sleep, Restart, Shut Down,
  Lock Screen and Log Out. Its text label, size and color are configurable.
- **Second button** (Finder folder): lights up only while Finder has a window,
  including a minimized one. It can't be removed.
- One icon per app, with an indicator for running apps (brighter for the frontmost):
  a border, dots or tabs, in a color you choose. Apps whose windows are all hidden can
  be ghosted.
- **Click** an app to focus it. With one window, clicking the front window hides it and
  clicking again restores it. With several windows you get a menu of them.
- **Right-click** an app for Quit (hold Option for Force Quit) and Keep in / Remove
  from Dockbar.
- **Drag** an app from Finder onto the bar to keep it: the other icons slide aside to
  make room. Drag a kept icon along the bar to reorder it (it follows the cursor and
  the others slide out of the way), or drag it off the bar to remove it.
- A clock on the right with weekday, date and time options, plus a **light/dark mode
  toggle** at the far right (sun in light mode, crescent moon in dark mode).
- **Right-click an empty part of the bar** for Dockbar Settings, which has tabs for the
  clock, appearance (automatic gray, or Liquid Glass matching the menu bar on macOS 26
  and later, with clear and tint options, or a custom color), icons, and running-app
  indicators.

**Desktop Trash**

A Trash icon on the desktop that behaves like any desktop icon: single-click selects it
with a Finder-style highlight, double-click opens the Trash, drag it to place it, drop
files on it to trash them. It shows empty and full icons. Right-click for Open or Empty
Trash, which asks for confirmation first like Finder does. It appears on the main
display only.

## Install

Pick one. All three end with the same two steps: start dockbar, then grant permissions.

### 1. Homebrew

    brew tap CraftyGameware/dockbar
    brew install dockbar

This builds from source on your Mac. It needs Xcode or the command line tools
(`xcode-select --install`).

### 2. Build it yourself

You need macOS 14 or later and Xcode or the command line tools from Xcode 26 or newer
(the Liquid Glass code needs the macOS 26 SDK; on older systems the bar falls back to a
plain blurred background).

    git clone https://github.com/CraftyGameware/dockbar.git
    cd dockbar
    make install        # builds, signs ad hoc, copies to ~/bin/dockbar

### 3. Download a build

Get `dockbar-<version>.zip` from the
[Releases page](https://github.com/CraftyGameware/dockbar/releases) (a universal
Apple Silicon + Intel build; the Intel half is untested), unzip it, and run:

    cd ~/Downloads/dockbar-*      # wherever you unzipped it
    ./install.sh

The script copies dockbar to `~/bin` and removes the quarantine flag that macOS puts on
downloads. If you run the binary directly instead, macOS will block it as from an
unidentified developer; allow it with **System Settings > Privacy & Security > Open
Anyway**. The build is ad-hoc signed and not notarized by Apple.

### Start it

    dockbar install --hide-dock     # (use ~/bin/dockbar if it isn't on your PATH)

This starts dockbar now and at every login. `--hide-dock` saves your Dock settings,
then turns auto-hide on with a 1000 second reveal delay so the real Dock never shows.
Leave the flag off to keep the Dock visible. To undo everything: `dockbar uninstall`.

## Permissions

Add the `dockbar` binary to both lists in System Settings > Privacy & Security (click +,
press Cmd+Shift+G, and type the folder it lives in, for example `~/bin`):

- **Accessibility** (called "Device Control and Data Access" on macOS 27 betas).
  Required. dockbar uses it to detect clicks on the yellow button, move windows, and
  tell which windows exist.
- **Screen & System Audio Recording.** Only for the hide animation, which takes a
  snapshot of the window being hidden. Without it, windows still hide, just without the
  animation. dockbar never saves or sends screen content anywhere.

The Trash's empty/full state also needs permission to control Finder (macOS asks the
first time) or Full Disk Access; without either it stays on the empty icon. The
light/dark toggle asks for permission to control System Events the first time you use it.

Then restart it once so it picks up the permissions:

    launchctl kickstart -k gui/$(id -u)/dev.dockbar.agent

**Updating:** every new build changes the binary's signature, so macOS forgets these
permissions. After an update, remove the old `dockbar` entries with the minus button,
add them again, and restart as above.

## Commands

    dockbar run        [--duration 0.22] [--no-animation] [--no-taskbar] [--no-reserve]
    dockbar install    [--hide-dock] [same options]
    dockbar uninstall  # stops it, removes the LaunchAgent, restores your Dock settings
    dockbar version

Log: `/tmp/dockbar.log`. LaunchAgent label: `dev.dockbar.agent`.

## If the mouse stops responding

If dockbar's input hook gets stuck (for example after its permission is removed while it
runs), open Terminal with Spotlight (Cmd+Space) and run:

    launchctl bootout gui/$(id -u)/dev.dockbar.agent
    pkill -x dockbar
    dockbar uninstall

## Where things are stored

`~/Library/Application Support/dockbar/`:

- `pinned.json`: kept apps (seeded from your Dock the first time)
- `settings.json`: everything in Dockbar Settings
- `trash-position.json`: where you put the desktop Trash
- `parked.json`: windows currently hidden (see below), so they can always be restored
- Dock backup files from `install --hide-dock`

## How it works

- A `CGEventTap` watches mouse clicks, and mouse movement while you drag an icon. A
  click on a yellow button is swallowed and handled instead.
- macOS can only hide a whole app, or minimize a window with its own genie effect, so a
  hidden window is **parked**: moved through Accessibility to the bottom-right corner of
  the main display, with about 1 pt left on screen behind the bar. Quitting dockbar (or
  SIGTERM) restores every parked window, and stray ones are restored at startup.
- The animation takes a ScreenCaptureKit snapshot of the window and animates it in a
  borderless overlay with Core Animation.
- The bars and the desktop Trash are borderless panels. Space is reserved by trimming
  the height of windows that dip into a bar, about once a second.

## Known limits

- Hidden windows park on the main display, and the desktop Trash lives there too.
- Apps that draw their own title bar may not expose a minimize button; those keep their
  normal behavior.
- Some Stage Manager and "Show Desktop" settings change how windows behave when hidden.
- If another tool also moves windows by dragging their title area, drags that start in
  the top strip of the bar may be grabbed by it. Drag icons from lower down.
- Apps with a minimum window height larger than the space above the bar will fight the
  space reservation.
- The Restart, Shut Down, Log Out, Lock Screen and Force Quit menu items use system
  events and keyboard shortcuts; check they work on your macOS version.

## License

[MIT](LICENSE)
