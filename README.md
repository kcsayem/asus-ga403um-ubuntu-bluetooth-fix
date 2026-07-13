# Ubuntu 22.04 Bluetooth and headphone-audio fix for ASUS ROG Zephyrus G14 GA403UM

Community troubleshooting documentation and guarded helper scripts for Bluetooth USB device `0489:e11e` on the ASUS ROG Zephyrus G14 GA403UM.

> [!WARNING]
> This is an independent community workaround, not an ASUS, Canonical, Ubuntu, MediaTek, Sony, or Google project. Prefer a kernel with native hardware support. Read the safety notes before installing the kernel-module workaround.

The workaround, diagnosis, and persistence approach were found through an interactive troubleshooting session with OpenAI Codex, then validated on the hardware and software listed below. The repository owner reviewed the resulting commands, scripts, safety guards, and rollback procedure before publication.

This guide documents a tested recovery for the following machine and failure chain:

| Component | Tested value |
|---|---|
| Laptop | ASUS ROG Zephyrus G14 `GA403UM_GA403UM` |
| Mainboard | `GA403UM` |
| Ubuntu | Ubuntu 22.04.5 LTS (Jammy) |
| Kernel | Ubuntu HWE `6.8.0-124-generic` |
| Bluetooth USB device | Foxconn / Hon Hai, MediaTek, `0489:e11e` |
| Audio server | PulseAudio 15.99.1 |
| Headphones used for validation | Sony WH-1000XM5 over A2DP |
| Browser used for validation | Google Chrome / YouTube |

It covers three separate faults that can look like one Bluetooth problem:

1. Ubuntu sees USB device `0489:e11e`, but no usable Bluetooth controller appears.
2. The headphones connect and A2DP is selected, but the output is silent because Bluetooth absolute volume and PulseAudio disagree.
3. Test audio works, but Chrome remains attached to the laptop's analog sink.

Do not apply every fix blindly. Follow the diagnosis and stop as soon as your problem is resolved.

## Important safety notes

- The driver workaround in this repository is **only** for USB ID `0489:e11e` and the known MediaTek quirk entry described below.
- Prefer an Ubuntu kernel that supports the device natively. The binary-module workaround is a guarded last resort.
- The generated `btusb.ko` is unsigned. It will not load when Secure Boot or kernel signature enforcement rejects unsigned modules. Signing a locally modified module with an enrolled Machine Owner Key is safer than disabling Secure Boot.
- The installer refuses to modify a module unless it finds exactly one expected source entry. It also stops creating an override when a future kernel contains `0489:e11e` natively.
- Back up important work before changing kernel modules. Keep at least one known-good kernel in GRUB's **Advanced options for Ubuntu** menu.

## Repository contents

```text
.
├── .github
│   └── ISSUE_TEMPLATE
│       ├── bug_report.yml
│       └── config.yml
├── .gitignore
├── CONTRIBUTING.md
├── LICENSE
├── README.md
└── scripts
    ├── 99-bluetooth-headphones.pa
    ├── diagnose.sh
    ├── install-btusb-mt7925-quirk
    ├── install.sh
    ├── rollback.sh
    └── zz-btusb-mt7925-quirk
```

`diagnose.sh` is read-only. `install.sh` installs both persistent fixes after checking the model, USB ID, audio server, and Secure Boot state. `rollback.sh` removes only files marked as belonging to this workaround.

## Quick start

```bash
git clone https://github.com/kcsayem/asus-ga403um-ubuntu-bluetooth-fix.git
cd asus-ga403um-ubuntu-bluetooth-fix
./scripts/diagnose.sh | tee bluetooth-diagnosis.txt
```

Review the report and use the problem map below before running the installer. The diagnostic script automatically masks MAC addresses, the local hostname, and PulseAudio user fields, but you should still review the output before publishing it.

## 1. Capture a baseline

Run the included diagnostic script as your normal desktop user:

```bash
cd asus-ga403um-ubuntu-bluetooth-fix
./scripts/diagnose.sh | tee bluetooth-diagnosis.txt
```

