#!/usr/bin/env zsh
# Tests the sun-elevation awk program against NOAA's own calculator, then day-night-brightness
# against a fake BetterDisplay and a fake shortcuts command that keep display values in files.
# See docs/specs/2026-11-07-macos-day-night-automation-design.md

REPO="${0:A:h}/../.."
AWK_FILE="$REPO/home/files/day-night/sun-elevation.awk"
SCRIPT="$REPO/home/files/day-night/day-night-brightness.sh"
FAILS=0

die() { echo "  FAIL [$1]: $2"; FAILS=1 }

elevation() { awk -v epoch="$1" -v lat="$2" -v lon="$3" -f "$AWK_FILE" }

echo "--- sun elevation matches NOAA within 0.1°"
# Reference values from calcAzEl in https://gml.noaa.gov/grad/solcalc/ (main.js), read 2026-11-07.
while read -r name epoch lat lon ref; do
  out=$(elevation "$epoch" "$lat" "$lon")
  awk -v o="$out" -v r="$ref" 'BEGIN { d = o - r; exit !(o != "" && d <= 0.1 && d >= -0.1) }' \
    || die "noaa-$name" "got '$out', NOAA $ref"
done <<'EOF'
greenwich-summer-noon 1782043200 51.4769 0.0005 61.968
greenwich-winter-dusk 1797868800 51.4769 0.0005 -1.492
greenwich-winter-night 1797876000 51.4769 0.0005 -18.384
tromso-midsummer-midnight 1782082800 69.6492 18.9553 3.343
sydney-equinox 1773972000 -33.8688 151.2093 56.344
EOF

echo "--- elevation prints three decimals"
[[ $(elevation 1782043200 51.4769 0.0005) =~ '^-?[0-9]+\.[0-9]{3}$' ]] || die format "not %.3f"

# Greenwich, 2026-12-21 unless named otherwise; elevations from sun-elevation.awk.
NOON=1797854405      # 15.1°, day
DUSK=1797868800      # 16:00, -1.49° falling: target 0.50
DUSK2=1797869405     # 16:10, -2.85° falling: target 0.35
NIGHT=1797876000     # 18:00, -18.4°
LATE=1797890405      # 22:00, -53.9°
DAWN=1797926405      # 2026-12-22 08:00, -1.0° rising: target 0.56
GREENWICH="51.4769 0.0005"

setup() {  # → fakes in $D/bin, display values as $D/fake/tag-<n>, sets logged to $D/fake/log
  D=$(mktemp -d); mkdir "$D/bin" "$D/fake"; : > "$D/fake/log"
  cat > "$D/bin/BetterDisplay" <<'EOF'
#!/usr/bin/env bash
op=$1; shift; tag= key= val=
for a in "$@"; do
  case $a in
    -tagID=*) tag=${a#-tagID=} ;;
    -identifiers) key=identifiers ;;
    -hardwareBrightness) key=hw ;;
    -hardwareBrightness=*) key=hw; val=${a#*=} ;;
  esac
done
[[ -e $FAKE_DIR/fail-${tag:-identifiers} ]] && { echo "Failed." >&2; exit 1; }
[[ $op == set && -e $FAKE_DIR/failset-$tag ]] && { echo "Set failed." >&2; exit 1; }
case $op/$key in
  get/identifiers) cat "$FAKE_DIR/identifiers" ;;
  get/hw) cat "$FAKE_DIR/tag-$tag" 2>/dev/null || exit 1 ;;
  set/hw) echo "$val" > "$FAKE_DIR/tag-$tag"; echo "set $tag $val" >> "$FAKE_DIR/log" ;;
  *) exit 2 ;;
esac
EOF
  cat > "$D/bin/shortcuts" <<'EOF'
