# AGENTS.md — Amazshot

Native macOS menu bar screenshot app: freeze-and-select capture, window capture, an
annotation editor, and uploads to an S3-compatible bucket. No Xcode project:
`app/build.sh` compiles `app/Sources/Core/*.swift` + `app/Sources/App/*.swift` with
`swiftc` into `Amazshot.app`.

- **Test:** `cd app && ./test.sh` (pure logic in `Sources/Core`, run as a standalone binary).
- **Build + run:** `cd app && ./build.sh` (`NO_OPEN=1` to skip launching).
- **Regenerate icons:** `cd app && swift make_icon.swift` (writes `AppIcon.icns`, `menubar-mark.png`, `../assets/icon.png`).

## Legal pages

When a change touches what Amazshot or Amazshot Cloud collects, stores, sends, charges, deletes or
promises (pricing, limits, retention, emails, devices, account deletion, third parties), update
`docs/terms.html` and `docs/privacy.html`, and their pt-BR pairs in `scripts/site_pt.py`, in the same
change, and bump their "Last updated" date. This also applies to behavior that lives in the
amazshot-cloud (backend) repo. Amazshot Cloud and this website are provided by Code Consultants
Tecnologia LTDA (CNPJ 10.264.565/0001-30); the desktop app is an independent MIT project, provided
as is. Keep that split in the legal text, and never name a person as the operator.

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
  for copy/save/pin/upload/edit. `CloudGate` (in `Outputs`) runs the Cloud checks
  before an upload.
- **The `amazshot` command is the app binary itself.** `Main.swift` sees CLI
  arguments and runs `CLIClient` before `NSApplication` exists. The client sends
  `amazshot://agent/<action>?token=…` to its own bundle with `open -g -a`, and
  `AgentService` (inside the app) answers on the distributed notification
  `com.djalma.amazshot.agent.reply`. Captures run in the app, so only the app
  needs Screen Recording. Never touch `NSApplication`/`NSWorkspace` in the CLI
  path: LaunchServices would treat the CLI process as the running app.
- Annotation coordinates are image **points**, top-left origin. `CanvasView` and the
  export context are both y-down, so `Renderer` draws the same either way.

## Amazshot Cloud

Optional paid hosting at `<username>.amazshot.cloud`, served by `https://api.amazshot.cloud`
(the backend lives in another repo). It is a subscription billed every 2 years.

- **Settings → Cloud** (`CloudSettingsView`, state in `CloudConnection`) shows the offer and
  the activation flow when the Mac is not linked, and the account when it is: pass status,
  "N of M links", the **Renew automatically** toggle (`POST /v1/me/renewal`), Manage Links…,
  Manage or cancel… and Open Dashboard (one-time URLs from `POST /v1/web-session`), Sign out.
  Settings → Upload only picks the destination and links to the Cloud tab.
- **Activation by email with PKCE.** The app makes a random verifier, sends its SHA-256
  challenge with the email to `POST /v1/activation/start`, then calls
  `POST /v1/activation/complete` with the verifier and either the token from the email link or
  the 6-digit code. The link opens `amazshot://cloud/activate?id=&t=`; a link whose `id` doesn't
  match the pending activation shows "This link was requested from another computer". The old
  device-code flow stays as "Link with a code instead".
- **Token:** Keychain, account `cloud-token`, service = the bundle id. `GET /v1/me` is cached in
  `UserDefaults` (`cloudAccount.v1`).
- **One computer at a time.** Activating another computer revokes this token, and every `/v1`
  call then answers 401 `signed_out`. `CloudClient` catches any 401 on a request that carried the
  current token and calls `CloudConnection.signedOut(token:)`: it deletes the token and the cached
  account, and the Cloud tab shows the "activated on another computer" notice. An upload that hits
  it fails with a HUD and opens the Cloud tab; it never retries. The app checks `/v1/me` at
  launch, when the network comes back (`NWPathMonitor`) and when the Cloud tab opens, at most
  every 10 min (`CloudSession`).
- **Cloud copy says "computer", not "Mac"** (Windows and Linux may come later). Non-Cloud copy
  keeps "Mac".
- **Link limit comes from the server** (`link_limit` in `/v1/me` and upload responses, default
  100). Never hard-code it. Past the limit an upload replaces the oldest link: the app asks first
  (`CloudGate`, "Don't ask again"), warns once at 90%, and the HUD says when a link was replaced.
  The CLI/agent path never asks; it prints a note on stderr (`AgentReply.notice`).
