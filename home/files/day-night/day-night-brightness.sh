#!/usr/bin/env bash
# day-night-brightness: fades every connected display with the sun at the Mac's current location.
# launchd runs it every 5 minutes. See docs/specs/2026-11-07-macos-day-night-automation-design.md
set -euo pipefail

: "${SUN_ELEVATION_AWK:?SUN_ELEVATION_AWK must name sun-elevation.awk}"
BD=${BETTERDISPLAY:-/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay}
STATE=${DAY_NIGHT_STATE:-$HOME/.local/state/day-night}
NOW=${DAY_NIGHT_NOW:-$(date +%s)}
BOOT=${DAY_NIGHT_BOOT:-$(sysctl -n kern.boottime | sed -E 's/.*sec = ([0-9]+).*/\1/')}
BUILTIN_FLOOR=0.01 # a MacBook backlight's dimmest lit step; 0 turns it off
export TZ=UTC

log() { printf '%(%Y-%m-%dT%H:%M:%SZ)T %s\n' "$NOW" "$*"; }
differs() { awk -v a="$1" -v b="$2" -v t="$3" 'BEGIN { d = a - b; exit !(d > t || d < -t) }'; }
elevation() { awk -v epoch="$1" -v lat="$LAT" -v lon="$LON" -f "$SUN_ELEVATION_AWK"; }

umask 077
mkdir -p "$STATE"
chmod 700 "$STATE"

# Location: from the "Get Current Location" shortcut at most every 3 hours and after boot.
LAT='' LON='' FETCHED=0
[[ -s $STATE/location ]] && read -r LAT LON FETCHED < "$STATE/location"
if ((FETCHED < NOW - 10800 || FETCHED < BOOT)); then
  tmp=$(mktemp -d "$STATE/location.XXXXXX") # shortcuts will not write over an existing file
  line=''
  shortcuts run "Get Current Location" -o "$tmp/out" > /dev/null 2>&1 && line=$(cat "$tmp/out")
  if [[ $line =~ ^(-?[0-9]+(\.[0-9]+)?)\ (-?[0-9]+(\.[0-9]+)?)$ ]] &&
    awk -v a="${BASH_REMATCH[1]}" -v b="${BASH_REMATCH[3]}" 'BEGIN { exit !(a >= -90 && a <= 90 && b >= -180 && b <= 180) }'; then
    LAT=${BASH_REMATCH[1]} LON=${BASH_REMATCH[3]}
    printf '%s %s %s\n' "$LAT" "$LON" "$NOW" > "$tmp/location"
    mv "$tmp/location" "$STATE/location"
    rm -rf "$tmp"
  else
    rm -rf "$tmp"
    [[ -n $LAT ]] || { log "location: unavailable, displays unchanged"; exit 1; }
    log "location: shortcut failed, using cached"
  fi
fi

# Phase from the elevation now and in 10 minutes; the curve is linear from -6° to +3°.
read -r PHASE HALF FRAC < <(awk -v e="$(elevation "$NOW")" -v later="$(elevation $((NOW + 600)))" 'BEGIN {
  p = e >= 3 ? "day" : e <= -6 ? "night" : later > e ? "dawn" : "dusk"
  f = (e + 6) / 9; f = f < 0 ? 0 : f > 1 ? 1 : f
  print p, (p == "dawn" || p == "day") ? "light" : "dark", f }')
NEXT_FADE=$([[ $HALF == light ]] && echo dusk || echo dawn)

# Per display UUID: the last value set, and the half of the day a hand change paused it in.
# Only connected displays are kept, so a reconnected one is set at once.
declare -A LAST PAUSED SEEN
if [[ -s $STATE/displays ]]; then
  while IFS=$'\t' read -r uuid last paused; do LAST[$uuid]=$last PAUSED[$uuid]=$paused; done < "$STATE/displays"
fi

ids=$("$BD" get -identifiers) || { log "BetterDisplay: cannot list displays"; exit 1; }
list=$(printf '[%s]' "$ids" | jq -r '.[] | select(.deviceType == "Display")
  | [.UUID, .tagID, .name, (.registryLocation // "" | test("/disp0@"))] | @tsv' 2>&1) ||
  { log "BetterDisplay: unreadable display list"; exit 1; }
while IFS=$'\t' read -r uuid tag name builtin; do
  [[ -n $uuid ]] || continue
  SEEN[$uuid]=1
  floor=0
  [[ $builtin == true ]] && floor=$BUILTIN_FLOOR
  target=$(awk -v f="$floor" -v x="$FRAC" 'BEGIN { printf "%.2f", f + (1 - f) * x }')
  if ! cur=$("$BD" get -tagID="$tag" -hardwareBrightness 2>&1) || [[ ! $cur =~ ^[0-9.]+$ ]]; then
    log "$name: cannot read brightness: $cur"
    continue
  fi
  if [[ ${PAUSED[$uuid]:--} != - ]]; then
    [[ ${PAUSED[$uuid]} == "$HALF" ]] && continue
    PAUSED[$uuid]=-
  elif [[ -n ${LAST[$uuid]:-} ]] && differs "$cur" "${LAST[$uuid]}" 0.02; then
    PAUSED[$uuid]=$HALF
    log "$name: manual change, paused until $NEXT_FADE"
    continue
  fi
  if differs "$cur" "$target" 0.005; then
    if ! err=$("$BD" set -tagID="$tag" -hardwareBrightness="$target" 2>&1); then
      log "$name: cannot set brightness: $err"
      continue
    fi
    log "$name: $cur -> $target ($PHASE)"
  fi
  LAST[$uuid]=$target PAUSED[$uuid]=-
done <<< "$list"

tmp=$(mktemp "$STATE/displays.XXXXXX")
for uuid in "${!SEEN[@]}"; do
  if [[ -n ${LAST[$uuid]:-} ]]; then printf '%s\t%s\t%s\n' "$uuid" "${LAST[$uuid]}" "${PAUSED[$uuid]}"; fi
done | sort > "$tmp"
mv "$tmp" "$STATE/displays"
