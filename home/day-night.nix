# Fades display brightness with the sun and switches the default browser with Work focus.
# The Shortcuts parts (location shortcut, Focus automations) are made by hand.
# See docs/specs/2026-11-07-macos-day-night-automation-design.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  day-night-brightness = pkgs.writeShellApplication {
    name = "day-night-brightness";
    runtimeInputs = [
      pkgs.jq
      pkgs.gawk
    ];
    text = ''
      export SUN_ELEVATION_AWK=${./files/day-night/sun-elevation.awk}
    ''
    + builtins.readFile ./files/day-night/day-night-brightness.sh;
  };
  log = "${config.home.homeDirectory}/Library/Logs/day-night-brightness.log";
in
lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
  launchd.agents.day-night-brightness = {
    enable = true;
    config = {
      ProgramArguments = [ "${day-night-brightness}/bin/day-night-brightness" ];
      StartInterval = 300;
      RunAtLoad = true;
      StandardOutPath = log;
      StandardErrorPath = log;
    };
  };

  # Built with the system swiftc, as Claude Notify is in home/claude.nix; Shortcuts calls it by this path.
  home.activation.setDefaultBrowser = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if /usr/bin/xcode-select -p >/dev/null 2>&1; then
      run mkdir -p "$HOME/.local/bin"
      run /usr/bin/swiftc -O -o "$HOME/.local/bin/set-default-browser" ${./files/day-night/set-default-browser.swift}
    else
      warnEcho "No Command Line Tools, so set-default-browser is not built: run xcode-select --install"
    fi
  '';
}
