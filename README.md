<div align="center">
  <img src="docs/orbit-appearances.png" width="492" alt="Orbit in default, dark, clear and tinted macOS appearances">
  <h1>Orbit</h1>
  <p>Six tools for macOS, one workspace and a menu bar you can reach while you work.</p>
  <p><a href="https://github.com/Nezz77/Orbit/releases/latest">Download the latest DMG</a> · <a href="#build-from-source">Build from source</a> · <a href="#troubleshooting">Troubleshooting</a></p>
</div>

Orbit puts a script near your camera, turns trackpad edges into sliders, and keeps timers and quick controls at the top of your display. It also helps you review storage, queue downloads and play silent wallpapers across your displays.

**Requires macOS 26 or later.** This guide covers `main`. The [v1.0.1 installer](https://github.com/Nezz77/Orbit/releases/tag/v1.0.1) predates the layered icon and video page downloader. For those features, build from source or use a later release that includes them.

## Install and open

1. Download the Orbit DMG from [Releases](https://github.com/Nezz77/Orbit/releases).
2. Open the disk image, drag **Orbit.app** to **Applications**, then eject the image.
3. Launch Orbit from Applications. The current release workflow uses ad hoc signing without Apple notarization. macOS may block the download. If you prefer to inspect and compile the code yourself, follow [Build from source](#build-from-source).
4. Open **Settings** with **⌘,** to choose System, Light or Dark appearance, enable launch at login, or hide the Dock icon. The notch and trackpad controls can each be enabled independently.

Close the main window to keep background tools running. Use the Orbit menu bar icon to reopen the workspace, show or hide the notch, control Drift or an active teleprompter, check active downloads, or quit Orbit.

## Workspace shortcuts

Use the navigation bar or the **Workspace** menu while Orbit is active. Resize the window down to 440 × 360 points. In narrow windows, hover over an icon to see the tab name and scroll to reach stacked controls. Wider windows show more cards side by side. At 1380 points or wider, the script editor sits beside Playback.

In full screen, click the green window button to return to your previous window size. The yellow button exits full screen first, then minimizes the workspace. With the Dock icon hidden, choose **Open Orbit** from the menu bar icon to bring the window back.

| Shortcut | Page | Start here |
| --- | --- | --- |
| ⌘1 | Home / Overview | Check system status, open a tool or use its quick controls |
| ⌘2 | [Teleprompter](#teleprompter) | Import a script and choose a reading mode |
| ⌘3 | [Notch](#notch) | Configure the top panel and its tabs |
| ⌘4 | [Trackpad](#trackpad) | Choose an activation key and adjust the edges |
| ⌘5 | [Cleanup](#cleanup) | Scan storage and preview a selection |
| ⌘6 | [Downloads](#downloads) | Queue files and public videos |
| ⌘7 | [Drift](#drift) | Preview a wallpaper and choose where to play it |
| ⌘, | Settings | Change appearance, startup and Dock behavior, or open acknowledgments |

## Teleprompter

Type or paste a script, or choose **Import Text…** for a plain-text file. Orbit saves the current draft locally. Choose **Notch**, **Floating** or **Full Screen** placement, then choose a mode and press **Start**.

| Mode | Behavior | Access |
| --- | --- | --- |
| Fixed Speed | Moves at the selected words per minute | No microphone needed |
| Follow Voice | Matches spoken words to the script and highlights your position | Microphone, plus Speech Recognition when using Apple Speech |
| Voice Activated | Scrolls during speech and pauses during silence | Microphone |

**Notch** attaches the overlay to the top edge of the display with the camera cutout, even when the workspace is on another monitor. The status and progress sit on opposite sides of the camera. The script starts below it. Without a cutout, the overlay uses the top center of the current display.

Choose **Manual**, **Auto-scroll** or **Follow Voice** in **Playback**. Orbit remembers your mode and keeps your place when you switch.

- **Follow Voice** listens for the words in your script. Allow Microphone and Speech Recognition if prompted. When the header says **Listening**, start reading at the highlighted word. The script waits when you stop speaking.
  - **Following** means Orbit is matching the script. Read words dim and the next word stays highlighted. Enclose silent stage directions in square brackets, like `[pause]`.
  - If you skip a line, read a few consecutive words from the next passage. Orbit checks up to 32 spoken words ahead. If **Pick a line** appears, click the line you want to read in the overlay. You can also click a previous line to repeat it.
- **Auto-scroll** advances at your chosen speed. Select **Fixed Speed** for continuous scrolling or **Voice Activated** to advance at that speed only while speaking.
- **Manual** lets you scroll by hand. On the live overlay, turn off both Follow Voice and Auto-scroll to return to Manual. **Pause** stops playback and the microphone until you resume.

In **Playback**, choose **Apple Speech** or **Telegram TinyASR**, pick your script language, turn on **Follow Voice** and press **Start**. Both engines are visible even when Auto-scroll is on. Pause before switching during a presentation. Each engine remembers its own language.

- **Apple Speech** is the default. Orbit uses progressive on-device dictation when the selected macOS language is installed and falls back to the existing on-device recognizer when necessary. Choose the system language, US or UK English, French, German, Japanese or Spanish.
- **Telegram TinyASR** runs on your Mac. It supports the same language choices plus Hindi, Italian, Portuguese, Sinhala and Tamil. **System language** uses your Mac’s language. Choose the script language explicitly if it differs. Both English options use the same English model.
- **Offline from the first launch** — The [English, Spanish, Italian and Portuguese model and speech detector](Resources/TinyASR) ship inside Orbit.app. Select **Telegram TinyASR** and one of these languages to use them without a connection.
- Other TinyASR languages need one [language pack](https://huggingface.co/TelegramMessenger/TinyASR/tree/main/models) from Hugging Face, about 32–39 MB. Orbit verifies SHA-256 hashes and reuses each downloaded pack offline. To prepare for a presentation, start Follow Voice and wait for **Listening** before disconnecting.

TinyASR processes microphone audio locally and uses upcoming script words to recognize uncommon terms. Orbit skips bracketed stage directions and refreshes the context as you advance. Model downloads send neither audio nor script text. Both engines can recover from missed articles, small word errors and differences in number formatting in English scripts.

Under **Playback → Text & cues**, choose the font, size (12–48 pt), alignment, reading position, highlight color and unread brightness. Choose **Near Top** to see more of the upcoming script. You can also hold either **A** button on the live overlay to resize the text. Orbit remembers the size and wraps the words to fit the window.

Under **Overlay**, choose the placement, width, height and opacity. Turn on **Mirror script** to flip the text horizontally, vertically or both.

- **Floating** lets you drag the window edges or use the sliders during a presentation. Orbit remembers the size when you reopen the teleprompter or relaunch the app. If you switch to a smaller display, the window fits the available space.
- **Notch** keeps its own width and height. Changing one placement leaves the other alone.
- **Full Screen** uses the display dimensions and scales the text up.

In the active overlay, **Space** pauses or resumes, the arrow buttons jump eight words in either direction, and **Esc** stops playback.

## Notch

Turn on **Show notch**. Select **On hover** and adjust the delay, or choose **On click**. Auto shape follows the display cutout and uses a pill on displays without one. You can also force Notch or Dynamic Island Pill, adjust dimensions and corner radii, and toggle Liquid Glass, minimal mode and haptics.

Drag **Width** or **Height** to see the expanded panel resize immediately. It stays open while you drag, then resumes your usual hover or click behavior. **Minimalistic mode** remembers its own dimensions. The compact panel stays aligned with the camera. The corner radius sliders apply to the Notch shape.

| Tab | What you can do |
| --- | --- |
| Home | Choose whether to show battery, timer, active downloads, CPU and media controls. Use previous, play/pause and next for media. |
| Shelf | Drop files onto the notch to keep references handy during this session. Removing a reference leaves the original in place. |
| Timer | Set a countdown, stop it early or enable a completion chime. |
| Clipboard | Enable **Remember copied text**, choose a history limit, copy an entry again or clear history. Turning capture off clears the list. |
| Notes | Select **Notes** or click the note to start typing. The panel stays open as you type and saves your note on this Mac. Click the checkmark or **Done**, or press **Esc** to finish. |
| Stats | Check battery, CPU and memory readings. |
| Color Picker | Pick a screen color and copy its hexadecimal value. |

Use **Notch Tabs** to hide tools you seldom use. Clipboard capture starts off and stays in memory for the current session. Orbit skips entries marked concealed, transient or automatically generated. Other copied text can still contain sensitive information.

## Trackpad

1. Enable **Edge gestures** on Trackpad or Home.
2. Under **Trackpad → Gesture settings → Hold to activate**, choose **Option** (default), **Fn**, **Control**, **Shift**, **Command** or **No key**. The shortcuts on Home and in the Trackpad header use the same saved choice.
3. Hold the selected key and slide one finger vertically along the left edge for brightness or the right edge for volume. You can also rest your finger on an edge first, then hold the key and slide. Releasing the key ends the slide. With **No key**, slide without a key. **Swap Sides** reverses the assignments.

In **Trackpad → Edge controls**, choose **Full height** to start a slide anywhere along either side. **Bottom half** and **Bottom quarter only** limit where a slide can start. You can keep sliding beyond the colored area after the gesture begins.

- **Height** sets how far up the trackpad the area reaches, measured from the bottom (10–100%). **Width** sets how far it reaches inward from the edge (10–35% of the pad width).
- **Link sides** adjusts both areas together. Turn it off to size the left and right areas independently. Turning it back on copies the left area to the right. The three height presets always adjust both sides and keep the current widths.
- Orbit remembers the areas on each physical side. **Swap Sides** swaps brightness and volume while keeping the areas in place. Existing edge width and bottom-quarter preferences carry over.

The animated guide follows your activation key, gesture areas, side assignments and direction. Use **Pause demo** to inspect a position. With Reduce Motion enabled, the arrows remain visible without animation. The demo does not change system levels.

In a corner shared with the media strip, move vertically to adjust a level or horizontally to change tracks. Lift all fingers after a multi-finger gesture before starting an edge slide.

You can adjust sensitivity, reverse vertical motion, freeze the pointer during slides or enable quarter steps. For fine control, hold **Shift + Option** while satisfying your chosen activation key. The on-screen level indicator and haptic strength are configurable.

Optional gestures include a top-right double tap to mute and a bottom media strip. Enable **Bottom edge media controls** to adjust **Strip height** independently of the side areas, reverse the strip direction or enable a bottom-edge double tap for play/pause. Media keys require Accessibility access. Hardware support varies by trackpad and display.

## Cleanup

**Review backups and archives carefully.** An iOS backup or Xcode archive can contain the only copy of something you need.

1. Choose **Scan Storage**. Orbit checks your account’s app caches, user logs, Xcode DerivedData, Archives and iOS DeviceSupport, local iOS backups, and Homebrew, npm, CocoaPods, Yarn and pip caches.
2. Filter by category, reveal unfamiliar items in Finder and select individual rows or **Select Visible**. Selection carries across filters. Check the total count and size, or **Clear Selection** and start again.
3. Enable **Dry run** and use **Preview Cleanup…** to check the proposed count and size without moving anything.
4. For the actual cleanup, turn off Dry run and choose **Move to Trash…**. Hold to confirm or press **⌘Return** in the confirmation sheet. Release early or press **Esc** to cancel.

Orbit skips incomplete measurements and rechecks item identity before moving files. Review any reported failures. Moved items remain in Trash until you empty it.

## Downloads

Choose a destination folder, paste one HTTP or HTTPS URL per line and select **Add to Queue**. Direct file downloads work without extra software. The initial destination is your Downloads folder.

### Parallel file downloads

Orbit uses a [native Swift port](Sources/Vendor/Prism) of Prism’s Rust HTTP segment scheduler. The first request fetches up to 4 MiB and checks whether the server accepts byte ranges. On compatible servers Orbit starts up to four requests and can expand to eight by default. Idle workers split the largest remaining sections or help finish an unusually slow section. Orbit writes bytes at their final positions in one partial file, so there is no separate merge step.

If the server ignores ranges, Orbit uses one stream. If a range is inconsistent or the file changes, Orbit restarts the transfer to avoid mixing versions. A busy server can cause Orbit to reduce parallelism. More connections can help when a server limits each stream individually. They cannot raise your network’s total bandwidth.

For large files, pause and resume to apply a new connection limit. Orbit periodically saves progress and checks the server’s ETag or last modification date when resuming. Without either, it compares up to 64 KiB of saved data with the server. Video pages and streaming playlists still use the video tools below.

### Public video links

Install the video tools once on each Mac using [Homebrew](https://brew.sh/).

```sh
brew install yt-dlp ffmpeg deno
```

Orbit looks in `/opt/homebrew/bin` and `/usr/local/bin`. Choose **Check again** after installation. [yt-dlp](https://github.com/yt-dlp/yt-dlp) finds available streams, FFmpeg combines separate video and audio tracks, and Deno supplies a JavaScript runtime for sites that need it.

- **Auto** recognizes YouTube and Shorts, Instagram posts and Reels, Facebook and fb.watch, Vimeo, TikTok, HLS and DASH manifests. It also checks ordinary HTML responses for embedded video. Explicit HTML files and attachments can still download as files.
- **Video page** sends a URL directly to the video extractor. Use it for a player embedded in an explicit `.html` page.
- Orbit selects one video per link and prefers MP4. The final format depends on the available streams. Use only media you have permission to download. Orbit does not import browser logins. Private, restricted, DRM-protected and unsupported videos may be unavailable.

### Queue controls

| Control | Behavior |
| --- | --- |
| Concurrent transfers | Run 1–5 transfers at once, initially 3. Eligible fragmented streams can fetch up to four fragments per transfer in parallel. |
| Connections per file | Allow up to 1, 2, 4, 8, 16 or 32 simultaneous requests per direct download. The default is 8. Choose 1 for a single stream. |
| Auto-start | When off, new entries wait in Paused until resumed. |
| Sort by type | Places recognized files in Images, Videos, Audio, Archives, Installers or Documents. Other files stay in the destination folder. |
| Timeout | Choose 15, 30, 60 or 120 seconds for network requests. |
| Sound on complete | Plays a sound after saving a file. |
| Prune deleted | Removes completed history entries whose files are missing. |

Search by name or URL and filter by All, Active or Completed. Transfers start oldest first, with the newest rows displayed first. Pause or resume individual items or the whole queue. **Retry Failed** requeues failures. For an unavailable destination, use the folder button on a paused or failed row to change folders and retry.

Orbit preserves partial data when possible. A server may require a restart. Interrupted active items reopen paused. Completed files can be revealed in Finder. **Clear Completed** removes history while keeping saved files. Removing an unfinished row discards its partial data.

## Drift

| Afterglow | Borealis | Ember | Moonrise |
| --- | --- | --- | --- |
| ![Afterglow](Resources/Wallpapers/Afterglow.jpg) | ![Borealis](Resources/Wallpapers/Borealis.jpg) | ![Ember](Resources/Wallpapers/Ember.jpg) | ![Moonrise](Resources/Wallpapers/Moonrise.jpg) |

1. Choose a sample or use **Import Wallpaper** (**⌘O**). You can also drop files into Drift. Supported inputs include compatible MOV, MP4 and M4V movies and animated GIF, PNG and WebP images. Extra formats such as MKV and WebM use FFmpeg.
2. Check the resolution, duration and format. Scrub or expand the preview, press **Space** to pause or play, and use the heart to favorite an item. Filter the library by All, Imported or Favorites.
3. Choose **Desktop**, **Lock Screen** or **Both**. Select **Fill screen** to crop, **Fit to screen** to preserve the full frame or **Stretch** to fill both dimensions. Click **Set Wallpaper**.

**Desktop** loops silent video behind the icons on all connected displays. Closing the window keeps playback running. Pause, resume or restore the system desktop from the menu bar. Quitting Orbit stops desktop playback.

**Lock Screen** and **Both** install the Orbit Drift screen saver for your account. To activate it, click **Open Screen Saver**. In **System Settings → Wallpaper → Screen Saver**, choose **Custom** and select **Orbit Drift** under **Other**. Return to Orbit to check the selection. The video plays while the screen saver runs. macOS controls the password prompt and startup login screen.

If you still see your usual wallpaper, click **Finish setup** in Drift’s bottom bar. Orbit checks the macOS selection on return and when you click **Check again**. If macOS uses different screen savers on different displays or Spaces, check each one. If Orbit can’t verify the selection, use the preview in System Settings. **Repair Lock Screen** reinstalls a missing saver or restores a missing or truncated built-in video. For a missing import, import the original again and apply it. Orbit only reads the macOS wallpaper settings. Your system wallpaper and screen saver choices stay under your control.

**Reset Wallpaper** restores the selected target and keeps imports and favorites. For a lock screen reset, first switch to another screen saver in System Settings, then confirm the change in Drift. To remove an imported file, use its library context menu. Drift deletes its own copy and leaves the original intact.

## Permissions and local data

Review permissions in **System Settings → Privacy & Security**. Enable Microphone for voice modes, Speech Recognition for Apple Speech and Accessibility for media keys. Fixed Speed and direct file downloads work without these permissions.

| Location | Contents |
| --- | --- |
| `~/Library/Application Support/Orbit/Draft.txt` | Current teleprompter script |
| `~/Library/Application Support/Orbit/TinyASR/` | Additional language packs grouped by revision. The built-in model and speech detector load directly from the app. |
| `~/Library/Application Support/Orbit/Downloads/` | Queue.json with source URLs and paths, .prismpart files, .prism.json checkpoints, resume data, staged files and partial video transfers |
| Chosen download folder | Completed files |
| `~/Library/Application Support/Orbit/Drift/` | Library.json, media copies, thumbnails, favorites and assignments, separate from standalone Drift |
| `~/Library/Screen Savers/OrbitDrift.saver` | Per-user screen saver installed for Lock Screen or Both |
| Orbit preferences | Interface and tool settings, including the quick note |

Treat the script, quick note and download history as private. URLs can include temporary access tokens. Remove sensitive queue entries before sharing diagnostic files.

## Troubleshooting

| Symptom | Try this |
| --- | --- |
| Orbit is running but its window is missing | Select **Open Orbit** in the menu bar. Check **Hide Dock icon** in Settings. |
| Follow Voice will not start | Check Microphone access and the selected language. For Apple Speech, check Speech Recognition access. TinyASR needs an initial download only for languages outside the built-in pack. |
| Edge slides do nothing | Check **Edge gestures** and touch the pad. If **Waiting for touch** persists, choose **Reconnect** or **Try Again**. If **Touch detected** appears, check the activation key and try **Full height** or a wider starting area. |
| Levels jump or one gesture runs twice | Keep only one copy of Orbit running. A copy launched from Xcode can receive the same touches as an installed copy. |
| Media buttons do nothing | Use **Allow Accessibility** in Orbit and check the app’s entry in macOS Accessibility settings. |
| A site changes or the video extractor fails | Run `brew upgrade yt-dlp`, retry the public video URL and check the row’s error. Try Video page for embedded players. |
| A download stalls or fails to save | Increase the timeout, lower concurrency or select an accessible destination on the affected row. |
| Drift shows the system lock screen | Click **Finish setup** in Drift and select **Orbit Drift** under **Custom → Other**. Test the preview in Screen Saver settings. The password prompt may still show the system wallpaper. |

## Build from source

Use a Mac with Xcode and the macOS 26 SDK or newer. The SwiftUI/AppKit project includes a shared Orbit scheme and an embedded screen saver target. No external Swift packages are required.

```sh
git clone https://github.com/Nezz77/Orbit.git
cd Orbit
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath DerivedData build
open DerivedData/Build/Products/Release/Orbit.app
```

In Xcode, open `Orbit.xcodeproj`, select **Orbit → My Mac** and choose **Product → Run**. The project is checked in. If you change [project.yml](project.yml) or add source files, regenerate it with `xcodegen generate` after installing XcodeGen via Homebrew.

Orbit links a universal [TinyASR static library](Vendor/TinyASR) for Apple Silicon and Intel. Normal builds require no Rust installation or model downloads. To rebuild the library from its [pinned source](https://github.com/dkaraush/tinyasr/tree/388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454), install Rust with both macOS targets and run `Scripts/build-tinyasr.sh`. The included library was built with Rust 1.101.0.

### Optional Apple development signing

The default Debug build uses ad hoc signing. If the macOS console shows `com.apple.linkd.autoShortcut` error 4097 and the corresponding `linkd` entry says it could not obtain Orbit’s team ID, macOS rejected the build during automatic App Intents registration. Orbit's trackpad input works independently of that registration.

To use team signing, set up an **Apple Development** certificate in Xcode for your Apple account. In `Config/Signing.local.xcconfig`, set `DEVELOPMENT_TEAM` to your Apple team ID and add both lines below.

```xcconfig
CODE_SIGN_STYLE = Automatic
CODE_SIGN_IDENTITY = Apple Development
```

Build and run the Debug scheme again. This local file is ignored by Git and applies to both targets. Release builds keep their existing signing settings.

### Source map

| Path | Responsibility |
| --- | --- |
| [Workspace](Sources/Workspace) | App lifecycle, Home, navigation, settings, shared styles and motion |
| [Teleprompter](Sources/Teleprompter) and [Notch](Sources/Notch) | Reading overlay, speech handling, top panel and quick tools |
| [Gestures](Sources/Gestures) and [Vendor](Sources/Vendor) | Trackpad monitoring, level controls, speech alignment and voice detection |
| [Cleanup](Sources/Cleanup) and [Downloads](Sources/Downloads) | Storage scan, Trash operations, queue and media extraction |
| [Drift](Sources/Drift) and [ScreenSaver](ScreenSaver) | Library, imports, playback and screen saver bundle |
| [Orbit.icon](Resources/Orbit.icon) and [asset catalog](Resources/Assets.xcassets) | Layered app icon and shared vector mark |

### Tests

Run `Scripts/test-window.sh` to check the workspace buttons with simulated full-screen notifications. For a live check, resize the workspace, enter full screen and click green to restore its previous size. Enter full screen again and click yellow to minimize. Repeat with **Hide Dock icon** enabled and disabled.

Run these from the repository root. Run `Scripts/test-gestures.sh` to exercise the gesture recognizer in both unoptimized and optimized builds using synthetic contact frames. Check actual hardware separately with the Trackpad page’s touch indicator.

The download test uses Python 3, the video tools above and a temporary localhost server with a generated binary file and the bundled Moonrise clip. It checks parallel requests, slow and dropped connections, server limits, malformed ranges, changed files, pause and resume across restarts, queue limits, duplicate handling, unsupported pages and HLS assembly. It compares the downloaded files byte for byte without contacting social platforms.

```sh
Scripts/test-downloads.sh
```

Run `Scripts/test-voice.sh` to test matching without a microphone or display. After building the Debug scheme, run `Scripts/test-teleprompter.sh` in a graphical session to check top-edge placement, resizing, manual scrolling, simulated speech transcripts, permission errors and resume behavior. The test shows a temporary script using isolated preferences.

Run `Scripts/test-tinyasr.sh` for offline model and transcript checks. Add `--speech` to stream two synthesized voices through the bundled model and check that the cue advances during speech with an empty cache. The test uses the macOS Samantha and Rishi voices and leaves the microphone closed. Set `ORBIT_TEST_MODELS` to the full path of a built app’s `Contents/Resources/TinyASR` directory to exercise the packaged files.

Run `Scripts/test-notch.sh` after the same Debug build to check live panel resizing, camera alignment, preview dismissal and separate size preferences for each mode.

The Drift suite needs FFmpeg, a graphical session and a Debug build. It uses a temporary library and briefly displays test windows.

```sh
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
  -derivedDataPath DerivedData build
Scripts/test-drift.sh
```

### Publishing a release

The [release workflow](.github/workflows/release.yml) runs on pushes of tags matching `v*`. A push to `main` alone leaves the current release unchanged. From the intended release commit, use an unused version tag. For example, these commands would publish v1.0.2.

```sh
git tag -a v1.0.2 -m "Orbit v1.0.2"
git push origin refs/tags/v1.0.2
```

GitHub Actions builds the Release scheme on macOS, checks the app and embedded saver signatures, packages a drag-to-Applications DMG using create-dmg, verifies the image and publishes it with generated release notes. Check [Actions](https://github.com/Nezz77/Orbit/actions) and confirm the matching DMG appears under [Releases](https://github.com/Nezz77/Orbit/releases).

## Acknowledgments

[Bundled notices](Resources/Licenses) cover Atoll, Mac Cleaner, Prism, SlideSense, Textream, [TinyASR](https://github.com/dkaraush/tinyasr) and [Silero VAD](https://github.com/snakers4/silero-vad). You can also open them from **Settings → About Orbit**.
