#!/usr/bin/env bash
# Run from the source tree. The app also carries a copy for its own setup buttons.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

as_root() {
    if (( EUID == 0 )); then
        "$@"
    elif [[ "${RAYLIMINAL_GUI_SETUP:-}" == 1 ]]; then
        if ! command -p -v pkexec >/dev/null; then
            echo 'Graphical setup requires the polkit pkexec command.' >&2
            return 1
        fi
        local executable
        executable="$(command -p -v "$1")"
        shift
        command -p pkexec "$executable" "$@"
    else
        sudo -- "$@"
    fi
}

has_python() {
    command -v python3 >/dev/null && python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))'
}

install_packages() {
    local scope="$1"
    local -a manager tracking panels desktop_windows
    if command -v apt-get >/dev/null; then
        manager=(apt-get install)
        tracking=(python3)
        panels=(xvfb libx11-6 libxtst6 openbox)
        desktop_windows=(python3-gi gir1.2-gstreamer-1.0 gstreamer1.0-plugins-base gstreamer1.0-pipewire)
    elif command -v dnf >/dev/null; then
        manager=(dnf install)
        tracking=(python3)
        panels=(xorg-x11-server-Xvfb libX11 libXtst openbox)
        desktop_windows=(python3-gobject gstreamer1-plugins-base pipewire-gstreamer)
    elif command -v pacman >/dev/null; then
        manager=(pacman -S --needed)
        tracking=(python)
        panels=(xorg-server-xvfb libx11 libxtst openbox)
        desktop_windows=(python-gobject gst-plugins-base gst-plugin-pipewire)
    else
        echo 'Install Python 3.8+ and any missing app-panel libraries with your package manager.' >&2
        return 1
    fi

    if [[ "${RAYLIMINAL_GUI_SETUP:-}" == 1 ]]; then
        if [[ "${manager[0]}" == pacman ]]; then
            manager+=(--noconfirm)
        else
            manager+=(-y)
        fi
    fi

    case "$scope" in
        panels) as_root "${manager[@]}" "${tracking[@]}" "${panels[@]}" ;;
        desktop_windows) as_root "${manager[@]}" "${tracking[@]}" "${desktop_windows[@]}" ;;
        *) as_root "${manager[@]}" "${tracking[@]}" ;;
    esac
}

check_dependencies() {
    local helper="$script_dir/panel_host.py"
    if [[ ! -r "$helper" ]]; then
        echo 'Keep setup-linux.sh and panel_host.py in the same folder.' >&2
        return 2
    fi
    if ! has_python; then
        echo 'Missing: Python 3.8 or newer. The other dependencies require Python to check.'
        return 1
    fi
    local missing
    if missing="$(python3 "$helper" --check)"; then
        echo 'Linux app panel dependencies are ready.'
        return 0
    fi
    if [[ -n "$missing" ]]; then
        echo "Missing: $missing"
    else
        echo 'Could not check Linux app panel dependencies.' >&2
    fi
    return 1
}

setup_tracking() {
    local rule="$script_dir/70-rayliminal.rules"
    if [[ ! -r "$rule" ]] || ! command -v udevadm >/dev/null; then
        echo 'USB tracking setup requires the bundled 70-rayliminal.rules and udevadm.' >&2
        return 1
    fi
    if ! has_python; then
        install_packages tracking
        has_python || { echo 'Python 3.8 or newer is required for USB tracking.' >&2; return 1; }
    fi
    # One root command, so the password prompt appears once.
    as_root sh -c 'install -D -m 0644 -- "$1" /etc/udev/rules.d/70-rayliminal.rules && udevadm control --reload-rules' \
        rayliminal-setup "$rule"
    echo 'RayLiminal USB permissions installed. Unplug the glasses and reconnect them.'
}

setup_kwin_pointer() {
    local bundle="$1" version current plugin_dir
    version="$(cat -- "$bundle/kwin-version.txt")"
    current="$(kwin_wayland --version 2>/dev/null | awk '/^kwin / { print $2 }')"
    if [[ -z "$version" || "$version" != "$current" ]]; then
        echo "This pointer effect was built for KWin $version. Installed KWin version: ${current:-unknown}."
        return 1
    fi
    if command -v qtpaths6 >/dev/null; then
        plugin_dir="$(qtpaths6 --plugin-dir)"
    elif [[ "$(uname -m)" == x86_64 && -d /usr/lib/x86_64-linux-gnu/qt6/plugins ]]; then
        plugin_dir=/usr/lib/x86_64-linux-gnu/qt6/plugins
    else
        echo 'Could not find the Qt 6 plugin directory.'
        return 1
    fi
    as_root install -D -m 0644 -- "$bundle/rayliminal-pointer.so" "$plugin_dir/kwin/effects/plugins/rayliminal-pointer.so"
    kwriteconfig6 --file kwinrc --group Plugins --key rayliminal-pointerEnabled true
    gdbus call --session --dest org.kde.KWin --object-path /Effects \
        --method org.kde.kwin.Effects.loadEffect rayliminal-pointer >/dev/null
    if [[ "$(gdbus call --session --dest org.kde.KWin --object-path /Effects \
        --method org.kde.kwin.Effects.isEffectLoaded rayliminal-pointer)" != '(true,)' ]]; then
        echo 'KWin could not load the installed RayLiminal pointer effect. Check the KDE session log.' >&2
        return 1
    fi
    echo 'KDE spatial pointer installed and active.'
}

case "${1:-}" in
    --check) check_dependencies; exit ;;
    --tracking) setup_tracking; exit ;;
    --kwin-pointer) setup_kwin_pointer "${2:?Expected the effect bundle directory}"; exit ;;
    --desktop-windows)
        if ! has_python || ! python3 "$script_dir/desktop_window.py" --check; then
            install_packages desktop_windows
        fi
        python3 "$script_dir/desktop_window.py" --check
        echo 'Linux desktop window capture dependencies are ready.'
        exit ;;
    "") ;;
    *) echo "Usage: $0 [--check | --tracking | --desktop-windows | --kwin-pointer DIRECTORY]" >&2; exit 2 ;;
esac

if check_dependencies; then
    exit 0
else
    check_status=$?
    if (( check_status != 1 )); then
        exit "$check_status"
    fi
fi
install_packages panels
check_dependencies
