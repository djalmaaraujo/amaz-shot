# Changelog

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