The most important manual checks are:

```bash
cat /sys/class/dmi/id/product_name
cat /sys/class/dmi/id/board_name
lsb_release -ds
uname -r
lsusb | grep -i '0489:e11e'
rfkill list all
bluetoothctl show
pactl info
```

Expected hardware identification on the affected G14:

```text
ROG Zephyrus G14 GA403UM_GA403UM
GA403UM
ID 0489:e11e Foxconn / Hon Hai Wireless_Device
```

Interpret the results before changing anything:

| Observation | Likely layer | Go to |
|---|---|---|
| `lsusb` does not show `0489:e11e` | firmware, power, USB enumeration, or different hardware | Section 2 |
| `lsusb` shows it, but `bluetoothctl show` reports no controller | `btusb` binding/quirk or firmware | Section 3 |
| Controller and headphones connect, but no Bluetooth sink exists | PulseAudio Bluetooth package/profile | Section 4 |
| Bluetooth sink exists but is silent | profile, mute, or absolute-volume mismatch | Sections 4 and 5 |
| Test sound works but Chrome/YouTube does not | application stream routing or browser mute | Section 6 |
| Only one ear is heard | channel balance, source material, or incomplete test | Section 7 |

## 2. Start with supported, low-risk fixes

### 2.1 Update Ubuntu packages and firmware files

```bash
sudo apt update
sudo apt install --reinstall bluez linux-firmware pulseaudio pulseaudio-module-bluetooth usbutils mokutil
sudo apt full-upgrade
```

Reboot if a new kernel or firmware package was installed:

```bash
sudo reboot
```

After reboot, check again:

```bash
lsusb | grep -i '0489:e11e'
rfkill list all
bluetoothctl show
```

If Bluetooth is soft-blocked:

```bash
sudo rfkill unblock bluetooth
sudo systemctl restart bluetooth
```

If it is **hard blocked**, inspect the firmware/UEFI radio setting and the laptop's airplane-mode state. Software cannot clear a hardware block.

### 2.2 Check kernel and BlueZ logs

```bash
sudo journalctl -k -b --no-pager | grep -Ei 'bluetooth|btusb|btmtk|firmware|0489|e11e'
systemctl status bluetooth --no-pager
```

Treat a named missing firmware file differently from a missing USB ID. If the log names a missing file under `mediatek/` or another firmware directory, repair/update `linux-firmware` first. Do not patch `btusb` merely to hide a firmware error.

### 2.3 Check for native support before using the workaround

Install and boot the latest supported Ubuntu 22.04 HWE kernel first. Then verify whether the stock module works without an override:

```bash
modinfo -n btusb
lsusb -t
bluetoothctl show
```

If `modinfo -n btusb` points into `/lib/modules/.../kernel/drivers/bluetooth/`, `lsusb -t` reports `Driver=btusb`, and `bluetoothctl show` displays a controller, the kernel side is already working. Skip Section 3.2.

If `modinfo -n btusb` points into `/lib/modules/.../updates/btusb.ko`, a local override is already active.

## 3. Controller missing for USB `0489:e11e`

### 3.1 Why this happens on the tested kernel

The `0489:e11e` device identifies itself as a MediaTek Bluetooth USB function. In Ubuntu's tested 6.8 module, the `btusb` device table contains a nearby MediaTek entry for Foxconn/Hon Hai `0489:e113` with driver-info value `0x70`, but not the laptop's `0489:e11e` product ID.

Adding an ID through `/sys/bus/usb/drivers/btusb/new_id` is useful for generic USB drivers, but it does not attach that required per-device quirk value. On this machine, a quirk-aware entry was needed.

The included installer performs the narrow substitution below in a copy of the module's USB device table:

```text
0489:e113 with driver_info 0x70
       ↓
0489:e11e with driver_info 0x70
```

It never edits the packaged module in place. The override is installed as:

```text
/lib/modules/<kernel>/updates/btusb.ko
```

### 3.2 Check Secure Boot

```bash
mokutil --sb-state
```

