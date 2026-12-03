<p align="center">
  <img src="assets/logo.svg" alt="Amazshot" width="480">
</p>

<p align="center">
  <a href="https://amazshot.cloud/">Website &amp; live preview</a> ·
  <a href="https://amazshot.cloud/changelog.html">Changelog</a> ·
  <a href="https://amazshot.cloud/pt-br/">Em português</a>
</p>

<p align="center">
  <strong>Capture, annotate and share screenshots from the menu bar.</strong><br>
  A native macOS app. Free, open source, no account, no server of its own.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/native-swift-22d3ee?style=flat-square" alt="native swift">
  <img src="https://img.shields.io/badge/dependencies-zero-6366f1?style=flat-square" alt="zero dependencies">
  <img src="https://img.shields.io/badge/macOS-14%2B-38bdf8?style=flat-square" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/license-MIT-94a3b8?style=flat-square" alt="MIT license">
</p>

<p align="center">
  <img src="assets/screenshot-editor.png" alt="Amazshot editor with an arrow, a rectangle, numbered steps, pixelated text and a text label on a screenshot" width="760">
</p>

---

## What it does

Press <kbd>⇧⌘2</kbd> (every shortcut can be changed in Settings). The screen freezes, crosshair lines follow the cursor and a magnifier shows the pixels under it. Drag an area: the rest of the screen dims and the size shows under the selection. Let go and the capture lands on your clipboard.

Then pick what happens next in Settings: a thumbnail that slides in at the corner and leaves after a few seconds, or the editor straight away.

<p align="center">
  <img src="assets/screenshot-select.png" alt="Area selection over a dimmed screen, with the selection size and a pixel magnifier showing the color under the cursor" width="640">
</p>

**Capture**

- **Area** <kbd>⇧⌘2</kbd>: the screen freezes first, so menus and hover states stay put. Shift keeps the selection square. Arrow keys move the cursor 1 pt (Shift: 10 pt).
- **Window** <kbd>⇧⌘6</kbd>, or click a window while selecting an area. The window comes out pixel-perfect with its rounded corners and a soft shadow.
- **Fullscreen** <kbd>⇧⌘1</kbd>, on the screen under the cursor. Enter does the same while selecting.
- **Delayed** area capture with a countdown, **repeat last area**, **open from the clipboard**, **open a file** and **restore the last capture**.
- Space switches between area and window mode while selecting. Esc or a right-click cancels.

**Annotate**

Arrow, text, rectangle, oval, pencil, highlighter, pixelate, numbered steps, spotlight, crop and color picker. Every tool has a one-letter shortcut (A, T, R, O, P, H, B, N, S, C, I, V to select). Move, resize, recolor, Option-drag to duplicate, undo and redo everything. Boxes and ovals can be outlined, tinted, hatched or solid (F cycles). Pick any color from the palette, the system color picker or the image itself with the eyedropper (I); Tab copies the hex under the cursor. Pinch or ⌘= / ⌘- to zoom.

**Share**

- Copy (<kbd>⌘C</kbd>) closes the editor with the image on your clipboard (you can turn that off in Settings). Save (<kbd>⌘S</kbd>) or save as. Files are Retina-aware PNGs named from a template you control.
- Pin (<kbd>⌘P</kbd>) a capture as a floating window above everything. Pinch to resize, scroll to fade it.
- Drag the thumbnail into Slack, Finder, a browser — anything that takes a file.
- In Finder, right-click images and choose **Open in Amazshot** or **Upload with Amazshot**. Without upload settings, Amazshot opens them for you.
- Upload (<kbd>⌘U</kbd> in the editor, <kbd>⇧⌘U</kbd> anywhere for the last capture) to **your own S3 bucket** or any S3-compatible service: AWS S3, Cloudflare R2, Backblaze B2, DigitalOcean Spaces, Wasabi, MinIO. The link goes to your clipboard and into a Recent Uploads menu.

**Automate**

Every capture is also a link, so Raycast, Alfred, Shortcuts or a shell script can drive it:

```bash
open "amazshot://capture/area"       # also: fullscreen, window, repeat
open "amazshot://capture/delayed/5"  # area capture after 5 seconds
open "amazshot://open/clipboard"     # edit the image on the clipboard
open "amazshot://settings"
```

**Let AI agents use it**

Amazshot ships with an `amazshot` command, so Claude Code, Codex, OpenCode, Cursor, Gemini CLI or any script can see your screen and hand you images to mark up. Captures run inside the app, so the terminal never needs Screen Recording access. Each capture prints the path of a PNG.

```bash
amazshot skill install                      # every agent found: ~/.agents/skills, ~/.claude/skills, OpenCode, Codex, Cursor, Gemini CLI, Copilot, Windsurf
amazshot skill install --project            # ./.agents/skills and ./.claude/skills
amazshot windows                            # on-screen windows as JSON, front first
amazshot capture window --app Safari        # pixel-perfect window → prints the PNG path
amazshot capture screen --display 2 -o screen.png
amazshot capture rect 0,0,800,600           # x,y,w,h in points, top-left of the main display
amazshot capture area                       # you drag the selection; the agent gets the file
amazshot edit shot.png                      # open in the editor for you to annotate
amazshot pin shot.png
amazshot upload shot.png                    # prints the public URL
```

Run `amazshot help` for every option. On Amazshot Cloud, `amazshot upload` never asks before it replaces your oldest link: it still prints only the URL on stdout, and prints a note with the replaced link on stderr. Homebrew puts `amazshot` on your PATH. Otherwise, the menu bar icon → **Command Line & AI Agents** installs the command, installs the skill for every agent on your Mac, or copies the setup command to paste into an agent.