#!/usr/bin/env bash
echo call >> "$FAKE_DIR/shortcut-calls"
[[ $1 == run && $2 == "Get Current Location" && $3 == -o ]] || exit 2
[[ -e $4 ]] && exit 1  # the real command will not replace a file
[[ ${FAKE_SHORTCUT_RC:-0} == 0 ]] || exit "$FAKE_SHORTCUT_RC"
printf '%s\n' "$FAKE_LOCATION" > "$4"
EOF
  chmod +x "$D/bin/"*
  FAKE_LOCATION=$GREENWICH; FAKE_SHORTCUT_RC=0
  displays 18 17 4
}
cleanup() { rm -rf "$D" }

# displays <tag>... — the connected displays: 4 is built in, others external; each starts at 0.5
displays() {
  local t out=() reg
  for t in "$@"; do
    [[ -e $D/fake/tag-$t ]] || echo 0.5 > "$D/fake/tag-$t"
    if [[ $t == 4 ]]; then reg='IOService:\/AppleARMPE\/arm-io@10F00000\/AppleH16GFamilyIO\/disp0@0\/IOMobileFramebufferShim'
    else reg="IOService:\\/AppleARMPE\\/arm-io@10F00000\\/AppleH16GFamilyIO\\/dispext$t@0\\/IOMobileFramebufferShim"; fi
    out+=("{
  \"UUID\" : \"UUID-$t\",
  \"deviceType\" : \"Display\",
  \"name\" : \"Display $t\",
  \"registryLocation\" : \"$reg\",
  \"tagID\" : \"$t\"
}")
  done
  out+=('{
  "deviceType" : "DisplayGroup",
  "name" : "Default Group",
  "tagID" : "-1001"
}')
  print -r -- "${(j:,:)out}" > "$D/fake/identifiers"
}
val() { cat "$D/fake/tag-$1" }
calls() { [[ -e $D/fake/shortcut-calls ]] && wc -l < "$D/fake/shortcut-calls" | tr -d ' ' || echo 0 }
# run_at <epoch> [boot epoch] — one run of the job, output in $D/out, exit code in $RC
run_at() {
  FAKE_DIR="$D/fake" FAKE_LOCATION="$FAKE_LOCATION" FAKE_SHORTCUT_RC="$FAKE_SHORTCUT_RC" PATH="$D/bin:$PATH" \
    DAY_NIGHT_NOW="$1" DAY_NIGHT_BOOT="${2:-0}" DAY_NIGHT_STATE="$D/state" \
    BETTERDISPLAY="$D/bin/BetterDisplay" SUN_ELEVATION_AWK="$AWK_FILE" bash "$SCRIPT" > "$D/out" 2>&1
  RC=$?
}
expect() { [[ $(val "$2") == "$3" ]] || die "$1" "display $2 is '$(val "$2")', expected $3" }

echo "--- curve: 100% in day, 0 at night, midpoint at -1.5°"
setup
run_at $NOON; expect curve-day 18 1.00
grep -q 'Z Display 18: 0.5 -> 1.00 (day)$' "$D/out" || die curve-log "no change line: $(cat "$D/out")"
run_at $DUSK; expect curve-mid 18 0.50
run_at $NIGHT; expect curve-night 18 0.00
cleanup

echo "--- built-in never goes below its floor at night"
setup
run_at $NIGHT; expect builtin-floor 4 0.01; expect builtin-external 17 0.00
cleanup

echo "--- parses identifiers output with several displays and a DisplayGroup"
setup
run_at $NOON
[[ $(grep -c '^set ' "$D/fake/log") == 3 ]] || die parse "expected 3 sets: $(cat "$D/fake/log")"
grep -q -- '-1001' "$D/fake/log" && die parse "set the DisplayGroup"
cleanup

echo "--- manual change pauses until the other half"
setup
run_at $DUSK; echo 0.80 > "$D/fake/tag-18"
run_at $DUSK2; expect pause-dusk 18 0.80; expect pause-others 17 0.35
grep -q 'Display 18: manual change, paused until dawn' "$D/out" || die pause-log "no manual-change line: $(cat "$D/out")"
run_at $NIGHT; expect pause-night 18 0.80
run_at $DAWN; expect pause-dawn 18 0.56
cleanup

