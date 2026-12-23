#include "GTK4AdwaitaSnapshot.h"
#include <gtk/gtk.h>
#include <glib-unix.h>
#include <glib/gstdio.h>
#include <signal.h>
#include <string.h>

/* Removes the PNGs and the index of the previous snapshot. */
static void clearFolder(const char *folder)
{
  GDir *dir = g_dir_open(folder, 0, NULL);
  const char *name;

  if (!dir) return;
  while ((name = g_dir_read_name(dir))) {
    if (g_str_has_prefix(name, "window-") && g_str_has_suffix(name, ".png")) {
      char *path = g_build_filename(folder, name, NULL);
      g_unlink(path);
      g_free(path);
    }
  }
  g_dir_close(dir);
}

static gboolean saveWindow(GtkWidget *window, const char *path, int *width, int *height)
{
  int scale = gtk_widget_get_scale_factor(window);
  GdkPaintable *paintable;
  GtkSnapshot *snapshot;
  GskRenderNode *node;
  GdkTexture *texture;
  gboolean saved;

  *width = gtk_widget_get_width(window);
  *height = gtk_widget_get_height(window);
  if (*width <= 0 || *height <= 0) return FALSE;
  paintable = gtk_widget_paintable_new(window);
  snapshot = gtk_snapshot_new();
  gtk_snapshot_scale(snapshot, scale, scale);
  gdk_paintable_snapshot(paintable, GDK_SNAPSHOT(snapshot), *width, *height);
  node = gtk_snapshot_free_to_node(snapshot);
  g_object_unref(paintable);
  if (!node) return FALSE;
  texture = gsk_renderer_render_texture(gtk_native_get_renderer(GTK_NATIVE(window)), node,
                                        &GRAPHENE_RECT_INIT(0, 0, *width * scale, *height * scale));
  gsk_render_node_unref(node);
  saved = texture && gdk_texture_save_to_png(texture, path);
  if (texture) g_object_unref(texture);
  return saved;
}

/* Saves window-N.png for each visible window, then windows.txt, which lists
 * them (file, size in points, active or not, title). windows.txt is written
 * last: a caller waits for it. */
static gboolean snapshotWindows(gpointer unused)
{
  const char *folder = g_getenv("GTK4_ADWAITA_SNAPSHOT_DIR");
  GString *index = g_string_new(NULL);
  GList *windows = gtk_window_list_toplevels();
  char *indexPath, *partial;
  int count = 0;

  g_mkdir_with_parents(folder, 0755);
  indexPath = g_build_filename(folder, "windows.txt", NULL);
  g_unlink(indexPath);
  clearFolder(folder);
  for (GList *item = windows; item; item = item->next) {
    GtkWidget *window = item->data;
    char *name, *path;
    int width, height;

    if (!gtk_widget_get_mapped(window)) continue;
    name = g_strdup_printf("window-%d.png", ++count);
    path = g_build_filename(folder, name, NULL);
    if (saveWindow(window, path, &width, &height))
      g_string_append_printf(index, "%s\t%dx%d\t%s\t%s\n", name, width, height,
                             gtk_window_is_active(GTK_WINDOW(window)) ? "active" : "-",
                             gtk_window_get_title(GTK_WINDOW(window)) ?: "");
    g_free(path);
    g_free(name);
  }
  g_list_free(windows);
  partial = g_strconcat(indexPath, ".part", NULL);
  if (g_file_set_contents(partial, index->str, -1, NULL)) g_rename(partial, indexPath);
  g_free(partial);
  g_free(indexPath);
  g_string_free(index, TRUE);
  return G_SOURCE_CONTINUE;
}

void GTK4AdwaitaInstallSnapshotHook(void)
{
  const char *folder = g_getenv("GTK4_ADWAITA_SNAPSHOT_DIR");

  if (!folder || !*folder) return;
  g_unix_signal_add(SIGUSR1, snapshotWindows, NULL);
}
