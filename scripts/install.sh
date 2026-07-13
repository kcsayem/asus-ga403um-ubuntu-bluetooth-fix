#!/bin/sh
# Install the persistent controller and PulseAudio workarounds.
# Run this as the logged-in desktop user, not through sudo.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
MODE="${1:-full}"

case "$MODE" in
    full|--audio-only) ;;
    *)
        echo "Usage: $0 [--audio-only]" >&2
        exit 2
        ;;
esac

if [ "$(id -u)" -eq 0 ]; then
    echo "Run this script as the logged-in desktop user, without sudo." >&2
    echo "The script requests sudo only for the files that require it." >&2
    exit 1
fi

for command in sudo install pactl; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "Required command is missing: $command" >&2
        exit 1
    fi
done

MODEL=$(sed -n '1p' /sys/class/dmi/id/product_name 2>/dev/null || true)
BOARD=$(sed -n '1p' /sys/class/dmi/id/board_name 2>/dev/null || true)
KERNEL_VERSION=$(uname -r)

INSTALL_DRIVER=true
if [ "$MODE" = "--audio-only" ]; then
    INSTALL_DRIVER=false
fi

if [ "$INSTALL_DRIVER" = true ]; then
    case "$MODEL $BOARD" in
        *GA403UM*) ;;
        *)
            echo "Refusing driver workaround: this is not an ASUS GA403UM." >&2
            echo "Detected model: $MODEL; board: $BOARD" >&2
            exit 1
            ;;
    esac

    if ! command -v lsusb >/dev/null 2>&1 || ! lsusb | grep -qi '0489:e11e'; then
        echo "Refusing driver workaround: USB device 0489:e11e is not present." >&2
        exit 1
    fi

    if ! command -v mokutil >/dev/null 2>&1; then
        echo "mokutil is required to verify Secure Boot before modifying a module." >&2
        exit 1
    fi
    SECURE_BOOT=$(mokutil --sb-state 2>&1 || true)
    if printf '%s\n' "$SECURE_BOOT" | grep -qi 'enabled'; then
        echo "Secure Boot is enabled; refusing to install an unsigned module." >&2
        echo "Use a natively supported kernel, sign the module with an enrolled MOK," >&2
        echo "or run '$0 --audio-only' to install only the PulseAudio workaround." >&2
        exit 1
    fi
fi

AUDIO_SERVER=$(pactl info 2>/dev/null | sed -n 's/^Server Name: //p' | head -n 1)
INSTALL_AUDIO=true
case "$AUDIO_SERVER" in
    pulseaudio) ;;
    *)
        INSTALL_AUDIO=false
        echo "PulseAudio drop-in will be skipped; detected server: ${AUDIO_SERVER:-unknown}" >&2
        ;;
esac

printf '%s\n' \
    "Model: $MODEL" \
    "Board: $BOARD" \
    "Kernel: $KERNEL_VERSION" \
    "Audio server: ${AUDIO_SERVER:-unknown}" \
    "Install guarded btusb workaround: $INSTALL_DRIVER" \
    "Install PulseAudio absolute-volume workaround: $INSTALL_AUDIO"

printf 'Continue? [y/N] '
read -r answer
case "$answer" in
    y|Y|yes|YES) ;;
    *)
        echo "Cancelled."
        exit 0
        ;;
esac

if [ "$INSTALL_DRIVER" = true ]; then
    sudo install -D -m 0755 \
        "$SCRIPT_DIR/install-btusb-mt7925-quirk" \
        /usr/local/sbin/install-btusb-mt7925-quirk
    sudo /usr/local/sbin/install-btusb-mt7925-quirk "$KERNEL_VERSION"
    sudo install -D -m 0755 \
        "$SCRIPT_DIR/zz-btusb-mt7925-quirk" \
        /etc/kernel/postinst.d/zz-btusb-mt7925-quirk
fi

if [ "$INSTALL_AUDIO" = true ]; then
    sudo install -D -m 0644 \
        "$SCRIPT_DIR/99-bluetooth-headphones.pa" \
        /etc/pulse/default.pa.d/99-bluetooth-headphones.pa
    systemctl --user restart pulseaudio.service

    BT_SINK=$(pactl list sinks short 2>/dev/null \
        | awk '$2 ~ /^bluez_sink\./ && $2 ~ /\.a2dp_sink$/ {print $2; exit}')
    if [ -n "$BT_SINK" ]; then
        pactl set-default-sink "$BT_SINK"
        echo "Saved Bluetooth default sink: $BT_SINK"
    else
        echo "No connected A2DP sink found; connect the headphones and set it as default later."
    fi
fi

echo "Installation completed."
if [ "$INSTALL_DRIVER" = true ]; then
    echo "Reboot before evaluating controller detection with the new btusb override."
fi
