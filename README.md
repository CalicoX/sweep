# Sweep

A lightweight, macOS Lemon / CleanMyMac-inspired native Qt6/QML system optimizer and cleaner for Omarchy.

## Features

- **Overview**: Health score ring, memory/disk usage summary, orphan package count, and one-click Smart Scan.
- **Cleanup**: Scans user caches (`yay`, `uv`, `thumbnails`, browser caches, `mise`, dev/app caches, `omarchy`) and read-only system caches (`pacman`, `journald`). Safely cleans selected user caches with a confirmation dialog and provides copyable commands for admin-only maintenance.
- **Large Files**: Asynchronously scans your home folder for large files (configurable 50–500 MB threshold), with **Open Folder** and safe **Move to Trash** actions.
- **Health**: Shows load average, swap usage, boot time, failed systemd units, and top memory-consuming processes with safe `SIGTERM` confirmation.
- **Omarchy-native**: Follows your live theme palette, light/dark mode, Hyprland window rounding, and system language (`en`, `zh-CN`, `da`).

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Start scan (smart scan / large files) |
| `J` / `K` | Next / previous section |
| `R` or `Ctrl+R` | Refresh system health |
| `?` | Toggle keyboard shortcuts overlay |
| `Q` | Quit Sweep |

## Build & Test

```sh
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```
