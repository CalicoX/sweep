#pragma once
#include <QRegularExpression>
#include <QString>

// pacman exposes optional package groups, not a complete application taxonomy.
// Prefer specific families and groups before matching English descriptions.
inline QString packageCategory(const QString &name, const QString &group, const QString &description) {
    struct Rule { const char *id; QRegularExpression pattern; };
    static const Rule families[] = {
        {"fonts", QRegularExpression("^(ttf-|otf-|ttc-|woff2?(-|$)|noto-fonts|font-|adobe-source-|nerd-fonts|xorg-fonts)")},
        {"language", QRegularExpression("(-i18n-|-l10n-|-langpack-|^tesseract-data|^rhvoice|^hunspell|^hyphen-|^aspell|^mythes-|^fcitx|^ibus|^rime-|^man-pages-)")},
        {"office", QRegularExpression("^(libreoffice|obsidian$|texlive|calibre$|okular$|zathura|thunderbird|evolution$|onlyoffice|calligra)")},
        {"creative", QRegularExpression("^(gimp|blender|krita|darktable|inkscape|rawtherapee|scribus|freecad|imagemagick|kicad|digikam)(-|$)")},
        {"media", QRegularExpression("^(vlc|mpv|gst-|gstreamer|ffmpeg|kodi|obs-studio|kdenlive|audacity|pipewire|pulseaudio|alsa-|jack2|yt-dlp)")},
        {"internet", QRegularExpression("^(firefox|chromium|telegram-desktop|signal-desktop|discord|pidgin|falkon|qutebrowser|torbrowser|filezilla|transmission-|qbittorrent)")},
        {"security", QRegularExpression("^(openbao|qtkeychain|keepass|bitwarden|gnupg|gpgme|openssl|yubikey|pass$|clamav|apparmor|seahorse|polkit|pam-|keychain)")},
        {"games", QRegularExpression("^(ppsspp|vkquake|augustus$|gzdoom|openra$|libretro|retroarch|wine(-|$)|lutris|gamemode|supertux|0ad|dosbox|dolphin-emu|wesnoth|minetest|openmw|scummvm)")},
        {"dev", QRegularExpression("^(reproducible-|tree-sitter|lsp-|go-|code$|godot|neovim|vim($|-)|emacs|git($|-)|gcc|clang|llvm|rust($|-)|cargo|go$|cmake|meson|nodejs|npm$|gdb$|jdk|jre|gambas|qt[56]-|kf[56]-)")},
        {"science", QRegularExpression("^(python-(numpy|scipy|pandas|torch|pytorch|scikit|tensorflow|matplotlib|jupyter|sympy)|octave|r$|jupyter|ollama|cuda|rocm|openblas|lapack)")},
        {"python", QRegularExpression("^python[0-9.]*(-|$)")},
        {"modules", QRegularExpression("^(cl|haskell|perl|ruby|lua[0-9]*|ocaml|php[0-9]*|erlang|racket|nodejs|golang|ghc|clojure)-")},
        {"server", QRegularExpression("^(prometheus|pcp-|grafana|nextcloud|influx|zabbix|aws-|qemu|docker|podman|kube|libvirt|virtualbox|lxc|nginx|apache|postgresql|mysql|mariadb|sqlite|redis|opensearch|mongodb|couchdb|ansible)")},
        {"system", QRegularExpression("^(alpm|booster$|networkmanager|wireplumber|flatpak|linux($|-)|systemd|grub|nvidia|intel-|amd-|vulkan-|mesa($|-)|mkinitcpio|efiboot|pacman|base$|bluez|cups|util-linux|glibc|bash$|sudo$|xf86-)")},
        {"desktop", QRegularExpression("^(nwg-|compiz|xmonad|nemo|plasma|kwin|wayland|xorg|hypr|sway|xdg-|gnome-shell|xfwm|openbox|i3-|alacritty|ghostty|kitty$|konsole|foot$|wezterm|rofi|dmenu|waybar)")},
        {"libraries", QRegularExpression("^lib(?!reoffice|retro|virt|rewolf|recad|ation)")}
    };
    for (const auto &rule : families)
        if (rule.pattern.match(name).hasMatch()) return rule.id;
    static const Rule groups[] = {
        {"games", QRegularExpression("kde-games|libretro")},
        {"media", QRegularExpression("pro-audio|kde-multimedia|lv2-plugins")},
        {"creative", QRegularExpression("kde-graphics")},
        {"internet", QRegularExpression("kde-network")},
        {"office", QRegularExpression("kde-pim|kde-office")},
        {"science", QRegularExpression("kde-education")},
        {"dev", QRegularExpression("kde-sdk|qt[56]|kf[56]|vim-plugins")},
        {"desktop", QRegularExpression("plasma|xorg|lxqt|lxde|xfce4|pantheon|cosmic|ukui|deepin|mate|gnome-shell")}
    };
    if (!group.isEmpty())
        for (const auto &rule : groups)
            if (rule.pattern.match(group).hasMatch()) return rule.id;
    const QString text = description.toLower();
    static const Rule descriptions[] = {
        {"fonts", QRegularExpression(R"(\b(fonts?|typeface|glyphs?|typography)\b)")},
        {"language", QRegularExpression(R"(\b(dictionary|spellcheck\w*|translation[s]?|input method|localization|language pack|thesaurus|speech synthesis|braille)\b)")},
        {"games", QRegularExpression(R"(\b(games?|gaming|puzzle|arcade|roguelike|chess|gamepad|rpg|solitaire|gameplay|shooter|gameboy|nintendo)\b)")},
        {"security", QRegularExpression(R"(\b(passwords?|wallet|credentials|authentication|encryption|encrypted|cryptograph\w*|security|certificates?|privacy|keyring|firewall|antivirus|malware|gpg|pgp|tls|ssl|kerberos|secrets?|vpn)\b)")},
        {"media", QRegularExpression(R"(\b(audio|video|sound|synthesizer|midi|codec[s]?|multimedia|music|playlist|media player|podcast\w*|dvd|mpeg|mp3|radio|webcam|movie[s]?|subtitles?|screencast|streaming|lv2)\b)")},
        {"creative", QRegularExpression(R"(\b(graphics|images?|drawing|photo\w*|painting|vector graphics|animation|3d model\w*|cad|rendering|svg|png|jpeg|raster|camera|screenshot\w*|wallpaper[s]?)\b)")},
        {"office", QRegularExpression(R"(\b(office|spreadsheets?|documents?|word processor|markdown|pdf|e-?books?|calendar|presentation[s]?|notes?|note.taking|personal information|accounting|invoices?|latex|typesetting|contact[s]?|imap|smtp|e?mail|todo|task management)\b)")},
        {"science", QRegularExpression(R"(\b(scien\w*|mathemat\w*|numerical|math|algebra|geometry|calculator|astronom\w*|statistic\w*|simulation|physics|chemistry|education\w*|learning|neural|machine learning|geographic\w*|gis|maps?|gps|biology|bioinformatics|llm[s]?|artificial intelligence)\b)")},
        {"server", QRegularExpression(R"(\b(database[s]?|sql|server[s]?|sqlite|hosting|container[s]?|virtualization|virtual machine[s]?|cloud|docker|kubernetes|cluster|hosting|web server|web application|monitoring system)\b)")},
        {"internet", QRegularExpression(R"(\b(internet|browser|web|network\w*|web browser|messag\w*|chat|irc|xmpp|voip|rss|bittorrent|torrent|download\w*|ftp|http[s]?|dns|dhcp|wireless|wifi|wi-fi|tcp|udp|ip[v46]*|ethernet|ssh|proxy|router|routing|remote desktop|bandwidth|web client)\b)")},
        {"system", QRegularExpression(R"(\b(kernel|initramfs|shell|drivers?|firmware|hardware|boot\w*|systemd|filesystem[s]?|file system|partition[s]?|disk[s]?|devices?|usb|bluetooth|cpu|gpu|power management|printer[s]?|printing|battery|laptop|sensors?|packages?|system monitor|daemon)\b)")},
        {"desktop", QRegularExpression(R"(\b(desktop|window manager|compositor|taskbar|panel|themes?|icons?|cursors?|launcher|wayland|x11|wm|terminal emulator|screensaver|plasma|extensions? for gnome)\b)")},
        {"libraries", QRegularExpression(R"(\b(librar(y|ies)|bindings?|runtime|toolkit|shared objects?|framework|wrapper)\b)")},
        {"dev", QRegularExpression(R"(\b(compiler|programming|developer[s]?|development|debug\w*|build system|source code|code editor|ide|sdk|git|version control|interpreter|scripting|assembler|parser|syntax|code generation|testing|formatter|linter|text editor|compiler[s]?|build tool|language server|editor|documentation generator)\b)")},
        {"modules", QRegularExpression(R"(\b(perl|ruby|lua|php|haskell|javascript|ocaml|rust|golang|java|module[s]?)\b)")},
        {"python", QRegularExpression(R"(\bpython[23]?\b)")}
    };
    for (const auto &rule : descriptions)
        if (rule.pattern.match(text).hasMatch()) return rule.id;
    if (group.contains("gnome")) return "desktop";
    return "utilities";
}
