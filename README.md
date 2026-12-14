# chromebox-kiosk

Turn an old ASUS Chromebox into a **single-page, full-screen browser kiosk** running Debian.
Power on, and it boots straight into one web page. No ChromeOS, no desktop, no keyboard needed
day-to-day.

It was built to drive the entrance screen of a badminton club (a [Hello Club](https://helloclub.com)
kiosk page), but it works with any URL: dashboards, signage, check-in screens, scoreboards.

- **Unattended install**: prepare a USB stick on Windows, plug it in, power on, walk away.
- **Locked down**: Chromium in the [`cage`](https://github.com/cage-kiosk/cage) Wayland
  compositor, an auto-login user with no password and no SSH access, and key-only SSH for the admin.
- **Keeps itself running**: restarts the browser if it crashes, waits for the server at boot,
  never sleeps or blanks, installs security updates daily, and reboots nightly at 04:00.
- **Remote admin**: SSH and (optionally) [Tailscale](https://tailscale.com).

> **Tested on:** ASUS Chromebox 3 (board `TEEMO`) with Debian 13 "trixie".
> Steps 1–3 (firmware) are specific to Chromeboxes. Steps 4 and 5 should work on any x86-64 PC
> that boots UEFI. Other boxes are untested: issues and pull requests are welcome.

> ⚠️ **Flashing firmware is the one risky step**, and step 4A **erases the internal disk**.
> Follow the steps exactly, and don't cut power mid-flash.

## Contents
- [You need](#you-need)
- [1. Remove the write-protect screw](#1-remove-the-write-protect-screw)
- [2. Enter Developer Mode](#2-enter-developer-mode-chromeos)
- [3. Flash MrChromebox UEFI firmware](#3-flash-mrchromebox-uefi-firmware)
- [4A. Unattended install (recommended)](#4a-unattended-install-recommended)
- [4B. Manual install (fallback)](#4b-manual-install-fallback)
- [5. Run the kiosk setup (manual install only)](#5-run-the-kiosk-setup-manual-install-only)
- [What the setup does](#what-the-setup-does)
- [Day-to-day admin](#day-to-day-admin)
- [Troubleshooting](#troubleshooting)

## You need
- A Chromebox supported by [MrChromebox's UEFI Full ROM firmware](https://docs.mrchromebox.tech/docs/supported-devices.html)
- A USB keyboard and an HDMI screen (for the firmware steps only)
- **Wired Ethernet with internet access.** The kiosk is wired-only by design (see [Wi-Fi](#wi-fi-and-bluetooth)).
- A USB stick of 2 GB or more
- A small Phillips screwdriver
- A Windows PC to prepare the USB stick (for step 4A). [Git for Windows](https://git-scm.com/download/win)
  is needed, for `openssl`.

## 1. Remove the write-protect screw
1. Unplug the power. Peel off the rubber feet on the bottom, remove the 4 screws, and lift the base.
2. Find the write-protect (WP) screw. On the Chromebox 3 it's in the corner next to the RAM
   slots: see [MrChromebox's photo](https://docs.mrchromebox.tech/images/wp/fizz_wp.jpg). For
   other boards, follow the "screw" link in the WP column of the
   [supported devices table](https://docs.mrchromebox.tech/docs/supported-devices.html)
   (more in [Disabling Firmware Write Protection](https://docs.mrchromebox.tech/docs/firmware/wp/disabling.html)).
3. Remove it. You do **not** need to put it back. Close the case.

## 2. Enter Developer Mode (ChromeOS)
1. Hold **Recovery** (the pin-hole button on the back; use a paper clip) and press **Power**.
2. At the recovery screen press **Ctrl+D**, then confirm (on Chromeboxes, press the Recovery button again).
3. It wipes and reboots (5–10 min). At the "OS verification is off" screen press **Ctrl+D**.
4. Go through ChromeOS setup only as far as the login screen (connect to the network).

> If an organisation enrolled or manages the box, Developer Mode is blocked. It must be
> unenrolled first.

## 3. Flash MrChromebox UEFI firmware
1. At the login screen press **Ctrl+Alt+F2** (the "→" / F2 key) and log in as `chronos` (no password).
2. Run:
   ```
   cd; curl -LO mrchromebox.tech/firmware-util.sh && sudo bash firmware-util.sh
   ```
3. Choose **Install/Update UEFI (Full ROM) Firmware**.
4. When it offers to **back up the stock firmware, say yes**, save it to a USB stick, and keep it.
   You need it to go back to ChromeOS.
5. Let it finish, then power off.

## 4A. Unattended install (recommended)
You don't need the keyboard or screen from here on.

1. Download the **Debian 13 netinst amd64** ISO from [debian.org](https://www.debian.org/distrib/netinst).
2. Write it to the USB stick in one of these two ways:
   - **Rufus**: partition scheme **GPT**, target **UEFI**, file system **FAT32**. When Rufus
     asks, choose **ISO Image mode** (not DD).
   - **Or the included script** (run PowerShell as Administrator; find the disk number with `Get-Disk`):
     ```
     powershell -ExecutionPolicy Bypass -File autoinstall\write-usb.ps1 -DiskNumber 3 -Iso C:\path\to\debian-13.x.x-amd64-netinst.iso
     ```
3. (Optional, recommended) Create an SSH key once with `ssh-keygen -t ed25519`. If you have one,
   the kiosk gets key-only SSH logins.
4. Prepare the stick (replace `E:` and the URL):
   ```
   powershell -ExecutionPolicy Bypass -File autoinstall\prepare-usb.ps1 -Drive E: -Url "http://192.168.1.20:8000/screen"
   ```
   It asks for the admin password, then adds an auto-install entry to the stick's boot menu.
   The admin password is stored only as a SHA-512 hash. Options:

   | Option | Default | |
   |---|---|---|
   | `-Url` | (required) | the page the kiosk shows |
   | `-Hostname` | `kiosk` | network name of the box |
   | `-AdminUser` | `kioskadmin` | your SSH/sudo user (`admin` is reserved in Debian 13) |
   | `-KeyFile` | `~\.ssh\id_ed25519.pub` | one or more SSH public keys; files that exist are added |
   | `-TimeZone` | `Pacific/Auckland` | [tz database name](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones), e.g. `Europe/London` |
   | `-Locale` | `en_NZ.UTF-8` | e.g. `en_GB.UTF-8`, `en_US.UTF-8` |
   | `-Keymap` | `us` | console keyboard layout, e.g. `gb` |

5. Plug the stick and **Ethernet** into the Chromebox and power on. It boots the stick by itself,
   **wipes the internal disk**, and installs Debian (15–30 min).
6. It **powers off** when done. Remove the stick and power on. The first boot runs the kiosk setup
   (5–10 min, progress shown on screen; needs internet), then reboots into your page. If the setup
   fails it retries every minute and on every boot. The log is at `/root/setup-kiosk.log`.
7. SSH in with `ssh kioskadmin@<kiosk-ip>`.

If it hasn't powered off after about 45 minutes, connect a screen to see where it stopped, and
use 4B.

## 4B. Manual install (fallback)
1. Write the Debian 13 netinst ISO to USB (Rufus or balenaEtcher).
2. Boot the Chromebox with the stick in (press Esc at boot for the boot menu if needed).
3. Install with these choices:
   - Hostname: e.g. `kiosk`
   - Set a root password and create your **admin user** (not `admin`, which Debian reserves;
     e.g. `kioskadmin`). This is the user you SSH in with.
   - Use the entire disk.
   - **Software selection: untick everything except "SSH server" and "standard system utilities"**
     (no desktop environment).
4. Reboot, remove the stick, and log in as root (or run `su -`).

## 5. Run the kiosk setup (manual install only)
Copy `setup-kiosk.sh` onto the box (by USB stick, or `scp setup-kiosk.sh kioskadmin@<kiosk-ip>:`), then:
```
su -
bash /home/kioskadmin/setup-kiosk.sh "http://<server>:<port>/<page>"
reboot
```
It boots straight into the page. The script is safe to re-run.

## What the setup does
`setup-kiosk.sh` does all of this; read it before you run it.

| | |
|---|---|
| `kiosk` user | auto-logs in on the screen (tty1) only; no password; SSH denied |
| `cage` + Chromium | one full-screen browser, no desktop; restarts if it exits |
| Waits for the server | up to ~2 min at boot, so you don't get an error page |
| Keeps logins | normal Chromium profile, so cookies and logins survive reboots; no "Restore pages?" prompt |
| No sleep, no blanking | suspend masked, console blanking off |
| Wired only | Wi-Fi and Bluetooth drivers blocked permanently |
| Security updates | `unattended-upgrades` daily |
| Nightly reboot | 04:00 local time, to clear memory leaks and stuck pages |
| SSH | root login off; with an SSH key installed: password logins off and passwordless `sudo` for the admin |
| Tailscale | installed and auto-updated; joining your tailnet is a manual step (below) |

### Wi-Fi and Bluetooth
The kiosk blocks Wi-Fi and Bluetooth on purpose: a wired kiosk has less to go wrong and less to
attack. The block is in `/etc/modprobe.d/kiosk-no-wireless.conf`. It lists the Intel `iwlwifi`
driver used by the Chromebox 3, so a box with a different Wi-Fi chip may need more drivers added.
To turn wireless back on, delete that file, unmask `wpa_supplicant`, run `update-initramfs -u`,
and reboot.

### Tailscale (optional)
To reach the kiosk from anywhere, over SSH run:
```
sudo tailscale up --hostname=$(hostname) --accept-dns=false
sudo tailscale set --auto-update
```
Open the link it prints, then disable key expiry for the device in the Tailscale admin console.
`--accept-dns=false` keeps the kiosk URL resolving through your local network.

## Day-to-day admin
| | |
|---|---|
| `ssh kioskadmin@<kiosk-ip>` | log in (Windows 10/11 has `ssh` built in) |
| `echo 'http://...' \| sudo tee /etc/kiosk/url && sudo reboot` | change the page |
| `sudo systemctl restart getty@tty1` | restart only the browser |
| `journalctl -b -u getty@tty1` | browser/kiosk logs |
| `sudo reboot` | restart the kiosk |
| Ctrl+Alt+F2 on a keyboard | local console (log in as the admin); Ctrl+Alt+F1 goes back to the kiosk |

`<hostname>.local` works on the same network segment (mDNS via Avahi), but not across VLANs.
Give the box a DHCP reservation and use its IP.

### Adding an SSH key later
If you installed without a key, add one from Windows and switch password logins off:
```
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh kioskadmin@<kiosk-ip> "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
```
Check that `ssh kioskadmin@<kiosk-ip>` now logs in without a password, **then** re-run
`sudo bash setup-kiosk.sh`. It sees the key and turns password logins off.

## Troubleshooting
- **Screen goes black now and then:** run [`tools/kiosk-watch.sh`](tools/kiosk-watch.sh) on the
  kiosk (as the admin, no root needed). It logs HDMI hotplug, display state, network drops, and the
  page's connections to the server, so you can tell whether the kiosk, the cable, or the screen is to blame.
- **Error page at boot:** the server took longer than 2 minutes to answer. Once the server is up,
  restart the browser with `sudo systemctl restart getty@tty1`, or reboot.
- **After a power cut:** check whether the box powers on by itself when power returns (pull the
  plug to test). If it doesn't, someone has to press the power button after an outage.
- **Back to ChromeOS:** flash the stock firmware backup from step 3 with MrChromebox's script,
  then use a ChromeOS recovery USB.

## Contributing
Bug reports and pull requests are welcome, especially reports of other Chromebox models that work.
Files that run on the kiosk must keep LF line endings (`.gitattributes` enforces this).

## Credits
- [MrChromebox](https://mrchromebox.tech) for the UEFI firmware and the firmware utility script
- [cage](https://github.com/cage-kiosk/cage), a Wayland kiosk compositor
- [Debian](https://www.debian.org)

## License
[MIT](LICENSE)