echo "--- pause clears after sleeping through a fade"
setup
run_at $NOON; echo 0.40 > "$D/fake/tag-18"
run_at $((NOON + 300)); expect sleep-paused 18 0.40
grep -q 'Display 18: manual change, paused until dusk' "$D/out" || die sleep-log "$(cat "$D/out")"
run_at $LATE; expect sleep-cleared 18 0.00
cleanup

echo "--- new display is set at once"
setup
displays 18; run_at $NOON
echo 0.30 > "$D/fake/tag-17"; displays 18 17
run_at $((NOON + 300)); expect new-display 17 1.00
cleanup

echo "--- a failing display does not stop the others"
setup
touch "$D/fake/fail-17"; run_at $NIGHT
expect failing-others 18 0.00; expect failing-builtin 4 0.01
grep -q 'Display 17' "$D/out" || die failing-log "no line for display 17: $(cat "$D/out")"
[[ $RC == 0 ]] || die failing-rc "exit $RC"
cleanup

echo "--- a refused change is logged and retried, not taken for a manual change"
setup
touch "$D/fake/failset-18"; run_at $NOON
grep -q 'Display 18: cannot set brightness: Set failed.' "$D/out" || die refused-log "$(cat "$D/out")"
rm "$D/fake/failset-18"; run_at $((NOON + 300)); expect refused-retry 18 1.00
cleanup

echo "--- an unreadable value is logged and the display left alone"
setup
echo "n/a" > "$D/fake/tag-17"; run_at $NOON
grep -q 'Display 17: cannot read brightness: n/a' "$D/out" || die unreadable-log "$(cat "$D/out")"
[[ $(val 17) == n/a ]] || die unreadable-set "set to $(val 17)"
cleanup

echo "--- BetterDisplay unavailable: exit 1 and logged"
setup
touch "$D/fake/fail-identifiers"; run_at $NOON
[[ $RC == 1 ]] || die no-bd-rc "exit $RC"
grep -q 'BetterDisplay: cannot list displays' "$D/out" || die no-bd-log "$(cat "$D/out")"
cleanup

echo "--- stops at once when the state directory cannot be made"
setup
touch "$D/state"; run_at $NOON
[[ $RC != 0 ]] || die bad-state-rc "exit 0"
grep -q 'location:' "$D/out" && die bad-state-continued "$(cat "$D/out")"
cleanup

echo "--- an existing state directory is made private"
setup
mkdir -m 755 "$D/state"; run_at $NOON
[[ $(ls -ld "$D/state") == drwx------* ]] || die private-dir "$(ls -ld "$D/state")"
cleanup

echo "--- a reconnected display is set at once, not paused"
setup
run_at $NOON; displays 18 4; run_at $((NOON + 300))
echo 0.30 > "$D/fake/tag-17"; displays 18 17 4; run_at $LATE
expect reconnected 17 0.00
grep -q 'Display 17: manual change' "$D/out" && die reconnected-paused "$(cat "$D/out")"
cleanup

echo "--- a display without a registry path is still set"
setup
python3 -c "import sys; p=sys.argv[1]; s=open(p).read(); open(p,'w').write(s.replace('\"registryLocation\" : \"IOService:\\\\/AppleARMPE\\\\/arm-io@10F00000\\\\/AppleH16GFamilyIO\\\\/dispext17@0\\\\/IOMobileFramebufferShim\",', ''))" "$D/fake/identifiers"
grep -q dispext17 "$D/fake/identifiers" && die no-registry-fixture "fixture still has a registry path"
run_at $NIGHT; expect no-registry 17 0.00; expect no-registry-others 18 0.00
cleanup

