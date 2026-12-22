# Changelog

## Unreleased

- `BugReportUI`, a Swift package: the same form and image editor in SwiftUI, for iOS 16+ and
  macOS 13+ (Apple silicon) apps that don't use Compose. Sample app in `sample-swiftui/`.
- New artifact `bugreport-core`: the report model, log buffer and the logic behind the form and the
  editor, now shared by both UIs. `bugreport` brings it in, and existing code keeps compiling: the
  public types kept their packages.

## 0.2.0 — 2026-12-04

- `BugReportConfig.displayMode`: open the form as a popup (`BugReportDisplayMode.Dialog`, the
  default and the previous behaviour) or full screen (`BugReportDisplayMode.FullScreen`).
- Android: the image editor now draws under the status and navigation bars instead of leaving the
  dialog's grey scrim there.
- Sample app: a top-bar button switches the form between popup and full screen.

## 0.1.0 — 2026-10-21

First release, extracted from the CarGuy app's in-app feedback tool.

- `BugReportHost`: captures the app's content when the report opens; opens on a system screenshot
  on iOS and Android 14+.
- Markdown description with a formatting toolbar and keyboard shortcuts.
- `ImageMarkupEditor`: freehand markup and crop, with undo and reset.
- Images from the platform picker on Android, iOS, desktop and web.
- `DiagnosticLogBuffer`: bounded, redacting log history with a per-report opt-out.
- `bugreport-ktor`: multipart/form-data sender for a Ktor `HttpClient`.
- English, Czech, German, Polish and Ukrainian.
- A sample app for Android, iOS, desktop and web (`sample/`, `sample-android/`, `sample-ios/`).

Fixed before release:

- Web: typing in the description with Bold (or any style) toggled on crashed the Wasm runtime and
  froze the form.
- The pen dropped the first few millimetres of every stroke, and a crop handle could be missed, because
  both started where the drag passed the touch slop instead of where the pointer went down. A tap
  now leaves a dot.
- iOS: the image editor's black background stopped short of the status bar and home indicator,
  leaving the dimmed app showing above and below it.
- iOS simulator: the device was reported as "iPhone arm64" (the Mac's architecture) instead of the
  simulated model.
