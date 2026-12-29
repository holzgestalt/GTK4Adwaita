# Native GTK code stays in this provider; build support comes from libs-gui.
GNUSTEP_THEME_NAME = GTK4Adwaita
GNUSTEP_THEME_OBJC_FILES = GTK4AdwaitaTheme.m GTK4AdwaitaMenu.m GTK4AdwaitaFilePanel.m GTK4AdwaitaWindow.m GTK4AdwaitaView.m GTK4AdwaitaTable.m GTK4AdwaitaControls.m GTK4AdwaitaClip.m GTK4AdwaitaCustomView.m GTK4AdwaitaAutoLayout.m GTK4AdwaitaStepper.m GTK4AdwaitaImages.m GTK4AdwaitaBrowser.m
GNUSTEP_THEME_C_FILES = GTK4Renderer.c GTK4AdwaitaSnapshot.c
GNUSTEP_THEME_ENTRY_SOURCE = GTK4AdwaitaEntry.m
GNUSTEP_THEME_DEPENDENCIES = Classic
# What a cross toolchain's sysroot or ProjectCenter's image installs for this
# theme, besides GNUstep's packages (make-toolchain.sh, gnustep-image.sh), and
# the libs-back servers they build for it besides X11: it draws on Wayland
# (+defaultBackendName).
GNUSTEP_THEME_DEBIAN_PACKAGES = libadwaita-1-dev
GNUSTEP_THEME_FEDORA_PACKAGES = libadwaita-devel
GNUSTEP_THEME_BACKENDS = wayland
GNUSTEP_THEME_EXTRA_LIBS = $(shell pkg-config --libs gtk4-wayland 'libadwaita-1 >= 1.5')
GS_THEME_BUILD_PC_DIR = $(abspath obj/pkgconfig)
ADDITIONAL_OBJCFLAGS = $(shell pkg-config --cflags gtk4-wayland 'libadwaita-1 >= 1.5')
ADDITIONAL_CFLAGS = $(shell pkg-config --cflags gtk4)
include $(GNUSTEP_MAKEFILES)/ThemeSupport/provider.make

# Install native SDK support beside the provider, independent of any application.
GTK4_SDK_DIR := $(GNUSTEP_LIBRARIES)/$(GNUSTEP_TARGET_LDIR)/GNUstep/ThemeSDK/GTK4Adwaita
GTK4_SDK_FINAL := $(abspath $(if $(DESTDIR),$(patsubst $(DESTDIR)/%,%,$(GTK4_SDK_DIR)),$(GTK4_SDK_DIR)))
after-install::
	$(MKDIRS) $(GTK4_SDK_DIR)/Compatibility/WebKit
	$(INSTALL_DATA) GTK4AdwaitaView.h $(GTK4_SDK_DIR)/GTK4AdwaitaView.h
	$(INSTALL_DATA) Compatibility/*.h Compatibility/*.m Compatibility/*.py $(GTK4_SDK_DIR)/Compatibility/
	$(INSTALL_DATA) Compatibility/WebKit/*.h $(GTK4_SDK_DIR)/Compatibility/WebKit/
	@printf '%s\n' 'xcode_sdk=$(GTK4_SDK_FINAL)/Compatibility/xcode-sdk.py' >> $(GS_THEME_INSTALL_LIB_DIR)/pkgconfig/$(GS_THEME_PC)