echo "--- an unreadable display list: exit 1 and logged"
setup
echo 'not json' > "$D/fake/identifiers"; run_at $NOON
[[ $RC == 1 ]] || die bad-list-rc "exit $RC"
grep -q 'BetterDisplay: unreadable display list' "$D/out" || die bad-list-log "$(cat "$D/out")"
cleanup

echo "--- only a DisplayGroup connected: nothing set, nothing logged"
setup
displays; run_at $NOON
[[ $RC == 0 && ! -s $D/out ]] || die no-displays "exit $RC: $(cat "$D/out")"
cleanup

echo "--- Tromsø midsummer midnight stays above the floor"
setup
FAKE_LOCATION="69.6492 18.9553"; run_at 1782082800; expect tromso 18 1.00
cleanup

echo "--- refreshes location when stale or after boot, not otherwise"
setup
run_at $NOON; [[ $(calls) == 1 ]] || die refresh-first "calls $(calls)"
run_at $((NOON + 300)); [[ $(calls) == 1 ]] || die refresh-fresh "calls $(calls)"
run_at $((NOON + 10801)); [[ $(calls) == 2 ]] || die refresh-stale "calls $(calls)"
run_at $((NOON + 10900)) $((NOON + 10850)); [[ $(calls) == 3 ]] || die refresh-boot "calls $(calls)"
cleanup

echo "--- rejects out-of-range or non-numeric shortcut output"
setup
run_at $NOON; cached=$(cat "$D/state/location")
for bad in "" "lat lon" "120 0" "0 200" "51.4 0.0 extra"; do
  FAKE_LOCATION=$bad; run_at $((NOON + 20000))
  [[ $(cat "$D/state/location") == "$cached" ]] || die "reject-$bad" "location became '$(cat "$D/state/location")'"
  grep -q 'location: shortcut failed, using cached' "$D/out" || die "reject-log-$bad" "$(cat "$D/out")"
done
[[ $(ls "$D/state") == $'displays\nlocation' ]] || die reject-tmp "left $(ls "$D/state")"
[[ $(ls -l "$D/state/location") == -rw-------* ]] || die reject-mode "$(ls -l "$D/state/location")"
[[ $(ls -ld "$D/state") == drwx------* ]] || die reject-dirmode "$(ls -ld "$D/state")"
cleanup

echo "--- no cache and failing shortcut: exit 1, no display set, error logged"
setup
FAKE_SHORTCUT_RC=1; run_at $NOON
[[ $RC == 1 ]] || die nocache-rc "exit $RC"
[[ -s $D/fake/log ]] && die nocache-set "$(cat "$D/fake/log")"
grep -q 'location: unavailable, displays unchanged' "$D/out" || die nocache-log "$(cat "$D/out")"
cleanup

echo "--- log never contains the coordinates"
setup
run_at $NOON; echo 0.5 > "$D/fake/tag-18"; run_at $((NOON + 300)); run_at $LATE
FAKE_LOCATION="x"; run_at $((LATE + 20000))
grep -qF -e 51.4769 -e 0.0005 "$D/out" && die no-coords "$(cat "$D/out")"
cleanup

echo "--- fails loudly without SUN_ELEVATION_AWK"
setup
FAKE_DIR="$D/fake" PATH="$D/bin:$PATH" DAY_NIGHT_NOW=$NOON DAY_NIGHT_BOOT=0 DAY_NIGHT_STATE="$D/state" \
  BETTERDISPLAY="$D/bin/BetterDisplay" bash "$SCRIPT" > "$D/out" 2>&1; RC=$?
[[ $RC != 0 ]] || die no-awk-rc "exit 0"
grep -q SUN_ELEVATION_AWK "$D/out" || die no-awk-log "$(cat "$D/out")"
cleanup

[[ $FAILS == 0 ]] && echo "OK: day-night-brightness" || { echo "FAILED: day-night-brightness"; exit 1 }
