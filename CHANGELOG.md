# Changelog

## 1.6.3 — 2026-12-07

### Fixed
- Amazshot uses far less memory after a capture: about 40 MB instead of 200 MB or more on a 5K screen. The selection overlay no longer keeps a full-screen image around after it closes.

## 1.6.2 — 2026-12-04

### Added
- A global Upload Last Capture shortcut, <kbd>⇧⌘U</kbd> by default. It uploads your newest capture (the thumbnail on screen, or the last capture) from anywhere and copies the link. Change or clear it in Settings → Shortcuts; it also shows in the menu bar menu. <kbd>⌘U</kbd> still uploads from the editor, and now from a pinned image too.

### Changed
- When Amazshot Cloud is signed out on this computer, the notice and the upload message say that everything else keeps working: capture, edit, copy, save and S3 uploads.

## 1.6.1 — 2026-12-03

### Changed
- Amazshot Cloud works on one computer at a time. Activating another computer signs out the previous one, and the email step says so.
- When this computer was signed out of Amazshot Cloud, Amazshot removes the saved sign-in and shows a notice in Settings → Cloud. An upload then fails with a clear message instead of retrying. Amazshot checks at launch, when the network comes back and when you open the Cloud tab.
- Amazshot Cloud copy says “computer” instead of “Mac”, and Disconnect is now Sign out.
- Updated [Terms of Use](https://amazshot.cloud/terms.html) and [Privacy Policy](https://amazshot.cloud/privacy.html): Amazshot Cloud is provided by Code Consultants Tecnologia LTDA, and the app stays an independent MIT project. They also cover account deletion, refunds and the emails we send.

## 1.6.0 — 2026-12-03

### Added
- Amazshot Cloud is now a subscription: US$0.50/month, billed US$12 every 2 years at the launch price (until March 31, 2027). Auto-renew is one switch, and you can turn it off any time.
- A Cloud tab in Settings. Link this Mac with your email: open the link we send, or type the 6-digit code. Then pick your address, subscribe, and see your pass, your links and your renewal date in one place.
- A Cloud Links window (menu bar → Cloud Links…): see every link with a thumbnail, and copy, open, disable, enable or delete it.
- Link limit warnings. Your plan holds 100 active links. Amazshot tells you at 90%, asks before an upload replaces your oldest link, and says when it did. `amazshot upload` prints a note when it replaced one.

### Changed
- Prices in the app come from the Amazshot Cloud server, so they are always current.
- Credits and 6-month or 1-year links are gone. Links stay up while your subscription is active.

### Fixed
- Uploading several files from Finder now copies the links that uploaded, even when one file fails.

## 1.5.0 — 2026-12-03

**Grant Screen Recording once more after you install 1.5.0.** Releases are now signed with a stable certificate, so this is the last time: the permission survives every update after this one.

### Added
- Amazshot Cloud: upload to hosted links on amazshot.cloud. Pick it in Settings → Upload → Upload to, then connect this Mac to your account with a code (app.amazshot.cloud/link). Copy a page link or a direct image link, and keep images for 6 months or 1 year. Amazshot tells you when you're out of credit.
- Built-in updates from GitHub releases. Amazshot checks once a day, marks the menu bar icon and adds an Update to X… item. Check for Updates… checks right away. Before it installs, it checks that the download is signed by the same certificate. Turn on Install updates automatically in Settings to skip the click.
- A Screen Recording setup window: drag the app icon into System Settings. Amazshot sees the drag and the grant, relaunches if it has to, and tells you when it's done.

### Changed
- Settings → Upload has one Upload to picker, S3 or Amazshot Cloud. It replaces the Upload to S3 switch.
- Releases are signed with a stable certificate, so Screen Recording access survives updates.
- The website moved to https://amazshot.cloud, with Terms of Use and Privacy Policy pages.

### Fixed
- HUD messages showed only the icon, without the text.

## 1.4.0 — 2026-12-03

### Added
- ⌘C (or the Copy button) in the editor copies the image and closes the editor. Turn it off in Settings → General → Close the editor after copying (⌘C). On by default.

## 1.3.0 — 2026-12-02

### Added
- A Command Line & AI Agents menu: install the `amazshot` command in `/usr/local/bin` (asks for your password once), install the skill for every agent on your Mac, or copy the setup command.

## 1.2.0 — 2026-12-02

### Added
- Boxes and ovals can be outlined, tinted, hatched or solid. Pick it in the style menu, or press F to cycle.
- Color picker tool (I): click anywhere in the image to take its color. The style menu also has the system color picker, the hex code and a copy button.
- Finder: right-click images and choose Open in Amazshot or Upload with Amazshot. Without upload settings, Amazshot opens them for you.
- `amazshot skill install` now installs for every agent it finds: `~/.agents/skills`, Claude Code, OpenCode, Codex, Cursor, Gemini CLI, Copilot and Windsurf. `--project` installs into the current repo.
- A `.dmg` download on every release, for installs without Homebrew.

## 1.1.1 — 2026-12-02

### Fixed
- `amazshot` installed by Homebrew couldn't find the app when run by name from the PATH.

## 1.1.0 — 2026-12-02

### Added
- The `amazshot` command: capture the screen, a window, a region or a dragged area, list windows and displays, open an image in the editor, pin it or upload it. Every capture prints a PNG path.
- `amazshot skill install` writes a skill that teaches Claude Code (or any agent) to use Amazshot.
- `amazshot://agent/…` links, which the command uses under the hood.
- The Homebrew cask puts `amazshot` on your PATH.

### Changed
- Captures requested by agents run inside the app, so only Amazshot needs Screen Recording access.
- Links that open the app at launch are no longer missed.
- Agent links only work with a key stored on your Mac, so a web page can't trigger captures or uploads.

## 1.0.0 — 2026-12-02

First release: freeze-and-select capture, window and fullscreen capture, the annotation editor, thumbnails, pins and uploads to any S3-compatible bucket.