If Secure Boot is enabled, stop here unless you understand local module signing and MOK enrollment. A modified module no longer has Ubuntu's valid signature. The included installer deliberately refuses this case.

The kernel documentation explains why a modified signed module must have its invalid signature removed and why restrictive signature enforcement rejects unsigned modules; see the references at the end.

### 3.3 Install the guarded persistent workaround

The simplest tested method is:

```bash
cd asus-ga403um-ubuntu-bluetooth-fix
./scripts/install.sh
```

The script:

1. Confirms model `GA403UM` and USB ID `0489:e11e`.
2. Refuses the driver workaround when Secure Boot is enabled.
3. Installs `/usr/local/sbin/install-btusb-mt7925-quirk`.
4. Builds a guarded override for the running kernel.
5. Installs `/etc/kernel/postinst.d/zz-btusb-mt7925-quirk`, so compatible future kernel package installations re-run the check.
6. Installs the PulseAudio drop-in from Section 5 when the active server is PulseAudio.
7. Restarts the user's PulseAudio service and restores a connected Bluetooth A2DP sink as the default.

The kernel hook never blocks an Ubuntu update. If the device table changes unexpectedly, it logs a warning and exits successfully rather than applying an unsafe patch.

Reboot after the first driver installation:

```bash
sudo reboot
```

### 3.4 Verify the controller after reboot

```bash
modinfo -n btusb
lsusb -t
rfkill list all
bluetoothctl show
sudo journalctl -k -b --no-pager | grep -Ei 'bluetooth|btusb|btmtk|firmware'
```

Expected signs of success:

- `modinfo -n btusb` returns `/lib/modules/$(uname -r)/updates/btusb.ko` until native support arrives.
- `lsusb -t` associates the Bluetooth function with `btusb`.
- `/sys/class/bluetooth/hci0` exists.
- `bluetoothctl show` displays a powered controller.
- `rfkill` shows Bluetooth neither soft- nor hard-blocked.

Pair the headphones through Ubuntu Settings, or use `bluetoothctl`:

```text
bluetoothctl
power on
agent on
default-agent
scan on
pair HEADPHONE_MAC
trust HEADPHONE_MAC
connect HEADPHONE_MAC
quit
```

Replace `HEADPHONE_MAC` with the address displayed by `scan on`. Do not copy another person's Bluetooth address.

## 4. Connected headphones but no Bluetooth output

### 4.1 Confirm which audio server is active

```bash
pactl info | grep -E 'Server Name|Server Version|Default Sink'
```

This guide's persistent audio configuration targets native PulseAudio 15.x, the configuration tested on Ubuntu 22.04. If the server name says **PulseAudio (on PipeWire)**, do not install the `.pa` drop-in; troubleshoot PipeWire/WirePlumber instead.

### 4.2 Confirm the Bluetooth packages and card

```bash
dpkg-query -W bluez pulseaudio pulseaudio-module-bluetooth
pactl list cards short
pactl list sinks short
```

The connected headset should create names similar to:

```text
bluez_card.AA_BB_CC_DD_EE_FF
bluez_sink.AA_BB_CC_DD_EE_FF.a2dp_sink
```

If the card exists but the sink does not, inspect available profiles:

```bash
pactl list cards
```

For music and video, select the high-quality A2DP profile:

```bash
pactl set-card-profile bluez_card.AA_BB_CC_DD_EE_FF a2dp_sink
```

Replace the example card name with the one on your system. HSP/HFP headset profiles prioritize microphone support and have much lower playback quality.

### 4.3 Set the Bluetooth sink as default

```bash
pactl list sinks short
pactl set-default-sink bluez_sink.AA_BB_CC_DD_EE_FF.a2dp_sink
pactl get-default-sink
```

PulseAudio's `module-default-device-restore` saves the selected default. Ubuntu's default configuration also loads `module-switch-on-connect`, which normally switches to newly connected Bluetooth/USB outputs.

## 5. A2DP sink exists but remains silent: absolute-volume workaround

### 5.1 Recognize this failure

Typical signs are:

