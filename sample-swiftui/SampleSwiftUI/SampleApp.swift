import SwiftUI
import BugReportUI

/// The Trip Planner sample, in SwiftUI with the BugReportUI package — the same app and the same
/// report form as the Compose sample in sample/, on iPhone and Mac. "Book" always fails: report it
/// with the bug button (or, on iOS, by taking a screenshot), then see what the sender got in Inbox.
@main
struct SampleApp: App {
    @StateObject private var store = SampleStore()
    @StateObject private var controller = BugReportController()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store, controller: controller)
                .bugReportHost(
                    controller: controller,
                    config: BugReportConfig(displayMode: store.fullScreen ? .fullScreen : .dialog),
                    logs: { store.logs.export() },
                    metadata: { ["app": "Trip Planner sample", "version": "1.0"] }
                ) { report in
                    // A real app would upload the report; the sample keeps it to show in Inbox.
                    try await Task.sleep(nanoseconds: 600_000_000)
                    store.inbox.insert(report, at: 0)
                }
        }
    }
}

@MainActor
final class SampleStore: ObservableObject {
    let logs = DiagnosticLogBuffer()
    @Published var inbox: [BugReport] = []
    @Published var fullScreen = false

    init() {
        logs.append(level: "INFO", tag: "App", message: "Trip Planner started")
    }
}
