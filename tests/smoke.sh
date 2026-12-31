#!/usr/bin/env bash
set -euo pipefail

theme_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
cd "$theme_dir"
build_dir="$theme_dir/build/tests"
mkdir -p "$build_dir"

make
export PKG_CONFIG_PATH="$theme_dir/obj/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
read -r -a objc_flags <<< "$(gnustep-config --objc-flags)"
read -r -a gui_libs <<< "$(gnustep-config --gui-libs)"
read -r -a gtk_flags <<< "$(pkg-config --cflags gtk4-wayland 'libadwaita-1 >= 1.5')"
read -r -a theme_libs <<< "$(pkg-config --libs gnustep-theme-GTK4Adwaita)"
read -r -a link_flags <<< "${LDFLAGS:-}"
"${OBJC:-clang}" "${objc_flags[@]}" "${gtk_flags[@]}" -I. tests/guard.m \
  "${link_flags[@]}" "${gui_libs[@]}" $(pkg-config --libs gtk4) -o "$build_dir/guard"
"$build_dir/guard"
"${OBJC:-clang}" "${objc_flags[@]}" "${gtk_flags[@]}" -I. tests/smoke.m \
  "${theme_libs[@]}" "${link_flags[@]}" "${gui_libs[@]}" -o "$build_dir/smoke"
env -u DISPLAY GDK_BACKEND=wayland G_DEBUG=fatal-criticals \
  timeout 15s "$build_dir/smoke" -GSBackend wayland
"${OBJC:-clang}" "${objc_flags[@]}" "${gtk_flags[@]}" -I. tests/stack-search.m \
  "${theme_libs[@]}" "${link_flags[@]}" "${gui_libs[@]}" -o "$build_dir/stack-search"
env -u DISPLAY GDK_BACKEND=wayland G_DEBUG=fatal-criticals \
  timeout 15s "$build_dir/stack-search" -GSBackend wayland
for test in resize islands layout cross layers popups keys tabbar outline bars grid panes cells editing toolbar browser baselines delegaterows rowclicks accessory hidden childwindow layerview; do
  "${OBJC:-clang}" "${objc_flags[@]}" "${gtk_flags[@]}" -I. "tests/$test.m" \
    "${theme_libs[@]}" "${link_flags[@]}" "${gui_libs[@]}" -o "$build_dir/$test"
  env -u DISPLAY GDK_BACKEND=wayland G_DEBUG=fatal-criticals \
    timeout 15s "$build_dir/$test" -GSBackend wayland
done
# The WebKit adapter, as applications compile it, without WebKitGTK.
"${OBJC:-clang}" "${objc_flags[@]}" -fobjc-arc -fblocks $(pkg-config --cflags gtk4) -ICompatibility \
  -include Compatibility/FontToolsPlatform.h tests/webkit.m Compatibility/FontToolsPlatform.m \
  "${link_flags[@]}" "${gui_libs[@]}" $(pkg-config --libs gtk4) -lgnustep-corebase -ldispatch -lz \
  -o "$build_dir/webkit"
"$build_dir/webkit"
# And with WebKitGTK, where it is installed.
if pkg-config --exists webkitgtk-6.0; then
  "${OBJC:-clang}" "${objc_flags[@]}" -fobjc-arc -fblocks -DGTK4_NATIVE_WEBKIT $(pkg-config --cflags gtk4 webkitgtk-6.0) \
    -ICompatibility -include Compatibility/FontToolsPlatform.h tests/webkit.m Compatibility/FontToolsPlatform.m \
    "${link_flags[@]}" "${gui_libs[@]}" $(pkg-config --libs gtk4 webkitgtk-6.0) -lgnustep-corebase -ldispatch -lz \
    -o "$build_dir/webkit-native"
  env -u DISPLAY GDK_BACKEND=wayland timeout 60s "$build_dir/webkit-native"
fi
