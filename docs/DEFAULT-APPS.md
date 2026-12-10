# Default apps

In **Settings > General > Default apps**, pick the app that should open a folder, link or file. Opening Settings or refreshing the list only reads the defaults. Picking an app writes your choice to `~/.config/mimeapps.list` (`$XDG_CONFIG_HOME/mimeapps.list` if set), so other apps that use XDG defaults see it too.

| Row | MIME types set |
| --- | --- |
| File manager | `inode/directory` |
| Web browser | `x-scheme-handler/https`, `x-scheme-handler/http`, `text/html`, `application/xhtml+xml` |
| Email | `x-scheme-handler/mailto` |
| Text editor | `text/plain` |
| PDF viewer | `application/pdf` |
| Image viewer | `image/png` and the app's other `image/` types |
| Music player | `audio/mpeg` and the app's other `audio/` types |
| Video player | `video/mp4` and the app's other `video/` types |

Each row shows the current default for its first listed type. For media, the other types come from the chosen app's desktop entry: an image viewer that lists JPEG as well as PNG gets both, while unsupported formats and other families keep their defaults.

**Super+E** opens your home folder with `xdg-open` when your `mimeapps.list` has an `inode/directory` entry under `[Default Applications]`. Otherwise it opens the first installed file manager in this order: Dolphin, Nautilus, Nemo, Thunar. A handler found only in the system MIME cache doesn't count as a choice.

**Super+W** still launches the first installed browser in the Hyprland shortcut's list. The Web browser row changes how links and HTML files open; it doesn't change that shortcut.
