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
   `cd app; RELEASE=1 NO_OPEN=1 ./build.sh; ./make_dmg.sh; cd build; ditto -c -k --sequesterRsrc --keepParent Amazshot.app Amazshot.app.zip; shasum -a 256 Amazshot.app.zip`
   `RELEASE=1` signs with the self-signed **Amazshot Release** certificate (SHA-1
   `3052718293EFA51436BB5E3B2D985F767BC1DC62`, login keychain) and fails if it can't. `make_dmg.sh` refuses any
   other signature. Never ship an ad-hoc build: its designated requirement changes on every build, so macOS
   asks for Screen Recording again and the built-in updater refuses it.
   **The certificate must stay the same forever.** The designated requirement pins it, so a new certificate
   loses everyone's Screen Recording permission and breaks in-app updates. Keep a backup (`.p12` export,
   outside the repo).
2. Tag + push, then `gh release create vX.Y.Z app/build/Amazshot.app.zip app/build/Amazshot.dmg --title vX.Y.Z --notes "..."`.
   The site links `releases/latest/download/Amazshot.dmg`, so every release must carry a file with that exact name.
3. **Update the tap**: `version`, `sha256` in `Casks/amaz-shot.rb`. Commit + push there.
   The cask's `binary` stanza links `amazshot` to the app's executable.
   The app updates itself now, so the cask should carry `auto_updates true` (not added yet).
4. Add the release to `CHANGELOG.md` and to `docs/changelog.html`, and bump `softwareVersion` in the JSON-LD of `docs/index.html`.
5. Verify: `brew update; brew upgrade --cask amaz-shot; defaults read /Applications/Amazshot.app/Contents/Info.plist CFBundleShortVersionString`.

## Updates and permission setup

- **Updater** (`Updater`, `Core/Updates.swift`): checks `releases/latest` on launch and then once a day, downloads
  `Amazshot.app.zip`, checks the new bundle against the running app's own designated requirement, bundle id and
  the tag's version, then a `/bin/sh` helper swaps the bundle after the app quits and reopens it. Ad-hoc builds
  never install, they only show the release page. Test against a fake server with
  `defaults write com.djalma.amazshot updatesAPI http://127.0.0.1:8000/latest.json`.
- **Screen Recording setup** (`PermissionSetup`): the only permission the app needs (hotkeys use Carbon, no
  Accessibility). `amazshot://setup` opens it; `defaults write com.djalma.amazshot forcePermissionSetup -bool true`
  shows it even when the permission is granted.

## Website

`docs/` is served by GitHub Pages from `main`. English pages live in `docs/`, Brazilian Portuguese in
`docs/pt-br/`, generated by `python3 scripts/site_pt.py` from the English ones with a list of exact
replacements. After any change to `docs/index.html` or `docs/changelog.html`, add the matching pair and
run the script: it stops on any English text it can't find. Strings in `site.js`/`preview.js` go
through `t()` and the `PT` table in `site.js`. The English pages send visitors to `pt-br/` when the
browser language is Portuguese or the time zone is Brazilian, unless they picked a language
(`localStorage["amazshot-lang"]`).

Every page head carries its own title, description, canonical, hreflang (en, pt-BR, x-default) and Open Graph tags;
`site_pt.py` points the pt-BR copies at their own URLs, `pt_BR` locale and `-pt` Open Graph images. The images in
`docs/assets/og/` come from `swift scripts/make_og.swift`. Add any new public page to `docs/sitemap.xml`.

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
