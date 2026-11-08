#!/usr/bin/env zsh
# Builds the real set-default-browser and checks its refusals. A real switch shows a macOS
# prompt and changes the user's browser, so that path stays a manual check.
# See docs/specs/2026-11-07-macos-day-night-automation-design.md

REPO="${0:A:h}/../.."
FAILS=0

[[ $(uname) == Darwin ]] && command -v swiftc >/dev/null || { echo "not macOS with swiftc — skipping"; exit 0; }

die() { echo "  FAIL [$1]: $2"; FAILS=1 }

D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
swiftc -O -o "$D/set-default-browser" "$REPO/home/files/day-night/set-default-browser.swift" \
  || { echo "FAILED: set-default-browser does not compile"; exit 1; }

echo "--- usage exits 64 without exactly one argument"
for args in "" "a b"; do
  "$D/set-default-browser" ${=args} 2>/dev/null; rc=$?
  [[ $rc == 64 ]] || die usage "exited $rc with arguments '$args'"
done

echo "--- an unknown bundle id exits 1 and names it"
err=$("$D/set-default-browser" invalid.example.none 2>&1); rc=$?
[[ $rc == 1 ]] || die unknown-rc "exited $rc"
[[ $err == "set-default-browser: no app for invalid.example.none" ]] || die unknown-msg "said '$err'"

[[ $FAILS == 0 ]] && echo "OK: set-default-browser" || { echo "FAILED: set-default-browser"; exit 1 }
