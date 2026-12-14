#!/usr/bin/env bash
# Turn a fresh minimal Debian install into a full-screen browser kiosk.
# Usage (as root):  bash setup-kiosk.sh "http://<server>:<port>/<page>"
# Re-run any time to change the URL, or just edit /etc/kiosk/url and reboot.
set -euo pipefail

URL="${1:-}"
KIOSK_USER="kiosk"

if [[ $EUID -ne 0 ]]; then echo "Run as root (su - , then bash setup-kiosk.sh URL)"; exit 1; fi
if [[ -z "$URL" && ! -f /etc/kiosk/url ]]; then
  echo "Usage: bash setup-kiosk.sh \"http://<server>:<port>/<page>\""; exit 1
fi

echo "==> Installing packages"
export DEBIAN_FRONTEND=noninteractive
# On first boot apt-daily may hold the dpkg lock: wait for it rather than fail.
APT="apt-get -o DPkg::Lock::Timeout=600"
$APT update
$APT install -y --no-install-recommends \
  cage chromium fonts-dejavu-core curl ca-certificates \
  openssh-server unattended-upgrades dbus-user-session cron \
  sudo avahi-daemon

echo "==> Kiosk URL"
mkdir -p /etc/kiosk
[[ -n "$URL" ]] && echo "$URL" > /etc/kiosk/url
echo "    $(cat /etc/kiosk/url)"

echo "==> Kiosk user (no password, auto-login on tty1 only)"
id "$KIOSK_USER" &>/dev/null || useradd -m -s /bin/bash -G video,render,input,audio "$KIOSK_USER"
passwd -d "$KIOSK_USER" >/dev/null   # no password; SSH still refuses empty passwords

mkdir -p /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin $KIOSK_USER --noclear %I \$TERM
EOF

echo "==> Kiosk launcher"
cat > /usr/local/bin/kiosk-run <<'EOF'
#!/usr/bin/env bash
# Starts Chromium full-screen inside the cage compositor; restarts it if it ever exits.
URL="$(cat /etc/kiosk/url)"
while true; do
  # Wait (up to ~2 min) for the server so the screen doesn't boot to an error page.
  for i in $(seq 1 60); do curl -skf -o /dev/null --max-time 3 "$URL" && break; sleep 2; done
  rm -rf "$HOME/.config/chromium/Singleton"*
  # Normal (not incognito) profile so logins/cookies survive reboots; mark the last
  # session as clean so Chromium never shows a "Restore pages?" prompt.
  P="$HOME/.config/chromium/Default/Preferences"
  [ -f "$P" ] && sed -i 's/"exited_cleanly":false/"exited_cleanly":true/; s/"exit_type":"[^"]*"/"exit_type":"Normal"/' "$P"
  cage -s -- chromium \
    --kiosk --no-first-run --noerrdialogs --password-store=basic \
    --disable-session-crashed-bubble --disable-infobars \
    --disable-translate --disable-features=Translate,TranslateUI \
    --disable-pinch --overscroll-history-navigation=0 \
    --check-for-update-interval=31536000 \
    --autoplay-policy=no-user-gesture-required \
    --ozone-platform=wayland \
    "$URL"
  sleep 3
done
EOF
chmod 755 /usr/local/bin/kiosk-run

cat > "/home/$KIOSK_USER/.bash_profile" <<'EOF'
# Launch the kiosk only on the physical console (tty1), never over SSH.
if [[ "$(tty)" == "/dev/tty1" ]]; then exec /usr/local/bin/kiosk-run; fi
EOF
chown "$KIOSK_USER:$KIOSK_USER" "/home/$KIOSK_USER/.bash_profile"

echo "==> Never sleep, never blank"
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target >/dev/null
mkdir -p /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/kiosk.conf <<EOF
[Login]
HandlePowerKey=poweroff
HandleSuspendKey=ignore
HandleLidSwitch=ignore
IdleAction=ignore
EOF
if [[ -f /etc/default/grub ]] && ! grep -q consoleblank=0 /etc/default/grub; then
  sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 consoleblank=0"/' /etc/default/grub
  sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=1/' /etc/default/grub
  update-grub
fi

echo "==> Wi-Fi and Bluetooth permanently off (wired Ethernet only)"
# 'install ... /bin/false' stops the drivers loading even as a dependency of something else.
cat > /etc/modprobe.d/kiosk-no-wireless.conf <<EOF
blacklist iwlwifi
blacklist iwlmvm
blacklist cfg80211
blacklist mac80211
blacklist btusb
blacklist bluetooth
install iwlwifi /bin/false
install cfg80211 /bin/false
install btusb /bin/false
install bluetooth /bin/false
EOF
for svc in wpa_supplicant bluetooth; do
  systemctl disable "$svc" >/dev/null 2>&1 || true
  systemctl mask "$svc" >/dev/null 2>&1 || true
