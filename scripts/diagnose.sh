#!/bin/sh
# Read-only diagnostic report for the GA403UM Bluetooth/audio failure chain.

set -u

HOSTNAME_VALUE=$(hostname 2>/dev/null || true)
HOSTNAME_PATTERN=$(printf '%s' "$HOSTNAME_VALUE" | sed 's/\./\\./g')

section() {
    printf '\n===== %s =====\n' "$1"
}

sanitize() {
    sed -E \
        -e 's/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/XX:XX:XX:XX:XX:XX/g' \
        -e 's/^(User Name:).*/\1 [redacted]/' \
        -e 's/^(Host Name:).*/\1 [redacted]/' \
        | if [ -n "$HOSTNAME_PATTERN" ]; then
            sed -E "s/${HOSTNAME_PATTERN}/[redacted-host]/g"
        else
            cat
        fi
}

run() {
    printf '\n$'
    for argument in "$@"; do
        printf ' %s' "$argument"
    done
    printf '\n'
    "$@" 2>&1 | sanitize || true
}

section "DMI hardware identity"
for field in sys_vendor product_name product_version product_sku board_name; do
    path="/sys/class/dmi/id/$field"
    if [ -r "$path" ]; then
        printf '%s: ' "$field"
        sed -n '1p' "$path"
    fi
done

section "Ubuntu and kernel"
run lsb_release -a
run uname -rmo

section "USB Bluetooth hardware"
run lsusb
run lsusb -t
if lsusb | grep -qi '0489:e11e'; then
    run lsusb -v -d 0489:e11e
fi

section "Radio state"
run rfkill list all

section "Kernel driver"
run modinfo -n btusb
run modinfo -F vermagic btusb
run modinfo -F signer btusb
if [ -e /sys/class/bluetooth/hci0 ]; then
    printf '\n/sys/class/bluetooth/hci0: present\n'
else
    printf '\n/sys/class/bluetooth/hci0: missing\n'
fi

section "BlueZ controller and service"
if command -v timeout >/dev/null 2>&1; then
    run timeout 5 bluetoothctl show
else
    run bluetoothctl show
fi
run systemctl status bluetooth --no-pager

section "Installed packages"
run dpkg-query -W -f='${Package}\t${Version}\n' bluez linux-firmware pulseaudio pulseaudio-module-bluetooth

section "Audio server and routes"
run pactl info
run pactl list cards short
run pactl list sinks short
run pactl list sink-inputs short
run pactl list modules short

section "Relevant kernel log from this boot"
journalctl -k -b -o short-monotonic --no-pager 2>&1 \
    | grep -Ei 'bluetooth|btusb|btmtk|firmware|0489|e11e' \
    | tail -n 150 \
    | sanitize || true

section "Notes"
printf '%s\n' \
    "MAC addresses, the local hostname, and PulseAudio user fields were masked automatically." \
    "Review the complete output for other identifying information before publishing." \
    "Run this script as the logged-in desktop user so pactl can reach the user audio server."
