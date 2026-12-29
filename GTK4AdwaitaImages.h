#ifndef GTK4_NATIVE_IMAGES_H
#define GTK4_NATIVE_IMAGES_H
#import <AppKit/NSImage.h>
#include <gtk/gtk.h>

/* Live GTK images use semantic names, preserving themed colors and states:
   a named template image's, or a system symbol's that the icon theme has. */
const char *GTK4AdwaitaSymbolicIconForImage(NSImage *image);
/* The name of a system symbol image, or nil. */
NSString *GTK4AdwaitaSystemSymbolNameForImage(NSImage *image);
/* A template image the icon theme has no icon for, at its own size in GTK
   units (scale: GTK units an AppKit point), coloured by GTK as an icon. */
GdkPaintable *GTK4AdwaitaTemplatePaintableForImage(NSImage *image, CGFloat scale);
/* An image's texture, kept as long as the image. */
GdkTexture *GTK4AdwaitaTextureForImage(NSImage *image);
/* Supply missing AppKit resource objects before an application decodes XIBs. */
void GTK4AdwaitaInstallTemplateImages(void);
#endif
