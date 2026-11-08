# macOS Day/Night Automation — Design

**Date:** 2026-11-07
**Host:** `joel@macos` only

## Intent

Three things on the Mac follow the time of day or the active Focus, so Joel
stops fixing them by hand:

1. **Default browser follows Focus.** Links from messages open in Firefox during
   Work focus, where the work sign-ins live, and in Safari otherwise. Today a
   personal link often opens in Firefox under the work Google account. Safari
   is preferred out of work hours for battery life; during work the Mac is
   usually on mains power.
2. **Display brightness follows the sun.** The office has no blinds. In daylight
   every connected display must be at 100%. After dark, full brightness strains
   the eyes, so the displays fade down through dusk to 0% and fade back up
   through dawn.
3. **Night Shift runs sunset to sunrise.** This already works (see Current state);
   the only work is to confirm it on every display.

## Goals

1. When Work focus turns on, the default browser becomes Firefox. When Work
   focus turns off (to Personal focus or to no focus), it becomes Safari.
2. Every connected display — the two LG monitors today, the MacBook's built-in
   display, and any display connected later — is driven by one brightness curve.
3. The curve is computed each run from the sun's position at the Mac's current
   location, so it stays correct across seasons and when Joel travels.
4. A brightness that Joel sets by hand is left alone until the next fade starts.
5. Everything except the Shortcuts automations is declared in this repo and
   applied with `home-manager switch`.

## Non-goals

1. A link router app (Finicky, Velja and similar). Joel accepts one click on the
   macOS "Change default browser?" prompt per Focus change for now, and will
   revisit if it gets annoying.
2. Changing Night Shift's schedule, strength, or making it gradual.
3. Per-display brightness levels. All displays share one curve; the only
   difference is the built-in display's night floor (see Brightness).
4. Ambient-light sensing.
5. Linux hosts.

## Anti-goals (failure even if it technically works)