- The headset reports connected and A2DP is selected.
- The PulseAudio sink is unmuted and has a reasonable volume.
- A stream is visibly playing into the Bluetooth sink.
- No sound is heard, or changing the Ubuntu volume does not match the headset's internal level.

Inspect the sink and active stream:

```bash
pactl list sinks
pactl list sink-inputs
```

### 5.2 Test the workaround for the current login

This briefly removes and recreates the Bluetooth audio card:

```bash
pactl unload-module module-bluez5-discover
pactl load-module module-bluez5-discover avrcp_absolute_volume=false
```

Reconnect the headphones if necessary, select A2DP, set the Bluetooth sink as default, and test again.

### 5.3 Make it persistent without editing the package's main file

Install the included drop-in:

```bash
sudo install -D -m 0644 \
  scripts/99-bluetooth-headphones.pa \
  /etc/pulse/default.pa.d/99-bluetooth-headphones.pa
systemctl --user restart pulseaudio.service
```

The drop-in is processed after `/etc/pulse/default.pa`. It unloads the default BlueZ discovery instance and recreates it with:

```text
avrcp_absolute_volume=false
```

This avoids modifying `/etc/pulse/default.pa`, so package updates can replace their own main configuration normally.

Verify it:

```bash
pactl list modules short | grep -E 'bluez5-(discover|device)'
```

Expected arguments include:

```text
module-bluez5-discover  avrcp_absolute_volume=false
module-bluez5-device    ... avrcp_absolute_volume=0
```

## 6. Test sound works, but Chrome/YouTube is silent

Changing the default sink does not always move an already-open application stream. Chrome may remain pinned to the laptop's analog sink until it is moved, restarted, or restored by PulseAudio.

First check YouTube itself:

- The video is playing, not paused.
- The YouTube speaker button is not muted.
- The tab and `youtube.com` are not muted in Chrome.
- Chrome has permission to play sound for the site.

Then play a video and inspect PulseAudio:

```bash
pactl list sinks short
pactl list sink-inputs
```

Find the sink input containing:

```text
application.name = "Google Chrome"
application.process.binary = "chrome"
```

Note its `Sink Input #NUMBER` and move it:

```bash
pactl move-sink-input NUMBER bluez_sink.AA_BB_CC_DD_EE_FF.a2dp_sink
```

Confirm that the same input now reports the Bluetooth sink's numeric index:

```bash
pactl list sink-inputs
```

PulseAudio's `module-stream-restore` normally remembers this application route. In the tested case, Chrome automatically returned to the Sony sink after PulseAudio was restarted.

If Chrome has no sink input at all while a video is supposedly playing, the page is paused/muted or Chrome has not opened an audio stream. Toggle play/pause or reload the tab before changing PulseAudio again.

## 7. Verify both stereo channels

Use a controlled left/right test at a safe volume:

```bash
pactl set-sink-volume @DEFAULT_SINK@ 50%
speaker-test -D pulse -c 2 -t wav -l 1
```

Let the command complete. It announces **Front Left** and then **Front Right**. Stopping it during the first announcement can be mistaken for a one-ear failure.

If only one side is heard after a complete test, inspect balance:

```bash
pactl list sinks | grep -A20 -F "Name: $(pactl get-default-sink)"
```

The front-left and front-right volumes should be equal and the balance should be `0.00`.

## 8. Reboot and update-persistence checks

After a normal reboot:

```bash
bluetoothctl show
pactl info | grep 'Default Sink'
pactl list modules short | grep 'module-bluez5-discover'
```

After Ubuntu installs a new kernel, inspect APT's terminal log and the selected module:

```bash
sudo grep -F 'btusb:' /var/log/apt/term.log | tail -n 20
modinfo -n btusb
```

You can manually validate a newly installed kernel before rebooting:

```bash
sudo /usr/local/sbin/install-btusb-mt7925-quirk NEW_KERNEL_VERSION
```

Replace `NEW_KERNEL_VERSION` with a directory name from `/lib/modules`, for example `6.8.0-125-generic`.

Possible messages:

