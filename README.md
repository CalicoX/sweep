# Sweep

Sweep is a Qt 6 and QML system monitor and cleaner for Omarchy. The desktop launcher calls it Manager.

## Features

- **Overview** shows memory, disk, CPU, GPU, and network activity alongside Smart Scan.
- **Cleanup** explains what each cache contains and what changes when you remove it. Only standard thumbnail previews are preselected.
- **App Store** offers curated apps and searches packages in the Arch core and extra repositories.
- **Software updates** compares installed and available versions for system packages, Mise tools and user Flatpaks.
- **Disk Analysis** maps home-folder usage with a 2D Sankey diagram, radial chart, and branch view.
- **Duplicates** and **Large Files** let you inspect results, open their folders, and move individual files to Trash.
- **Uninstaller**, **Startup**, and **Privacy** cover packages, desktop autostart entries, and personal data such as recent file history.
- **Health** lists mounted volumes, failed services, open ports, and processes sorted by memory use.

## Resident Manager and performance panel

Closing the window hides it. Run `sweep` to restore it, `sweep --performance` to open Performance directly, or `sweep --quit` to exit. Q and Ctrl+Q also quit when no protected task is running.

The Omarchy bar widget in `integration/stillpilot.manager` starts `~/.local/bin/sweep --background` when loaded. It shares local measurements with the Performance page over a user-only socket in XDG_RUNTIME_DIR. A Python 3 helper samples once per second on that page or every two seconds for the widget alone. It exits when neither is active. NVIDIA readings use nvidia-smi and detailed NVMe data uses nvme-cli when available. The collector and panel are adapted from stillpilot's MIT-licensed omarchy-perf.

### Shared bar sheets

The local Islands bar applies the Manager glass, corner lighting and spring motion to its standard KeyboardPanel and PopupCard dropdowns. The widgets retain their own focus, keyboard shortcuts and content. Only Manager has a draggable header. The optional bar and SSH widget patches are in `share/sweep/bar`. They target the matching user plugins and are not applied automatically. Deployment refreshes the shared QML and shader when the Islands hook is present. The optional `manager-glass.lua` configures backdrop blur for the Manager and Omarchy keyboard panel layer namespaces.

## Exploring disk usage

Open **Disk Analysis** to scan your home folder. Click a folder label or a row to descend, **↑** to go up, or **~** to return home. **R** rescans the current directory. The scan is read-only and cancellable. Hidden files count, symbolic links and nested mounts do not. Sizes count logical bytes per directory entry, so hard links and sparse files can make the total exceed allocated space.

Use **1** for the radial view, **2** for branches, and **3** for the Sankey diagram. Scroll continuously through the size-sorted list. All three charts show the entire current directory independently of list scrolling. Dense views space out labels. Zoom in and drag to inspect individual entries, or click the percentage to fit the chart. The radial and branch views show up to twelve of each folder’s largest children. The center total covers the directory. The Sankey diagram groups the charted bytes by filename extension. Click a flow to inspect its size, or click a destination to see its contribution in each row. Click empty space to clear the selection.

## Choosing what to clean

Scanning only measures cache contents. If you are unsure, use **Low impact only**. File browsers rebuild thumbnail previews as needed. Browser and Mise caches may need an internet connection to rebuild. Build trees can contain local edits, and some Python environments rely on the uv cache. You can leave all of these in place.

**Show paths** reveals the directories. **Review cleanup** lists the selected caches and their effects. Items marked **Keep if unsure** need an additional opt-in. Deletion is permanent. Sweep skips changed directories and checks file identity before removal. It uses Linux `openat2` to avoid following links and crossing mounts while deleting cache files. Reported sizes are logical file sizes. Snapshots, shared data and open files can affect available disk space.

**System maintenance** runs separately with administrator authorization. Its usage estimates are excluded from user cache totals.

## Software Management

Choose **Software Management** in the sidebar to open **App Store**, **Uninstaller** or **Software updates**. The three tabs stay in view while you scroll.

### Installing apps

The **App Store** opens on **All**, listing every package in the local core and extra catalogs by name. Each package has one primary category inferred from the package family, repository groups and English description. General or unrecognized entries appear under **Utilities**. **Featured** is a separate curated selection. The category bar stays at the top as you scroll. Search looks across all categories. **Refresh** rereads pacman's local repository databases. Scroll continuously to browse results. Only nearby cards are loaded. Click **Install** to request system authorization through Polkit. Sweep runs pacman with the selected repository package and its required dependencies. Only one installation can run at a time. The store does not run AUR builds or update the system databases. If a mirror no longer carries a listed version, perform a full system update before retrying.

