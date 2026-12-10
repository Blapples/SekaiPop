# Files stack folders

In **Settings > Desktop > Stack folders**, add, rename, reorder or remove the shortcuts shown on the dock’s Files card and right-click menu. The default list includes Downloads, Documents, Pictures, Videos, Music, Desktop and Trash. The starting folder is shown even if it isn’t a shortcut. Removing a shortcut leaves the folder on disk. Desktop presets neither save nor apply the folder list or its read settings.

| Read mode | When you open a folder |
| --- | --- |
| `auto` (default) | A timed worker resolves the folder path and checks the current mount table. A network or FUSE mount, a folder inside one, or a folder directly containing one uses a snapshot. Other local folders use Qt’s live watcher. |
| `safe` | Every folder uses a timed snapshot. Use this for a mount that auto mode doesn’t recognize. |
| `live` | Every folder uses Qt’s watcher. A disconnected mount can stall the watcher. |

For example, run `qs -c sekaipop ipc call options set dock.files.readMode safe`. Replace `safe` with `auto` to return to the default.

Snapshots don’t follow changes in the background. Reopen the card or press **F5** to refresh; if a read fails or times out, reconnect the mount and choose **Retry**. **Settings > Desktop > Files stack** has the read timeout, entry limit and thumbnail controls. Choosing **Everywhere** for thumbnails on a dead mount can stall image loading across the shell, even when the listing itself uses a timed snapshot.
