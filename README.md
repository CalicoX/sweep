# Sweep

Sweep is a Qt 6 and QML system monitor and cleaner for Omarchy. The desktop launcher calls it Manager.

## Features

- **Overview** shows memory, disk, CPU, GPU, and network activity alongside Smart Scan.
- **Cleanup** scans user and system caches. Review the selection and confirm before removing user cache files.
- **Duplicates** and **Large Files** let you inspect results, open their folders, and move individual files to Trash.
- **Uninstaller**, **Startup**, and **Privacy** cover packages, desktop autostart entries, and personal data such as recent file history.
- **Health** lists mounted volumes, failed services, open ports, and processes sorted by memory use.

## Settings

Open the gear in the sidebar or press `Ctrl+,`. Under **Language**, choose **System**, **简体中文**, or **English**. The selection applies immediately and is saved in `~/.config/manager/settings.json` as `uiLanguage`. An empty value follows the Omarchy language file. An explicit choice only affects Sweep. Both languages prefer OPPO Sans 4.0 when installed.

The settings panel also offers wallpaper previews, glass opacity, background dimming, and separate intervals for scans and live readings. Opening it pauses the background animation and periodic monitoring. Scheduled scans keep their own timer.

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Start a smart scan, large file scan, or duplicate scan for the current page |
| `Ctrl+,` | Toggle settings |
| `J` / `K` | Next / previous section |
| `R` or `Ctrl+R` | Refresh system health |
| `?` | Toggle keyboard shortcuts overlay |
| `Q` | Quit Sweep |

## Build & Test

Building requires a C++17 compiler, CMake 3.21 or newer, Node.js, and Qt 6 with Quick Controls, D-Bus, OpenGL, Test, and Shader Tools. On Arch, the additional build tools are `nodejs` and `qt6-shadertools`.

```sh
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```

The build runs `src/scene/bake.cjs` with the vendored Three.js bundle to generate shared geometry and shaders for eight scenes. The executable uses the Qt Quick graphics context directly. Node.js and a web browser are unnecessary at runtime.

The 3D view supports OpenGL 3.3 and OpenGL ES 3. It holds its last frame after ten seconds without interaction, with readings refreshed on demand. Moving the pointer over the scene, changing sections, or starting a scan resumes animation. Software-only displays use QML gauges.

On a host with an offscreen GL context, run the scene rendering checks explicitly.

```sh
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl ./build/sweep_tests
```