<p align="center">
  <img src="assets/screenshot-menu.png" alt="Amazshot menu bar menu" width="240">
</p>

## Install

### Homebrew (recommended)

```bash
brew install djalmaaraujo/tap/amaz-shot
```

Homebrew also puts the `amazshot` command on your PATH.

### Download

Get [Amazshot.dmg](https://github.com/djalmaaraujo/amaz-shot/releases/latest/download/Amazshot.dmg) from the latest release and drag Amazshot to Applications. The app isn't notarized, so the first time right-click it in Applications and choose **Open** (or run `xattr -dr com.apple.quarantine /Applications/Amazshot.app`). For the `amazshot` command, open the menu bar icon → **Command Line & AI Agents** → **Install Command Line Tool…**. The same menu installs the agent skill or copies the setup command. By hand:

```bash
sudo mkdir -p /usr/local/bin
sudo ln -sf /Applications/Amazshot.app/Contents/MacOS/Amazshot /usr/local/bin/amazshot
```

### Build from source

```bash
git clone https://github.com/djalmaaraujo/amaz-shot.git
cd amaz-shot/app
./build.sh
```

Compiles, packages `Amazshot.app`, signs it and opens it. Drag `build/Amazshot.app` into `/Applications` to keep it.

### First run

macOS asks for **Screen & System Audio Recording** access the first time you capture. Turn on Amazshot in System Settings → Privacy & Security, then quit and reopen it. The app is ad-hoc signed, so after an update macOS may ask again.

## Uploads

Open Settings → Upload and fill in the bucket. Leave **Endpoint** empty for AWS. For Cloudflare R2 use `<account>.r2.cloudflarestorage.com` with region `auto`. For MinIO and most self-hosted servers turn on path-style URLs.

The secret key lives in your Keychain, not in a settings file. Requests are signed with AWS Signature V4, written from scratch with CryptoKit — no SDK. **Test connection** writes a small file and deletes it, so you know the keys work before your first real upload.

If your bucket sits behind a CDN or a custom domain, put it in **Public base URL** and that's the link you get.

## How it works

```
hotkey (Carbon) ──► ScreenCaptureKit freezes every display
                          │
                    overlay window per screen
                    crosshair · magnifier · dim outside selection
                          │
                    crop the frozen image (Retina pixels)
                          │
          clipboard ◄─────┼─────► thumbnail or editor
                          │
                 editor: annotations stay editable objects
                 until export renders them onto the pixels
```

Captures come from ScreenCaptureKit, so nothing leaves the machine unless you press Upload. Annotations are plain value types drawn with Core Graphics, the same code renders the canvas on screen and the exported PNG. Pixelate is a Core Image filter with a 10 pt block, strong enough that text under it can't be read back.

## Dependencies

**Runtime:** macOS 14 or later, Apple silicon. Nothing else.

**Build only:** Xcode Command Line Tools (`xcode-select --install`) for `swiftc`.

No Swift packages, no CocoaPods, nothing vendored. SwiftUI, AppKit, ScreenCaptureKit, Core Image and CryptoKit all ship with macOS.

## Development

```bash
cd app
./test.sh               # logic tests: geometry, annotations, rendering, SigV4, settings, CLI
./build.sh              # build and launch
./make_dmg.sh           # package build/Amazshot.app into build/Amazshot.dmg
swift make_icon.swift   # regenerate AppIcon.icns and the menu bar mark
```

The website lives in `docs/` (GitHub Pages). The Portuguese pages in `docs/pt-br/` are generated from the English ones with `python3 scripts/site_pt.py`.

Cloud prices come from `GET https://api.amazshot.cloud/v1/pricing`. The app caches the last answer and falls back to the launch values bundled in `CloudPricing.bundled`. The site shows the static prices in the HTML and `site.js` replaces them with the cached or fetched ones. The JSON-LD `Offer` in `docs/index.html` stays static: edit its price and `priceValidUntil` by hand after March 31, 2027, or whenever the price changes.

## Amazshot Cloud

Optional hosted links on `<username>.amazshot.cloud`.

- **Set up:** open Settings → Cloud and type your email. Open the link we send you, or type the 6-digit code from the email, and this computer is linked. Pick your address, then subscribe. One computer at a time: activating another computer signs out the previous one.
- **Price:** US$0.50/month, billed US$12 every 2 years. That is the launch price until March 31, 2027 (regular US$19), and you keep it while you stay subscribed. The app and the site read the current price from the server.
- **Links:** your plan holds 100 active links. Uploading past the limit replaces your oldest link, and the app asks first. Disable, enable or delete links in **Cloud Links…** (menu bar or Settings → Cloud).
- **Auto-renew:** one switch, **Renew automatically**, in Settings → Cloud or the dashboard. Turn it off and your pass ends at the end of the paid period. We email you 30 and 7 days before each renewal.
- **Refund:** full refund within 7 days of your first payment.

Uploads to your own bucket stay free. [Pricing and FAQ](https://amazshot.cloud/#cloud) · [Terms](https://amazshot.cloud/terms.html) · [Sign in](https://app.amazshot.cloud/login).

## Privacy

No analytics, no telemetry, and the app needs no account. Captures stay on your Mac. Amazshot goes online only to upload what you ask it to (straight to your bucket, or to Amazshot Cloud if you use it), once a day to check GitHub for a new version (turn that off in Settings → About), and every few hours to read the Amazshot Cloud price from `api.amazshot.cloud`. The price check sends nothing about you or your Mac.

## License

MIT © Djalma Araujo
