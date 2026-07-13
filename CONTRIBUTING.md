# Contributing

Thanks for helping improve this workaround. Evidence from other ASUS ROG Zephyrus G14 GA403UM systems is especially useful because Bluetooth symptoms can originate in the kernel driver, firmware, BlueZ, PulseAudio, or an individual application.

## Before opening an issue

1. Update Ubuntu 22.04 and boot its latest supported HWE kernel.
2. Run `./scripts/diagnose.sh | tee bluetooth-diagnosis.txt` as the logged-in desktop user.
3. Identify the failing layer: controller detection, pairing, A2DP sink creation, silent output, application routing, or channel balance.
4. Search existing issues for the exact DMI model, USB ID, kernel, and symptom.
5. Review the report before attaching it. The script masks common MAC-address and user/host fields, but contributors remain responsible for removing other private data.

Do not attach private keys, authentication tokens, complete environment dumps, browser profiles, or unreviewed system logs.

## Useful issue information

- DMI product and board names
- Ubuntu release and kernel version
- Bluetooth USB VID:PID from `lsusb`
- BlueZ, PulseAudio, and `linux-firmware` package versions
- Secure Boot state
- Whether `/sys/class/bluetooth/hci0` exists
- Whether `modinfo -n btusb` selects the packaged module or an override
- Relevant sanitized `btusb`, `btmtk`, firmware, BlueZ, and PulseAudio messages
- Exact expected and observed behavior

## Pull requests

- Keep the driver workaround restricted to `GA403UM` and USB ID `0489:e11e` unless a separate, well-supported hardware path is added.
- Do not weaken the exact source-entry count, post-patch validation, ownership marker, native-support detection, or Secure Boot check.
- Do not commit generated `btusb.ko` binaries. The repository should contain only documentation and guarded source scripts.
- Preserve rollback support for every persistent file or override added by the installer.
- Use POSIX `sh` for shell scripts and Python 3 standard-library modules for the driver helper.
- Run the validation commands below before submitting:

```bash
sh -n scripts/diagnose.sh scripts/install.sh scripts/rollback.sh scripts/zz-btusb-mt7925-quirk
python3 -m py_compile scripts/install-btusb-mt7925-quirk
./scripts/diagnose.sh
```

Describe the tested hardware, Ubuntu release, kernel, Secure Boot state, and rollback result in the pull request.
