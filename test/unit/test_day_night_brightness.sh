#!/usr/bin/env zsh
# Tests the sun-elevation awk program against NOAA's own calculator.
# See docs/specs/2026-11-07-macos-day-night-automation-design.md

REPO="${0:A:h}/../.."
AWK_FILE="$REPO/home/files/day-night/sun-elevation.awk"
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

[[ $FAILS == 0 ]] && echo "OK: day-night-brightness" || { echo "FAILED: day-night-brightness"; exit 1 }
