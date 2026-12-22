# KMP Bug Report

[![Maven Central](https://img.shields.io/maven-central/v/io.github.antonudovychenko/bugreport)](https://central.sonatype.com/artifact/io.github.antonudovychenko/bugreport)
[![CI](https://github.com/AntonUdovychenko/kmp-bugreport/actions/workflows/ci.yml/badge.svg)](https://github.com/AntonUdovychenko/kmp-bugreport/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

Drop-in in-app bug reporting for **Compose Multiplatform** — Android, iOS, desktop (JVM) and web
(Wasm and JS) — and for **SwiftUI** apps on iOS and macOS, with the same form over the same logic.

<p align="center">
  <img src="docs/media/android-demo.gif" width="300"
       alt="On Android, taking a screenshot opens the report form with the screen attached; the user writes a Markdown description, circles the error, crops the image and sends it">
  <img src="docs/media/ios-demo.gif" width="300"
       alt="On iOS, the bug icon opens the report form with the screen attached; the user writes a Markdown description, circles and crops the error, adds a photo from the photo picker and sends it">
</p>

- **Screenshot capture** of your app's content when the report opens. On iOS and Android 14+ the
  form also opens by itself when the user takes a system screenshot.
- **Markup and crop editor**: draw on an image to circle the problem, crop away what doesn't matter
  (or what's private), undo any step.
- **Markdown description** with a formatting toolbar — bold, italic, strikethrough, inline code,
  links, bulleted and numbered lists (Cmd/Ctrl+B, I, K; Cmd/Ctrl+Enter sends).
- **More images** from the platform picker (Photo Picker, PHPicker, file dialog, `<input type=file>`).
- **Diagnostic logs** from a bounded, self-redacting buffer, snapshotted when the report opens and
  attached only if the user leaves the box ticked.
- **Bring your own transport.** You get a `BugReport`; send it anywhere. A Ktor multipart sender is
  included.
- Translated into English, Czech, German, Polish and Ukrainian.

## See it

Recorded from the [sample app](#sample-app): a booking fails, and the form opens with that screen
attached. The top row is an Android 16 emulator, where the user took a screenshot; the bottom row is
an iOS 27 simulator, where they tapped the bug icon and added a photo with the photo picker.

| Describe it in Markdown | Circle the problem | Crop to what matters | What your sender gets |
|:---:|:---:|:---:|:---:|
| <img src="docs/media/android-form.png" width="200" alt="Android: report form with a bold word and a numbered list"> | <img src="docs/media/android-markup.png" width="200" alt="Android: image editor with a red loop around the error message"> | <img src="docs/media/android-crop.png" width="200" alt="Android: crop mode with the frame dragged to the failing card"> | <img src="docs/media/android-inbox.png" width="200" alt="Android: the received report with the Markdown, the edited JPEG, redacted logs and the device"> |
| <img src="docs/media/ios-form.png" width="200" alt="iOS: report form with a bold word, a numbered list, the edited screenshot and a picked photo"> | <img src="docs/media/ios-markup.png" width="200" alt="iOS: image editor with a red loop around the error message"> | <img src="docs/media/ios-crop.png" width="200" alt="iOS: crop mode with the frame dragged to the failing card"> | <img src="docs/media/ios-inbox.png" width="200" alt="iOS: the received report with the Markdown, two JPEGs, redacted logs and the simulated device"> |

The same UI on desktop, following the app's light or dark theme:

<p align="center">
  <img src="docs/media/desktop-light.png" width="49%" alt="Report form over the sample app on desktop, light theme">
  <img src="docs/media/desktop-dark.png" width="49%" alt="Report form over the sample app on desktop, dark theme">
</p>

## Pick a UI

| Your app | Add | UI |
|---|---|---|
| Compose Multiplatform: Android, iOS, desktop, web | the Gradle dependency `bugreport` ([Install](#install)) | Compose |
| SwiftUI: iOS 16+, macOS 13+ on Apple silicon | the Swift package `BugReportUI` ([SwiftUI](#swiftui)) | SwiftUI |

Both draw the same form and editor, and both run `bugreport-core`: the draft and sending rules, the
log buffer and redaction, the markup and crop logic, and the translations are written once, in
Kotlin.

## Install

```kotlin
// build.gradle.kts of your shared module
kotlin {
    sourceSets {
        commonMain.dependencies {
            implementation("io.github.antonudovychenko:bugreport:0.2.0")
            // Optional: ready-made multipart sender for a Ktor HttpClient.
            implementation("io.github.antonudovychenko:bugreport-ktor:0.2.0")
        }
    }
}
```

Requires Kotlin 2.3+, Compose Multiplatform 1.11+, Android minSdk 24.

## Use

Wrap your app's content in `BugReportHost`, inside your `MaterialTheme`:

```kotlin
val bugReports = rememberBugReportController()

MaterialTheme {
    BugReportHost(
        sender = KtorBugReportSender(httpClient, "https://api.example.com/bug-reports"),
        controller = bugReports,
        logs = { logBuffer.export() },
        metadata = { mapOf("buildVersion" to BuildConfig.VERSION_NAME) },
    ) {
        AppContent(onReportBug = bugReports::open)
    }
}
```

`BugReportController` is a plain object, so it can also live in your DI container and be opened
from anywhere — a menu item, a shake detector, a debug drawer.

### Send it anywhere

```kotlin
val sender = BugReportSender { report ->
    // report.description          — Markdown
    // report.plainTextDescription — the same, formatting removed
    // report.images               — JPEGs with markup and crop baked in
    // report.logs                 — the log snapshot, or null
    // report.device               — e.g. "Android 15 (API 35) (Google Pixel 9)"
    // report.metadata             — whatever you passed to BugReportHost
    myApi.fileIssue(report)
}
```

Throw to report a failure: the draft stays open so nothing the user typed is lost. Throw
`BugReportSendException("You've sent a lot of reports — try again in an hour")` to show your own
message instead of the generic one.

The Ktor sender posts `multipart/form-data` with a `description` field, a `device` field, one field
per metadata entry, one `screenshot` file part per image and a `logs` file part. Rename or drop any
part with `MultipartBugReportFormat`, or call `HttpClient.submitBugReport(url, report, format)`
from your own sender when the URL or client is only known at send time.

### Diagnostic logs

```kotlin
val logBuffer = DiagnosticLogBuffer() // 1 MiB, oldest lines dropped first

// From your logger:
logBuffer.append(level = "WARN", tag = "Sync", message = "push failed", throwable = e)
```

Bearer tokens, JWTs, e-mail addresses, credential-looking query parameters and
`password=`/`token=`/`secret=`/`api_key=` pairs are redacted before a line is stored. Add your own
rules with `DiagnosticLogBuffer(redact = { redactDiagnosticText(it).replace(myPattern, "[X]") })`.

### Configure

```kotlin
BugReportConfig(
    maxImages = 4,
    openOnSystemScreenshot = true,   // iOS, Android 14+
    captureScreenshotOnOpen = true,
    allowImagePicking = true,
    maxImageDimension = 1600,        // keeps JPEG encoding fast, uploads small
    jpegQuality = 80,
    penColor = Color(0xFFE53935),
    penWidth = 4.dp,
    showSuccessDialog = true,
    attachLogsByDefault = true,
    displayMode = BugReportDisplayMode.Dialog, // or FullScreen
)
```

`displayMode` picks how the form opens: `Dialog` (the default) is a centred popup over the dimmed
app, as in [See it](#see-it); `FullScreen` covers the whole window, under the system bars, like the
image editor. The sample app switches between them with the icon next to the bug.

| Android, full screen | iOS, full screen |
|:---:|:---:|
| <img src="docs/media/android-fullscreen.png" width="200" alt="Android: the report form covering the whole screen, drawn under the status and navigation bars"> | <img src="docs/media/ios-fullscreen.png" width="200" alt="iOS: the report form covering the whole screen, with its header below the Dynamic Island"> |

<p align="center">
  <img src="docs/media/desktop-fullscreen.png" width="70%" alt="Desktop: the report form filling the window, its content centred at the popup's width">
</p>

### The editor on its own

`ImageMarkupEditor(image, onDone, onCancel)` is public and depends on nothing else here — use it
anywhere you want a user to annotate or crop an `ImageBitmap`.

## SwiftUI

Add this repository in Xcode (**File › Add Package Dependencies**) or in `Package.swift`, and use the
`BugReportUI` product. It is available from the first release after 0.2.0. You don't need Gradle or
Kotlin: the shared logic comes as a prebuilt XCFramework.

```swift
import BugReportUI

struct RootView: View {
    @StateObject private var bugReports = BugReportController()

    var body: some View {
        AppContent(onReportBug: bugReports.open)
            .bugReportHost(
                controller: bugReports,
                config: BugReportConfig(maxImages: 4, displayMode: .dialog),
                logs: { logBuffer.export() },
                metadata: { ["buildVersion": "1.2.3"] }
            ) { report in
                try await api.fileIssue(report)
            }
    }
}
```

Apply `bugReportHost` to the root view, so the form covers the whole window. `BugReportConfig`,
`DiagnosticLogBuffer` and `ImageMarkupEditor` work as they do in Compose. Throw from the sender to
keep the draft open, or throw `BugReportSendError("…")` to show your own message.

What differs from the Compose UI:

- The icons are SF Symbols, and the text is in the system font.
- Colours come from `BugReportConfig.theme`, which defaults to Material's baseline light and dark
  schemes, because there is no `MaterialTheme` to read.
- There is no Swift counterpart of `bugreport-ktor`; send the report with your own networking code.
- Intel Macs are not supported: Compose runtime, which the shared state uses, has no build for them.

## Sample app

[`sample/`](sample) is a small travel app whose **Book** button always fails — report it, then open
**Inbox** to see exactly what a `BugReportSender` receives: the Markdown, the edited images, the
redacted logs and the device.

```bash
./gradlew :sample:run                              # desktop
./gradlew :sample:wasmJsBrowserDevelopmentRun      # web, opens a browser
./gradlew :sample-android:installDebug             # Android device or emulator
open sample-ios/iosApp.xcodeproj                   # iOS: pick a simulator in Xcode and Run
```

[`sample-swiftui/`](sample-swiftui) is the same app in SwiftUI, for iOS and macOS. Build the shared
core first:

```bash
./gradlew :bugreport-core:assembleBugReportCoreReleaseXCFramework
open sample-swiftui/SampleSwiftUI.xcodeproj
```

The `sample-ios` project builds the shared UI through Gradle (`:sample:embedAndSignAppleFrameworkForXcode`
in a Run Script phase), so the first build takes a few minutes. To build it from the command line:

```bash
xcodebuild -project sample-ios/iosApp.xcodeproj -scheme iosApp -destination 'platform=iOS Simulator,name=iPhone 17' build
```

To run on a device, set `TEAM_ID` in `sample-ios/Configuration/Config.xcconfig`.

On Android 14+ take a screenshot (power + volume down, or `adb shell input keyevent 120` on an
emulator) to open the form without touching the app's own button.

## Platform notes

| | Opens on system screenshot | Image picker |
|---|---|---|
| Android | API 34+ (`Activity.ScreenCaptureCallback`; the library declares `DETECT_SCREEN_CAPTURE`) | Photo Picker |
| iOS | Yes (`UIApplicationUserDidTakeScreenshotNotification`) | PHPicker; HEIC is converted to JPEG |
| Desktop | No — open it from a menu | AWT file dialog |
| Web | No — open it from a menu | `<input type=file>` |

The capture is of the content inside `BugReportHost` — not other windows, dialogs or system UI.
On web and desktop the content is routed through a graphics layer only for the two frames a capture
takes, because a permanent one breaks input there
([compose-multiplatform#3230](https://github.com/JetBrains/compose-multiplatform/issues/3230)).

## Build

To use an unreleased checkout from your app, add `includeBuild("path/to/kmp-bugreport")` to its
`settings.gradle.kts` and depend on the coordinates without a version.

```bash
./gradlew jvmTest                     # the shared tests, on the JVM
./gradlew compileKotlinIosSimulatorArm64 compileKotlinWasmJs compileKotlinJs compileAndroidMain
```

The Swift package uses the XCFramework from the checkout once it is built:

```bash
./gradlew :bugreport-core:assembleBugReportCoreReleaseXCFramework
swift test
```

Rebuild the XCFramework after changing `bugreport-core`.

The shared tests compile for every target; the browser test runners are disabled so no headless
browser is needed.

## Publishing

Publishing uses [com.vanniktech.maven.publish](https://vanniktech.github.io/gradle-maven-publish-plugin/)
from [.github/workflows/publish.yml](.github/workflows/publish.yml):

1. Set `VERSION_NAME` in `gradle.properties` to the release version (no `-SNAPSHOT`).
2. Run `./gradlew :bugreport-core:prepareSwiftPackageRelease` on a Mac and commit the changed
   `Package.swift`. It zips the XCFramework to `bugreport-core/build/swiftPackage/` and writes the
   version and checksum to the manifest. Keep that zip: a rebuilt one has another checksum.
3. Push a matching tag, e.g. `v0.1.0`. The workflow tests, builds every target on macOS, signs and
   uploads to the Central Portal.
4. Review the deployment at [central.sonatype.com](https://central.sonatype.com) and press
   **Publish**.
5. Create a GitHub release for the tag and attach `BugReportCore.xcframework.zip` from step 2. The
   Swift package does not resolve until it is there.

The workflow needs the repository secrets `MAVEN_CENTRAL_USERNAME`, `MAVEN_CENTRAL_PASSWORD` (a
Central Portal user token), `SIGNING_KEY` (an ASCII-armoured GPG private key) and
`SIGNING_KEY_PASSWORD`.

## Contributing

Issues and pull requests are welcome. `main` is protected: changes land through a pull request that
passes CI and is approved by the maintainer ([CODEOWNERS](.github/CODEOWNERS)). CI on pull requests
from forks starts once a maintainer approves the run.

## License

Apache License 2.0 — see [LICENSE](LICENSE).
