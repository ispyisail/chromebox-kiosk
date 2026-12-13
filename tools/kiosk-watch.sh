#!/usr/bin/env bash
# kiosk-watch.sh - log display (HDMI) and network events on the kiosk, to diagnose a
# screen that goes black. Needs no root: run it as the admin user over SSH.
#
#   nohup ./kiosk-watch.sh 3 >/dev/null 2>&1 &     # watch for 3 hours (default)
#   cat ~/kiosk-watch.log                          # read the log
#
# Logged (time to the millisecond), only when something changes:
#   UEVENT   kernel display hotplug event (cable/monitor dropped or re-synced)
#   DISPLAY  connector state: status/enabled/dpms + EDID checksum (monitor identity)
#   SOCKET   the page's live connection(s) to the kiosk server (reconnects show here)
#   PING     lost ping to the kiosk server
# If the screen goes black and none of these change, the kiosk kept sending a picture:
# look at the monitor/cable, or at what Chromium is drawing.
set -u
HOURS="${1:-3}"
LOG="$HOME/kiosk-watch.log"
SERVER="$(sed -E 's#^[a-z]+://([^/:]+).*#\1#' /etc/kiosk/url)"

log() { echo "$(date +%T.%3N) $*" >> "$LOG"; }

display_state() {
  local c st out=""
  for c in /sys/class/drm/card*-*/; do
    st="$(cat "$c/status")"
    [[ "$st" == connected ]] || continue
    out+="$(basename "$c") $st/$(cat "$c/enabled")/$(cat "$c/dpms") edid:$(md5sum < "$c/edid" | cut -c1-8) "
  done
  echo "${out:-NONE CONNECTED}"
}

# Kernel hotplug events for the display, in the background.
udevadm monitor --kernel --subsystem-match=drm 2>/dev/null | while read -r line; do
  [[ "$line" == KERNEL\[* ]] && log "UEVENT $line"
done &
UPID=$!
trap 'kill $UPID 2>/dev/null; pkill -P $$ 2>/dev/null' EXIT

log "start: watching ${HOURS}h (server $SERVER)"
last_d=""; last_s=""
end=$((SECONDS + HOURS * 3600))
while (( SECONDS < end )); do
  d="$(display_state)"
  [[ "$d" != "$last_d" ]] && log "DISPLAY $d"; last_d="$d"
  ping -c1 -W1 "$SERVER" >/dev/null 2>&1 || log "PING LOST $SERVER"
  s="$(ss -tnH state established dst "$SERVER" | awk '{print $3}' | sort | tr '\n' ' ')"
  [[ "$s" != "$last_s" ]] && log "SOCKET ${s:-NONE}"; last_s="$s"
  sleep 1
done
log "done"
