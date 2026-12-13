# ASUS Chromebox 3 → Debian kiosk for the Hello Club entrance screen

Goal: power on → boots straight into a full-screen browser showing the Hello Club kiosk screen
(`http://192.168.123.200`). No ChromeOS, no keyboard needed day-to-day.

Board: **TEEMO** (Intel Kaby Lake "Fizz" platform). MrChromebox supports **UEFI Full ROM** on it.
Hardware write-protect: **WP screw** (or SuzyQ cable, not needed).

> Flashing firmware is the one step with real risk. Follow it exactly and don't cut power mid-flash.

## You need
- USB keyboard (+ mouse helps), HDMI screen, wired Ethernet recommended
- USB stick ≥ 2 GB for Debian
- Small Phillips screwdriver

## 1. Remove the write-protect screw
1. Unplug power. Peel off the rubber feet on the bottom, remove the 4 screws, lift the base.
2. Find the WP screw (see `wp-screw-location.jpg`, from MrChromebox's docs — a
   screw sitting on a pad near the SPI flash chip, with a "WP" marking).
3. Remove it. You do **not** need to put it back. Close the case.

## 2. Enter Developer Mode (ChromeOS)
1. Hold **Recovery** (pin-hole button on the back, use a paper clip) and press **Power**.
2. At the recovery screen press **Ctrl+D**, then confirm (Recovery button again on Chromeboxes).
3. It wipes and reboots (~5–10 min). At the "OS verification is off" screen press **Ctrl+D**.
4. Do the ChromeOS setup just enough to reach the login screen (connect to network).

> If the box is enrolled/managed by an organisation, Developer Mode is blocked — it must be
> unenrolled first.

## 3. Flash MrChromebox UEFI firmware
1. At the login screen press **Ctrl+Alt+F2** (the "→" / F2 key), log in as `chronos` (no password).
2. Run:
   ```
   cd; curl -LO mrchromebox.tech/firmware-util.sh && sudo bash firmware-util.sh
   ```
3. Choose **Install/Update UEFI (Full ROM) Firmware**.
4. When it offers to **back up stock firmware, say yes** and save it to a USB stick — keep it.
5. Let it finish, then power off.

## 4A. Headless install (recommended — no keyboard/screen needed)
After step 3 the keyboard and screen can go. On your Windows PC:
1. Download **Debian 13 netinst amd64** and write it with **Rufus**: partition scheme **GPT**,
   target **UEFI**, file system **FAT32**. When Rufus asks, choose **ISO Image mode** (not DD).
2. (Optional, recommended) Create an SSH key once: `ssh-keygen -t ed25519`
3. Run (replace `E:` and the URL):
   ```
   powershell -ExecutionPolicy Bypass -File autoinstall\prepare-usb.ps1 -Drive E: -Url "http://<server>:<port>/tv"
   ```
   It asks for the admin password, then adds an auto-install entry to the stick's boot menu.
4. Plug the stick and **Ethernet** into the Chromebox and power on. It boots the stick by
   itself, wipes the internal SSD, installs Debian, and runs the kiosk setup. That takes 15–30 min.
5. It **powers off** when done. Remove the stick and power on. The first boot runs the kiosk
   setup (5–10 min, progress shown on screen; needs Ethernet with internet), then reboots by
   itself into the TV page. If the setup fails it retries every minute and on every boot.
   SSH in with `ssh -i ~/.ssh/id_claude_kiosk kioskadmin@<kiosk-ip>`. The setup log is at
   `/root/setup-kiosk.log`.

Notes: the installer uses wired Ethernet only (Wi-Fi is disabled during the install and
permanently afterwards). `admin` is a reserved name in Debian 13, so the default user is
`kioskadmin`. `.local` names don't cross VLANs: use the IP (give the box a DHCP reservation).

If it doesn't power off within about 45 minutes, connect a screen to see where it stopped.
After that, use 4B.

## 4B. Manual install (fallback)
1. On a PC, download **Debian 13 netinst amd64** (debian.org) and write it to USB
   (Rufus / balenaEtcher).
2. Boot the Chromebox with the stick in (Esc at boot for the boot menu if needed).
3. Install with these choices:
   - Hostname: e.g. `entrance-kiosk`
   - Set a root password and create your **admin user** (not `admin`, which Debian reserves; e.g. `kioskadmin`) (this is what you'll SSH in with)
   - Use entire disk
   - **Software selection: untick everything except "SSH server" and "standard system utilities"**
     (no desktop environment)
4. Reboot, remove the stick, log in as root (or `su -`).

## 5. Run the kiosk setup
Copy `setup-kiosk.sh` onto the box (USB stick, or `scp setup-kiosk.sh kioskadmin@entrance-kiosk:`), then:
```
su -
bash /home/<admin>/setup-kiosk.sh "http://<game-maker-server>:<port>/tv"
reboot
```
It boots straight into the TV page.

What the script sets up:
| | |
|---|---|
| `kiosk` user | auto-logs in on the screen only; no password |
| `cage` + Chromium | single full-screen browser, no desktop, restarts if it crashes |
| Waits for server | up to ~2 min at boot so you don't get an error page |
| No sleep / no blanking | suspend masked, console blanking off |
| Wired only | Wi-Fi and Bluetooth drivers blocked permanently; needs Ethernet |
| Security updates | unattended-upgrades daily |
| Nightly reboot | 04:00 — clears any memory leaks / stuck pages |
| SSH | for remote admin with your admin user; with an SSH key: key-only login and sudo without password |
| Tailscale | installed + auto-updated; join once with `sudo tailscale up --hostname=entrance-kiosk --accept-dns=false`, then disable key expiry in the admin console |
| Diagnostics | `tools/kiosk-watch.sh` logs HDMI hotplug/display state and network drops (for a screen that goes black) |

## SSH access
The script sets this up automatically:
- Log in from any PC on the same network: `ssh <admin>@entrance-kiosk.local` (or use the IP the script prints).
  Windows 10/11 has `ssh` built in — just run it in PowerShell.
- Your admin user gets `sudo`. Root login and the `kiosk` user are blocked over SSH.

**Recommended: switch to key login (no passwords over the network).** From your Windows PC:
```
ssh-keygen -t ed25519                       # once, accept defaults
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh <admin>@entrance-kiosk.local "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
```
Test that `ssh <admin>@entrance-kiosk.local` now logs in without a password, **then** re-run the
setup script (`sudo bash setup-kiosk.sh`) — it sees the key and turns password logins off.

Useful remote commands:
| | |
|---|---|
| `sudo reboot` | restart the kiosk |
| `echo 'http://...' \| sudo tee /etc/kiosk/url && sudo reboot` | change the page |
| `sudo systemctl restart getty@tty1` | restart just the browser |
| `journalctl -b -u getty@tty1` | browser/kiosk logs |

## Day-to-day
- **Change the URL:** `ssh kioskadmin@entrance-kiosk.local`, then `echo 'http://...' | sudo tee /etc/kiosk/url && sudo reboot`
- **Local console:** Ctrl+Alt+F2, log in as kioskadmin. Ctrl+Alt+F1 back to the kiosk.
- **Show a specific round:** use `/tv/<round_id>` as the URL.

## Tips
- Give the server (and the Chromebox) a **static IP / DHCP reservation** so the URL never changes.
- Check whether it powers on by itself when power is restored (test by pulling the plug).
  If not, it needs a press of the power button after an outage.
- Keep the stock firmware backup from step 3 in case you ever want ChromeOS back.