1. **Location in the repo.** The repo is public
   (https://github.com/joelstoddard/dotfiles). No coordinates, town names or
   cached location may be committed, logged to a tracked file, or baked into
   the Nix store. The location lives only in a local state file.
2. **Static sun times.** Sunrise and sunset must never be hard-coded or derived
   from a fixed place.
3. **Fighting Joel.** The job must never undo a brightness Joel just set.
4. **Silent failure.** If the job cannot get a location or cannot reach a
   display, it logs why. It does not guess a location.
5. **Location sent off the machine.** No IP geolocation or other network service.

## Current state (checked 2026-11-07, read only)

1. Default browser for `http`/`https`: Firefox (`org.mozilla.firefox`).
2. BetterDisplay 5.1.1 is installed and running. Its CLI works:
   `/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay get -identifiers`
   lists both monitors; `get -tagID=<n> -hardwareBrightness` returns `1.0` for both.
   Setting `-hardwareBrightness=0.9` and back to `1.0` worked on the LG SDQHD
   (tag 17), so both monitors accept DDC brightness.
3. Displays: LG ULTRAGEAR (2560×1440, main) and LG SDQHD (2560×2880). The MacBook
   lid was closed, so the built-in display was not listed.
4. Night Shift: enabled, schedule "Sunset to Sunrise", active at 22:10, strength
   0.73 (read with `CBBlueLightClient.getBlueLightStatus:`).
5. Focus configuration under `~/Library/DoNotDisturb/DB/` needs Full Disk Access
   to read. The design does not read it.
6. `/usr/bin/shortcuts` exists. Homebrew is installed. No `defaultbrowser`,
   `nightlight` or link-router tool is installed.

## Design

### 1. Default browser

1. **`set-default-browser <bundle-id>`** — a small Swift command that calls the
   Apple API `NSWorkspace.setDefaultApplication(at:toOpenURLsWithScheme:)` for
   `http` and `https`. It exits non-zero with a message if the bundle id has no
   installed app. Built at activation with `/usr/bin/swiftc`, the same way
   `home/claude.nix` builds Claude Notify, and placed on `PATH`.
2. **Two Shortcuts personal automations**, created by hand (macOS stores them
   outside any config file):
   1. "When Work turns on" → Run Shell Script `set-default-browser org.mozilla.firefox`.
   2. "When Work turns off" → Run Shell Script `set-default-browser com.apple.Safari`.

   Both use the command's absolute path, because Shortcuts runs shell scripts
   with a minimal `PATH`, and both are set to run without asking.
3. macOS shows its "Change default browser?" prompt after each call. Joel clicks
   once. This is accepted, not a bug.
4. Known gap: links already open in the old browser stay there.

### 2. Location

1. **A "Get Current Location" shortcut**, created by hand: Get Current Location →
   output latitude and longitude as one line, `<lat> <lon>` in decimal degrees.
   The Shortcuts app holds the Location Services permission, so no new
   permission is granted to anything this repo builds.
2. The brightness job runs it with `shortcuts run "Get Current Location"` at most
   once every 3 hours and on its first run after login.
3. On success it writes `<lat> <lon>` to `~/.local/state/day-night/location`
   (directory 700, file 600). On failure it logs the error and keeps using the
   last cached value. With no cached value it logs an error and leaves every
   display unchanged.

### 3. Brightness

1. **Launchd agent** declared with Home Manager's `launchd.agents`, macOS only.
   It runs every 5 minutes and at load. Launchd runs a missed interval after
   wake, so the displays catch up after sleep.
2. **Sun position.** Each run computes the sun's elevation for the current time
   and cached location with the NOAA solar-position equations. No sunrise or
   sunset time is stored.
3. **Curve.** Target brightness is linear in sun elevation:
   1. elevation ≥ +3° → 100%;
   2. elevation ≤ −6° (end of civil twilight) → 0%;
   3. between → linear.

   The built-in display never goes below its lowest lit level, because 0% can
   turn its backlight off. The builder finds that level on the Mac and records
   it in the code with the reason. Its curve runs from that floor to 100%.

   At 50° N in November, +3° is about 25 minutes before sunset and −6° about
   40 minutes after. In high-latitude summers the sun may never reach −6°; the
   displays then stay part-bright all night, which is the correct reading of
   "dark".
4. **Phases.** `day` (100%), `dusk` (falling), `night` (0%), `dawn` (rising).
   Dusk and dawn are told apart by whether the elevation is falling or rising.
5. **Displays.** Each run lists displays with
   `BetterDisplay get -identifiers` and filters `deviceType == "Display"`.
   For each display, keyed by its `UUID`:
   1. External displays are set with `-hardwareBrightness` (DDC).
   2. The built-in display is also set with `-hardwareBrightness`, its backlight.
      `-brightness` is a combined value that adds software dimming.
   3. A display that cannot be read or set is logged and skipped; the others
      still run.
6. **Manual override.** State file `~/.local/state/day-night/displays` records,
   per UUID, the last value the job set and whether the display is paused.
   1. If the current brightness differs from the last value set by more than
      0.02, Joel changed it: mark the display paused and do not set it.
   2. The state records the half of the day the pause began in: `light`
      (`dawn`, `day`) or `dark` (`dusk`, `night`). A paused display resumes on
      the first run in the other half. This holds when the Mac sleeps through a
      whole fade: a pause at noon clears on the first run after dark, whether
      that run is at 17:00 or 22:00. A pause during the evening lasts until dawn.
   3. A display with no record (new or reconnected) is set to the target at once.
7. **Logging** to `~/Library/Logs/day-night-brightness.log`: one line per change
   or error, never the location.

### 4. Night Shift

No code. After `home-manager switch`, confirm by eye that Night Shift warms
both LG monitors and the built-in display after sunset. If an external monitor
is not warmed, record it as a finding; BetterDisplay's own colour settings are
the first suspect.

## Decisions made by Claude (Joel may reject)

1. Shortcuts automations trigger the browser switch, not a polling job.
2. A Swift command with the Apple API sets the browser, instead of Homebrew's
   `defaultbrowser`.
3. Location comes from a Shortcuts shortcut, cached for 3 hours. IP lookup and
   time-zone-only were rejected (network exposure, VPN skew; ~20 minutes error).
4. The curve uses sun elevation, +3° to −6°, linear.
5. A 5-minute run interval.
6. The brightness job is a bash script with the sun maths in awk, matching the
   repo's shell pattern. The bash file falls under the unit, coverage, mutation
   and shellcheck gates. The awk program does not: coverage counts it as one line
   and `test/coverage/mutants.awk` skips quoted text. The NOAA reference tests
   (within 0.1°) are its gate. Extending the shared tooling to awk is out of scope.
7. "Slightly dim the display on battery" is turned off too (Setup by hand, step 5).
   It causes the same false pause as automatic brightness.
8. State and logs live under `~/.local/state/day-night/` and `~/Library/Logs/`.

## Testing

1. Unit tests in `test/unit/`, with BetterDisplay and `shortcuts` replaced by
   stubs on `PATH`:
   1. Sun elevation matches NOAA reference values for fixed dates and places,
      within 0.1°.
   2. The curve gives 100%, 0% and midpoint values at the boundary elevations.
   3. Override: a hand change pauses the display; the pause clears on the first
      run in the other half of the day and not before, including after a run
      that skips a whole fade.
   4. A new display is set at once; a failing display does not stop the others.
   5. No cached location and a failing shortcut → no display is set, and an
      error is logged.
   6. The log never contains the coordinates.
2. Coverage and mutation floors for the new shell file, per `test/coverage.sh`
   and `test/mutate.sh`.
3. Manual checks on the Mac: the prompt appears and the browser switches on each
   Focus change; brightness changes at a forced elevation; Night Shift by eye.

## Setup by hand (once per Mac)

1. Create the "Get Current Location" shortcut. About 1 minute.
2. Create the two Work focus automations. About 3 minutes.
3. Run the location shortcut once by hand to grant Location Services to Shortcuts.
4. In System Settings → Displays, turn off "Automatically adjust brightness" for
   the built-in display. Otherwise the job reads each automatic change as a hand
   change and pauses.
5. In System Settings → Battery → Options, turn off "Slightly dim the display on
   battery", for the same reason.

## Left to the builder

1. The Home Manager module layout (a new `home/day-night.nix` is the expected
   shape) and how the BetterDisplay path is passed in.
2. The state-file format.
3. How the job tells the built-in display from external ones in the
   `get -identifiers` output.
