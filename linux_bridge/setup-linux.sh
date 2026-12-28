#!/usr/bin/env bash
# Run from the source tree or an extracted Linux release.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

as_root() {
    if (( EUID == 0 )); then
        "$@"
    else
        sudo -- "$@"
    fi
}

has_python() {
    command -v python3 >/dev/null && python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))'
}

install_packages() {
    local scope="$1"
    local -a manager tracking panels
    if command -v apt-get >/dev/null; then
        manager=(apt-get install)
        tracking=(python3)
        panels=(xvfb libx11-6 libxtst6 openbox)
    elif command -v dnf >/dev/null; then
        manager=(dnf install)
        tracking=(python3)
        panels=(xorg-x11-server-Xvfb libX11 libXtst openbox)
    elif command -v pacman >/dev/null; then
        manager=(pacman -S --needed)
        tracking=(python)
        panels=(xorg-server-xvfb libx11 libxtst openbox)
    else
        echo 'Install Python 3.8+ and any missing app-panel libraries with your package manager.' >&2
        return 1
    fi

    if [[ "$scope" == panels ]]; then
        as_root "${manager[@]}" "${tracking[@]}" "${panels[@]}"
    else
        as_root "${manager[@]}" "${tracking[@]}"
    fi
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
    as_root install -D -m 0644 -- "$rule" /etc/udev/rules.d/70-rayliminal.rules
    as_root udevadm control --reload-rules
    echo 'RayLiminal USB permissions installed. Unplug the glasses and reconnect them.'
}

case "${1:-}" in
    --check) check_dependencies; exit ;;
    --tracking) setup_tracking; exit ;;
    "") ;;
    *) echo "Usage: $0 [--check | --tracking]" >&2; exit 2 ;;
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
