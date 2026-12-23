#ifndef GTK4AdwaitaSnapshot_h
#define GTK4AdwaitaSnapshot_h

/* With GTK4_ADWAITA_SNAPSHOT_DIR set, SIGUSR1 saves each of the application's
 * windows, as GTK draws them, to a PNG in that folder (see README.md). */
void GTK4AdwaitaInstallSnapshotHook(void);

#endif
