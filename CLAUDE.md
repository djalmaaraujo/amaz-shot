# CLAUDE.md — Amazshot

Native macOS menu bar screenshot app: freeze-and-select capture, window capture, an
annotation editor, and uploads to an S3-compatible bucket. No Xcode project:
`app/build.sh` compiles `app/Sources/Core/*.swift` + `app/Sources/App/*.swift` with
`swiftc` into `Amazshot.app`.

- **Test:** `cd app && ./test.sh` (pure logic in `Sources/Core`, run as a standalone binary).
- **Build + run:** `cd app && ./build.sh` (`NO_OPEN=1` to skip launching).
- **Regenerate icons:** `cd app && swift make_icon.swift` (writes `AppIcon.icns`, `menubar-mark.png`, `../assets/icon.png`).

## Architecture

- `Sources/Core` — Foundation/CoreGraphics only, no AppKit. Geometry, `Annotation`
  model + hit testing, `Renderer` (draws annotations for both the canvas and the
  exported PNG), `History` (undo), `S3Signer`/`S3Config` (SigV4 by hand with
  CryptoKit), `AppSettings` (tolerant decoding), `URLCommand`. This is what the
  tests exercise; keep it free of AppKit.
- `Sources/App` — AppKit + SwiftUI. `CaptureController` drives a capture;
  `SelectionOverlay` is one borderless window per screen over a frozen
  ScreenCaptureKit image; `EditorWindow`/`CanvasView`/`EditorModel` are the editor;
  `Thumbnail`, `PinWindow`, `HUD` are floating panels; `Outputs` is the single place
  for copy/save/pin/upload/edit.
- **The `amazshot` command is the app binary itself.** `Main.swift` sees CLI
  arguments and runs `CLIClient` before `NSApplication` exists. The client sends
  `amazshot://agent/<action>?token=…` to its own bundle with `open -g -a`, and
  `AgentService` (inside the app) answers on the distributed notification
  `com.djalma.amazshot.agent.reply`. Captures run in the app, so only the app
  needs Screen Recording. Never touch `NSApplication`/`NSWorkspace` in the CLI
  path: LaunchServices would treat the CLI process as the running app.
- Annotation coordinates are image **points**, top-left origin. `CanvasView` and the
  export context are both y-down, so `Renderer` draws the same either way.

## Names and ids

- Repo, cask token, `brew install` slug: `amaz-shot`.
- Display name / `CFBundleName`: **Amazshot**. Executable + bundle: `Amazshot` / `Amazshot.app`.
- **Bundle id: `com.djalma.amazshot`.** The `UserDefaults` domain, the Keychain
  service (`s3-secret` account) and the cask's `zap` follow it. Changing it orphans
  everyone's settings and upload secret.

## Release checklist

Ships as a Homebrew cask in a **separate repo**:
`git@github.com:djalmaaraujo/homebrew-tap.git`, file `Casks/amaz-shot.rb`. The cask pins
`version` + `sha256`, so a GitHub release alone changes nothing for brew users.

1. Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `app/Info.plist`, then:
   `cd app; NO_OPEN=1 ./build.sh; ./make_dmg.sh; cd build; ditto -c -k --sequesterRsrc --keepParent Amazshot.app Amazshot.app.zip; shasum -a 256 Amazshot.app.zip`
   Build releases with the default ad-hoc identity (no `AMAZSHOT_SIGN_IDENTITY`).
2. Tag + push, then `gh release create vX.Y.Z app/build/Amazshot.app.zip app/build/Amazshot.dmg --title vX.Y.Z --notes "..."`.
   The site links `releases/latest/download/Amazshot.dmg`, so every release must carry a file with that exact name.
3. **Update the tap**: `version`, `sha256` in `Casks/amaz-shot.rb`. Commit + push there.
   The cask's `binary` stanza links `amazshot` to the app's executable.
4. Add the release to `CHANGELOG.md` and to `docs/changelog.html`.
5. Verify: `brew update; brew upgrade --cask amaz-shot; defaults read /Applications/Amazshot.app/Contents/Info.plist CFBundleShortVersionString`.

## Verifying UI changes

Screen Recording works from the terminal here, so:

- Launch the binary directly (`./build/Amazshot.app/Contents/MacOS/Amazshot &`) so it
  inherits the terminal's Screen Recording permission. Launching with `open` makes it
  its own TCC client, which an ad-hoc signature loses on every rebuild.
  `AMAZSHOT_SIGN_IDENTITY="Apple Development: …" ./build.sh` keeps the permission
  across local rebuilds.
- Drive it with `open "amazshot://capture/area"` (and the other links) plus synthetic
  `CGEvent`s posted to `.cgSessionEventTap` with a `.hidSystemState` source.
- `screencapture -x -o -l<windowID>` captures a single window. Never post ⌘W or other
  app-level shortcuts unless an Amazshot window is key: they go to the frontmost app.

## Gotchas learned the hard way

- **`NSHostingView` in a full-size-content titlebar respects the titlebar safe area**
  and pushes the toolbar down. The editor header uses `.ignoresSafeArea()` +
  `safeAreaRegions = []`.
- **A layer's own `contents` always renders under its sublayers.** The overlay puts
  the frozen image on a container view's layer and draws on a transparent subview.
- **SwiftUI `.onHover` never fires in a non-activating panel while the app is
  inactive.** The thumbnail uses an AppKit `NSTrackingArea` with `.activeAlways`.
- **ScreenCaptureKit window captures with the system shadow are scaled down** to fit
  the shadow into `contentRect`. Capture without it and add our own shadow
  (`Renderer.addingShadow`) to keep pixels 1:1.
- **Pixelate must use a block size in points, not relative to image size.** A
  relative size got weak enough after a crop to read the text back.
- **Clicking a non-activating panel leaves another app frontmost**, so keyboard
  shortcuts go there. Pins are regular panels that activate the app on click.
- **The URL handler must be registered in `applicationWillFinishLaunching`.** In
  `didFinishLaunching` the URL that launched the app is already gone, and a cold
  `amazshot capture …` times out.
- **Plain-HTTP uploads need `NSAllowsLocalNetworking`** (self-hosted MinIO on the LAN).
- **Finder actions are `NSServices` in `Info.plist`**, answered by `FinderService`. After changing them, run
  `lsregister -f` on the app and `/System/Library/CoreServices/pbs -flush`; test with `NSPerformService`.