- **Prices come from `GET /v1/pricing`** (public). Render cache-first, never a placeholder:
  `SettingsStore.cloudPricing` loads the last answer from `UserDefaults` (`cloudPricing.v1`)
  before the first paint, and falls back to `CloudPricing.bundled` (the launch values) on a
  first run offline. The app refreshes at launch and at most every 6 h (also when the Cloud tab
  opens with an older cache), and only publishes a change when the values differ. The renewal
  line uses `renewal_price_cents` from `/v1/me`. Only `CloudPricing.bundled` may hold a number.
- **Cloud Links window** (`CloudLinksWindow`): list, Load more, copy/open/disable/enable/delete.
  The menu bar shows "Cloud Links…" when the Mac is linked.
- **`launcher_perk`** in `/v1/me` shows the "Launch supporter" badge in the Cloud tab and About
  (shine animation off under Reduce Motion). Nothing when false.
- **Site pricing:** `docs/` keeps the launch prices in the HTML. Elements with `data-price` are
  filled by `site.js` from `localStorage["amazshot-pricing"]` (before they show: a head script
  hides them only when the cached price differs from the HTML) and refreshed from `/v1/pricing`
  every 6 h. The JSON-LD `Offer` is static: edit it after March 31, 2027 or on any price change.

### Testing Cloud without production

- `defaults write <bundle id> cloudAPIBase http://127.0.0.1:8799` points the app at a fake
  server (`CloudAPI.overrideKey`). Delete the key afterwards.
- Don't test in the real app: it holds the user's real token. Copy `build/Amazshot.app`
  somewhere else, set its `CFBundleIdentifier` to `com.djalma.amazshot.dev` with PlistBuddy,
  re-sign ad hoc (`codesign --force --sign -`) and launch its binary directly. Its defaults
  domain and Keychain service follow the new bundle id, so the real settings and token stay
  untouched. Afterwards delete the dev defaults, the dev Keychain item and `lsregister -u` the copy.
- A small Python fake server that answers `/v1/me`, `/v1/images`, activation, renewal and
  web-session, with a control endpoint to set `active_links`/`pass_active`, covers every UI
  state. Seed the dev Keychain item with `security add-generic-password -s com.djalma.amazshot.dev
  -a cloud-token -w <token> -A`; without `-A`, macOS asks for the login password.
- `/v1/pricing` is public and read-only, so testing against production is fine.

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
   The cask's `binary` stanza links `amazshot` to the app's executable, and it carries
   `auto_updates true` because the app updates itself.
4. Add the release to `CHANGELOG.md` and to `docs/changelog.html`, and bump `softwareVersion` in the JSON-LD of `docs/index.html`.
5. Verify: `brew update; brew upgrade --cask --greedy amaz-shot; defaults read /Applications/Amazshot.app/Contents/Info.plist CFBundleShortVersionString`.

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
replacements. After any change to any English page in `docs/`, add the matching pair and run the script: it stops on any English text it can't find. Strings in `site.js`/`preview.js` go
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
- **Never draw a full-screen overlay in `draw(_:)`.** Its 5K backing store (~113 MB of IOSurface) stays in the
  process after the window closes. `OverlayView` uses `updateLayer()` with shape layers and small image layers
  (loupe, pills). Also, a `cropping(to:)` of a ScreenCaptureKit image keeps the whole screen alive:
  `deliver` stores `CapturedImage.detached()`. Check with `footprint <pid>` after a few area captures.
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
- **New default shortcuts need a migration.** Saved settings keep their own `shortcuts`, so a new
  action gets its default only through `AppSettings.shortcutsAddedInVersion` + `shortcutsVersion`
  (skipped when the keys are taken; a cleared shortcut stays cleared). `uploadLast` (⇧⌘U) is a
  hotkey only: never map it in `URLCommand`, or a web page could upload the last capture.
- **The last capture lives in `~/Library/Application Support/Amazshot/last.png`, whatever the
  bundle id.** A test copy of the app reads the real one; don't upload it in tests.
- **The Keychain service follows the bundle id.** A copy with another bundle id gets its own
  settings and token. Changing the real bundle id loses everyone's upload secret and Cloud token.
- **`brew upgrade --cask amaz-shot` skips a cask with `auto_updates true`.** Use `--greedy`.
- **The site redirects to `pt-br/` when the time zone is Brazilian.** Run headless Chrome with
  `TZ=America/New_York` for English screenshots. Headless Chrome has a minimum window width;
  for 390 px shots, load the page in a 390 px `<iframe>`.
- **Synthetic clicks go to whatever window is on top.** Bring the Amazshot window forward
  (System Events `AXRaise`, then set the process frontmost) and check the frontmost app before
  every click or key.
- **Finder actions are `NSServices` in `Info.plist`**, answered by `FinderService`. After changing them, run
  `lsregister -f` on the app and `/System/Library/CoreServices/pbs -flush`; test with `NSPerformService`.
