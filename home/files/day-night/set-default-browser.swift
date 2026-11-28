// set-default-browser <bundle-id>: makes that app the http and https handler. macOS asks the user to confirm.
// See docs/specs/2026-11-07-macos-day-night-automation-design.md
import AppKit

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("set-default-browser: \(message)\n".utf8))
  exit(1)
}

let args = CommandLine.arguments
guard args.count == 2 else { exit(64) }
guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: args[1]) else {
  fail("no app for \(args[1])")
}

Task {
  for scheme in ["http", "https"] {
    do {
      try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme)
    } catch {
      fail(error.localizedDescription)
    }
  }
  exit(0)
}
dispatchMain()
