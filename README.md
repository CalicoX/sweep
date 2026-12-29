# Sweep

Sweep is a Qt 6 and QML system monitor and cleaner for Omarchy. The desktop launcher calls it Manager.

## Features

- **Overview** shows memory, disk, CPU, GPU, and network activity alongside Smart Scan.
- **Cleanup** explains what each cache contains and what changes when you remove it. Only standard thumbnail previews are preselected.
- **Software updates** compares installed and available versions for system packages, Mise tools and user Flatpaks.
- **Duplicates** and **Large Files** let you inspect results, open their folders, and move individual files to Trash.
- **Uninstaller**, **Startup**, and **Privacy** cover packages, desktop autostart entries, and personal data such as recent file history.
- **Health** lists mounted volumes, failed services, open ports, and processes sorted by memory use.

## Choosing what to clean

Scanning only measures cache contents. If you are unsure, use **Low impact only**. File browsers rebuild thumbnail previews as needed. Browser and Mise caches may need an internet connection to rebuild. Build trees can contain local edits, and some Python environments rely on the uv cache. You can leave all of these in place.

**Show paths** reveals the directories. **Review cleanup** lists the selected caches and their effects. Items marked **Keep if unsure** need an additional opt-in. Deletion is permanent. Sweep skips changed directories and checks file identity before removal. It uses Linux `openat2` to avoid following links and crossing mounts while deleting cache files. Reported sizes are logical file sizes. Snapshots, shared data and open files can affect available disk space.

**System maintenance** runs separately with administrator authorization. Its usage estimates are excluded from user cache totals.

## Updating software

Sweep checks repository packages with `checkupdates` from `pacman-contrib`. It also checks Mise and Flatpak when installed. Checking never installs updates. The update button on each card applies to that source. Sweep checks versions again afterwards.

- **Mise** upgrades installed global tools within configured version ranges and keeps previous versions.
- **Flatpak** updates applications and runtimes in the current user's installation.
- **Omarchy** runs a full `omarchy update -y` through the user's systemd manager only when Omarchy reports existing passwordless authorization. This can include migrations, AUR packages, orphan removal, developer tools and browser restarts. Save your work first. Without authorization, the card offers to copy `omarchy update` for manual use in a terminal. Sweep never grants passwordless access or collects a password.

## Settings

Open the gear in the sidebar or press `Ctrl+,`. Under **Language**, choose **System**, **简体中文**, or **English**. The selection applies immediately and is saved in `~/.config/manager/settings.json` as `uiLanguage`. An empty value follows the Omarchy language file. An explicit choice only affects Sweep. Both languages prefer OPPO Sans 4.0 when installed.

The charcoal background uses a fixed, fine grain. Adjust **Grain strength** and **Glass Opacity** independently with the live preview. At 0% grain the background is smooth. Existing glass settings carry over, and Sweep no longer loads desktop images.

You can set separate intervals for scans and live readings. Opening the settings panel pauses the 3D view and periodic monitoring. Scheduled scans keep their own timer.

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Start the current scan or check for software updates on the updates page |
| `Ctrl+,` | Toggle settings |
| `J` / `K` | Next / previous section |
| `R` or `Ctrl+R` | Refresh system health or check for updates on the updates page |
| `?` | Toggle keyboard shortcuts overlay |
| `Q` | Quit Sweep |

## Build & Test

Building requires a C++17 compiler, CMake 3.21 or newer, Node.js, and Qt 6 with Quick Controls, D-Bus, OpenGL, Test, Quick Test, and Shader Tools. On Arch, the additional build tools are `nodejs` and `qt6-shadertools`.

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