| Message | Meaning |
|---|---|
| `installed guarded 0489:e11e override` | Known source pattern found; override created |
| `already supports 0489:e11e; no override needed` | Native support detected; local override removed if owned by this tool |
| `refusing to patch ... expected one ... found 0` | Kernel layout differs; nothing was changed |

The post-install wrapper converts the last condition into a warning and exits successfully, so it cannot abort an Ubuntu kernel package update.

## 9. Rollback

Run:

```bash
cd asus-ga403um-ubuntu-bluetooth-fix
./scripts/rollback.sh
```

The rollback script removes:

- `/etc/pulse/default.pa.d/99-bluetooth-headphones.pa`
- `/etc/kernel/postinst.d/zz-btusb-mt7925-quirk`
- `/usr/local/sbin/install-btusb-mt7925-quirk`
- `updates/btusb.ko` only for kernel directories containing this tool's ownership marker

It runs `depmod` afterward and restarts the user's PulseAudio service. Reboot to unload a currently running patched `btusb` module and return completely to the packaged driver.

## 10. If the fix does not apply

Do not weaken the guard or patch arbitrary bytes. Collect:

```bash
./scripts/diagnose.sh | tee bluetooth-diagnosis.txt
apt-cache policy bluez linux-firmware pulseaudio pulseaudio-module-bluetooth
```

When filing a bug, include:

- Exact DMI product and board names.
- `lsusb` ID and descriptive line.
- Ubuntu release and `uname -rmo` output.
- Whether Secure Boot is enabled.
- Whether `/sys/class/bluetooth/hci0` exists.
- Relevant `btusb`, `btmtk`, firmware, BlueZ, and PulseAudio log lines.
- Whether the problem is controller detection, pairing, A2DP silence, or one application's route.

The included diagnostic script masks MAC addresses, the local hostname, and PulseAudio user fields. Review every report before publishing it because other logs or third-party tools may contain additional identifying information.

## Contributing

Reproducible reports for other GA403UM units are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening an issue or pull request. Do not weaken the hardware, byte-pattern, or Secure Boot guards to make the script accept unrelated systems.

## License

The original documentation and helper scripts in this repository are released under the [MIT License](LICENSE). Linux, Ubuntu, ASUS, MediaTek, Sony, Google Chrome, and other referenced names and components retain their respective trademarks and licenses.

## References

- [Ubuntu: Bluetooth connection troubleshooting](https://help.ubuntu.com/stable/ubuntu-help/bluetooth-problem-connecting.html.en)
- [Ubuntu: checking whether USB wireless hardware is recognized](https://help.ubuntu.com/stable/ubuntu-help/net-wireless-troubleshooting-hardware-check.html.en)
- [Ubuntu Jammy `pactl(1)` manual](https://manpages.ubuntu.com/manpages/jammy/man1/pactl.1.html)
- [Ubuntu source package for Jammy's 6.8 HWE kernel](https://packages.ubuntu.com/source/jammy/linux-hwe-6.8)
- [Ubuntu Kernel documentation: obtaining the Jammy kernel source](https://documentation.ubuntu.com/kernel/how-to/source-code/obtain-kernel-source-git/)
- [Linux kernel documentation: module signing facility](https://www.kernel.org/doc/html/next/admin-guide/module-signing.html)
- [Official Linux Bluetooth tree example of adding an MT7925 VID/PID](https://kernel.googlesource.com/pub/scm/linux/kernel/git/bluetooth/bluetooth-next/%2B/refs/tags/for-net-next-2025-07-23)

## Tested result

On the machine listed at the top of this document, the final clean-start state was:

- `hci0` present and unblocked.
- Sony WH-1000XM5 connected with the A2DP sink.
- `module-bluez5-discover avrcp_absolute_volume=false` loaded from the drop-in.
- Bluetooth A2DP sink saved as the PulseAudio default.
- Chrome stream unmuted, stereo, and automatically restored to the Bluetooth sink after a PulseAudio restart.
- Both left and right channels passed a complete `speaker-test` cycle.
- A simulated kernel package post-install callback recreated and validated the guarded `btusb` override.
