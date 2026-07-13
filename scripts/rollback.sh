#!/bin/sh
# Remove only files and module overrides owned by this workaround.

set -eu

if [ "$(id -u)" -eq 0 ]; then
    echo "Run this script as the logged-in desktop user, without sudo." >&2
    exit 1
fi

printf '%s\n' \
    "This removes the persistent PulseAudio rule, kernel hook, helper," \
    "and every btusb override carrying this tool's ownership marker."
printf 'Continue rollback? [y/N] '
read -r answer
case "$answer" in
    y|Y|yes|YES) ;;
    *)
        echo "Cancelled."
        exit 0
        ;;
esac

sudo rm -f /etc/pulse/default.pa.d/99-bluetooth-headphones.pa
sudo rm -f /etc/kernel/postinst.d/zz-btusb-mt7925-quirk
sudo rm -f /usr/local/sbin/install-btusb-mt7925-quirk

for marker in /lib/modules/*/updates/.btusb-mt7925-0489-e11e; do
    [ -e "$marker" ] || continue
    module_root=$(dirname "$(dirname "$marker")")
    kernel_version=$(basename "$module_root")
    echo "Removing owned override for $kernel_version"
    sudo rm -f "$module_root/updates/btusb.ko" "$marker"
    sudo depmod -a "$kernel_version"
done

if systemctl --user is-active pulseaudio.service >/dev/null 2>&1; then
    systemctl --user restart pulseaudio.service
fi

echo "Rollback completed. Reboot to unload a currently running patched btusb module."
