# Orbit

Orbit brings a teleprompter, notch panel, trackpad controls, cleanup preview, download queue, and Drift live wallpapers into one native macOS app with Liquid Glass.

## Build

Orbit targets macOS 26 and later. Open `Orbit.xcodeproj` in Xcode, select the **Orbit** scheme and **My Mac**, then choose **Product > Run**. To regenerate the project after editing `project.yml`, run `xcodegen generate`.

## Tools

- **Teleprompter** imports plain text and supports timed scrolling, on-device speech following, and voice-activated scrolling. The two voice modes use microphone access, and speech following uses Speech Recognition.
- **Notch** shows system status, media controls, and a timer. Clipboard history is opt-in and stays in memory while Orbit runs.
- **Trackpad** maps edge gestures to brightness and volume. Media key controls use macOS Accessibility access.
- **Cleanup** previews eligible caches and logs and moves selected items to Trash after confirmation.
- **Downloads** queues direct HTTP and HTTPS links, keeps transfer history, and resumes a partial transfer when the server supports it.
- **Drift** (⌘7) previews and loops silent video behind the icons on all connected displays. Open a sample from Home or drop a local file into Drift. Select Desktop, Lock Screen, or Both, choose Fill, Fit, or Stretch, then click Set Wallpaper.

## Drift setup

Desktop playback continues when the window closes. Pause it or restore the system desktop from the Orbit menu bar. Quit Orbit to stop playback until the next launch. Use Orbit Settings for launch at login.

Choosing Lock Screen or Both installs the bundled OrbitDrift.saver in your account. In System Settings → Wallpaper → Screen Saver → Custom, choose Orbit Drift under Other. This controls the screen saver only. macOS manages authentication and the startup login screen. To reset it, select a different saver in System Settings before clearing the assignment in Drift.

Orbit keeps its own library in `~/Library/Application Support/Orbit/Drift`. Standalone Drift imports and assignments are separate. Import compatible MOV, MP4, M4V, or animated GIF, PNG and WebP files with ⌘O. Additional video formats such as MKV and WebM use an optional local Homebrew FFmpeg.

To test, build the Debug scheme with `xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug -derivedDataPath DerivedData build`, then run `Scripts/test-drift.sh` in a graphical session with FFmpeg installed. The tests use a temporary library and display brief test desktop windows.

Notices for Atoll, Mac Cleaner, Prism, SlideSense, and Textream are included in `Resources/Licenses`.