done
command -v update-initramfs >/dev/null && update-initramfs -u

echo "==> Automatic security updates + nightly reboot at 04:00"
cat > /etc/apt/apt.conf.d/20auto-upgrades <<EOF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
echo "0 4 * * * root /sbin/shutdown -r now" > /etc/cron.d/kiosk-reboot

echo "==> Tailscale (remote access from anywhere)"
# Installed and kept up to date here; joining the tailnet is one manual step (see below).
# DNS is left alone (--accept-dns=false) so the kiosk URL resolves via the local network.
if ! command -v tailscale >/dev/null; then
  . /etc/os-release
  curl -fsSL "https://pkgs.tailscale.com/stable/debian/$VERSION_CODENAME.noarmor.gpg" \
    -o /usr/share/keyrings/tailscale-archive-keyring.gpg
  curl -fsSL "https://pkgs.tailscale.com/stable/debian/$VERSION_CODENAME.tailscale-keyring.list" \
    -o /etc/apt/sources.list.d/tailscale.list
  $APT update
  $APT install -y tailscale
fi
systemctl enable tailscaled >/dev/null
if [[ -d /run/systemd/system ]] && tailscale status >/dev/null 2>&1; then
  tailscale set --auto-update >/dev/null 2>&1 || true
  echo "    Tailscale connected: $(tailscale ip -4 2>/dev/null)"
else
  echo "    Not joined yet. Over SSH run:  sudo tailscale up --hostname=$(hostname) --accept-dns=false"
  echo "    open the link it prints, then:  sudo tailscale set --auto-update"
fi

echo "==> SSH access"
# Admin = the user created in the Debian installer (first normal user, UID 1000).
ADMIN_USER="$(getent passwd 1000 | cut -d: -f1 || true)"
if [[ -n "$ADMIN_USER" ]]; then
  usermod -aG sudo "$ADMIN_USER"
  echo "    admin user: $ADMIN_USER (added to sudo)"
fi
mkdir -p /etc/ssh/sshd_config.d
{
  echo "PermitRootLogin no"
  echo "DenyUsers $KIOSK_USER"
  echo "PermitEmptyPasswords no"
  # Once an SSH key is installed for the admin, switch password logins off.
  if [[ -n "$ADMIN_USER" && -s "/home/$ADMIN_USER/.ssh/authorized_keys" ]]; then
    echo "PasswordAuthentication no"
    echo "    SSH key found: password logins disabled" >&2
  else
    echo "    No SSH key yet: password logins allowed (see README to add a key)" >&2
  fi
} > /etc/ssh/sshd_config.d/kiosk.conf
mkdir -p /run/sshd && sshd -t
# Key-only SSH: let the admin use sudo without a password, so remote admin works even if
# the password is lost. (Without a key, sudo keeps asking for the password.)
if [[ -n "$ADMIN_USER" && -s "/home/$ADMIN_USER/.ssh/authorized_keys" ]]; then
  echo "$ADMIN_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/kiosk-admin.tmp
  chmod 440 /etc/sudoers.d/kiosk-admin.tmp
  if visudo -cf /etc/sudoers.d/kiosk-admin.tmp >/dev/null; then
    mv /etc/sudoers.d/kiosk-admin.tmp "/etc/sudoers.d/$ADMIN_USER"
    echo "    sudo without password for $ADMIN_USER (SSH key login only)" >&2
  else
    rm -f /etc/sudoers.d/kiosk-admin.tmp
  fi
fi
systemctl enable ssh avahi-daemon >/dev/null
# During the automated Debian install this runs in a chroot with no systemd: skip live restarts.
if [[ -d /run/systemd/system ]]; then
  systemctl daemon-reload
  systemctl restart ssh
fi

echo
echo "SSH:  ssh ${ADMIN_USER:-<admin>}@$(hostname).local   or   ssh ${ADMIN_USER:-<admin>}@$(hostname -I | awk '{print $1}')"
echo "Done. Reboot to start the kiosk:  reboot"
echo "Change URL later: echo 'http://...' | sudo tee /etc/kiosk/url && sudo reboot"
echo "Get a console: Ctrl+Alt+F2 (log in as your admin user)"