Chinese descriptions use an offline catalog generated with Argos Translate en_zh 1.9 (OPUS-MT by Jörg Tiedemann and Santhosh Thottingal, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)) and partially edited by hand. New or changed descriptions fall back to the original text until the catalog is refreshed.

### Removing apps

The **Uninstaller** detects desktop applications, local installations, AppImages and web shortcuts. Package removal requires an explicit installation, a recognized desktop launcher, system-file checks and no required dependents. Optional dependents trigger a warning. **Protected** is read-only. Review the paths before confirming local removal. Local files go to the trash, and removing a web shortcut keeps browser data.

After confirmation, Manager rechecks eligibility and asks pacman to preview the removal. The preview must contain only the selected package. Removal uses plain `pacman -R` and does not recursively remove dependencies or clean personal settings. A desktop shortcut or custom script that uses the application may still stop working.

### Updating software

Sweep checks repository packages with `checkupdates` from `pacman-contrib`. It also checks Mise and Flatpak when installed. Checking never installs updates. The update button on each card applies to that source. Sweep checks versions again afterwards.

- **Mise** upgrades installed global tools within configured version ranges and keeps previous versions.
- **Flatpak** updates applications and runtimes in the current user's installation.
- **Omarchy** runs a full `omarchy update -y` through the user's systemd manager only when Omarchy reports existing passwordless authorization. This can include migrations, AUR packages, orphan removal, developer tools and browser restarts. Save your work first. Otherwise the same button launches `omarchy update -y` in the default terminal for sudo authorization. Sweep never grants passwordless access or collects a password.

## Settings

Open the gear in the sidebar or press `Ctrl+,`. Under **Language**, choose **System**, **简体中文**, or **English**. The selection applies immediately and is saved in `~/.config/manager/settings.json` as `uiLanguage`. An empty value follows the Omarchy language file. An explicit choice only affects Sweep. Both languages prefer OPPO Sans 4.0 when installed.

Use the button at the top of the sidebar or **Ctrl+B** to collapse it to icons. Hover over an icon for its name. Sweep remembers the collapsed state separately from the expanded width. Drag its divider to resize it from 176 to 320 logical pixels, or double-click to restore 208. Sweep remembers your width and temporarily narrows the sidebar when the content needs room. Below 972 pixels the menu opens as a drawer.

**Sidebar grain** and **Sidebar opacity** affect only the navigation surface. The content area stays opaque. Desktop blur depends on your compositor's blur settings. When available at build time, KF6WindowSystem also lets Sweep request blur on the sidebar through the KDE blur protocol.

You can set separate intervals for scans and live readings. Opening the settings panel pauses the 3D view and periodic monitoring. Scheduled scans keep their own timer.

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Start the current scan or check for software updates on the updates page |
| `Ctrl+B` | Collapse or expand the desktop sidebar |
| `Ctrl+,` | Toggle settings |
| `J` / `K` | Next / previous section |
| `R` or `Ctrl+R` | Refresh system health or check for updates on the updates page |
| `?` | Toggle keyboard shortcuts overlay |
| `Q` | Quit Sweep |

## Build & Test

Building requires a C++17 compiler, CMake 3.21 or newer, Node.js, and Qt 6 with Concurrent, Quick Controls, D-Bus, OpenGL, Test, Quick Test, and Shader Tools. The navigation artwork in `src/icons` uses the Qt SVG image plugin (`qt6-svg` on Arch). On Arch, the additional build tools are `nodejs` and `qt6-shadertools`.

```sh
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```

The build runs `src/scene/bake.cjs` with the vendored Three.js bundle to generate shared geometry and shaders for eight scenes. The executable uses the Qt Quick graphics context directly. The disk map uses cached 2D paths drawn by Qt. Node.js and a web browser are unnecessary at runtime.

The 3D view supports OpenGL 3.3 and OpenGL ES 3. It holds its last frame after ten seconds without interaction, with readings refreshed on demand. Moving the pointer over the scene, changing sections, or starting a scan resumes animation. Software-only displays use QML gauges.

On a host with an offscreen GL context, run the scene rendering checks explicitly.

```sh
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl ./build/sweep_tests
```
