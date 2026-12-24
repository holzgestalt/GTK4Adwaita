# GTK4Adwaita

GTK4Adwaita is a Libadwaita variant of the GTK4Wayland GNUstep theme. It hosts
AppKit windows in an `AdwWindow` with an `AdwToolbarView` and `AdwHeaderBar`.
AppKit alerts and document save prompts use `AdwAlertDialog`. Libadwaita
supplies the styling, including the system light or dark appearance. Native
GTK controls, menus and file panels use the GTK4Wayland adapters.

## Build and run

Load the same GNUstep Make, Base, GUI and Objective-C runtime environment as
GTK4Wayland. The app uses the GNUstep Wayland/Cairo backend named `wayland`.
See [the GTK4Wayland setup](../GTK4Wayland/README.md#build-and-run) for
backend build instructions.

Install development packages that provide `gtk4-wayland` and
`libadwaita-1 >= 1.5` through pkg-config. The Debian package is
`libadwaita-1-dev`. From this directory, build and install the provider.

```sh
make
make install
pkg-config --libs gnustep-theme-GTK4Adwaita
```

For an app with GNUstep application theme support, rebuild with
`GNUSTEP_APPLICATION_THEME=GTK4Adwaita`. A manual build can use the pkg-config
link flags above. Launch from a Wayland session.

```sh
env -u DISPLAY GDK_BACKEND=wayland /path/to/MyApp -GSBackend wayland
```

The compositor controls window placement and stacking. The theme shares
GTK4Wayland's single monitor scale for AppKit layout.

## Cross toolchains

`GNUSTEP_THEME_DEBIAN_PACKAGES` and `GNUSTEP_THEME_FEDORA_PACKAGES` in the
GNUmakefile name the packages this theme needs besides GNUstep's:
libadwaita's. ProjectCenter's `make-toolchain.sh` adds them to a cross
toolchain's sysroot, and its container image installs them, when the theme
is built there. `GNUSTEP_THEME_BACKENDS = wayland` has them also build
libs-back's Wayland backend, `libgnustep-wayland-<version>.bundle`, which this
theme draws with: an application that includes GNUstep then carries it.

## Auto Layout

Containers with Auto Layout constraints are solved by libs-gui's Cassowary
solver in the theme's own GTK layout manager, because GtkConstraintLayout in
GTK 4.18 keeps stale layouts once a soft constraint has been removed. Set
`GTK4_ADWAITA_GTK_CONSTRAINT_LAYOUT=1` to use GtkConstraintLayout instead,
for example to compare the two.

## Window snapshots

To see the application's windows as GTK draws them, without screen capture
(which GNOME doesn't allow other programs), start the application with
`GTK4_ADWAITA_SNAPSHOT_DIR` set to a folder and send it `SIGUSR1`:

```sh
GTK4_ADWAITA_SNAPSHOT_DIR=/tmp/snapshots /path/to/MyApp &
kill -USR1 $!
```

Each visible window is saved as `window-N.png`, at the display's scale, and
`windows.txt` lists them: file, size in points, `active` for the focused
window, and title. `windows.txt` is written last, so wait for it; each
snapshot replaces the previous one. Without the variable, the theme leaves
`SIGUSR1` alone.

## Smoke test

With the named Wayland backend installed and the GNUstep build environment
loaded, run from this directory in a Wayland session.

```sh
bash tests/smoke.sh
GTK4_ADWAITA_SMOKE_DARK=1 bash tests/smoke.sh
```

The test unsets `DISPLAY` and exercises Libadwaita appearance, native window
hosting, a GTK control, resizing, a popup menu and a document save response.
