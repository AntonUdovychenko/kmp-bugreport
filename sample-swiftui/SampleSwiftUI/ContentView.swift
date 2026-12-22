import SwiftUI
import BugReportUI

struct ContentView: View {
    @ObservedObject var store: SampleStore
    @ObservedObject var controller: BugReportController
    @State private var tab = Tab.trips

    enum Tab { case trips, inbox }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                TripsScreen(logs: store.logs)
                    .navigationTitle("Trip Planner")
                    .toolbar { actions }
            }
            .tabItem { Label("Trips", systemImage: "suitcase.rolling") }
            .tag(Tab.trips)

            NavigationStack {
                InboxScreen(inbox: store.inbox)
                    .navigationTitle("Received reports")
                    .toolbar { actions }
            }
            .tabItem { Label("Inbox", systemImage: "tray") }
            .badge(store.inbox.count)
            .tag(Tab.inbox)
        }
    }

    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                store.fullScreen.toggle()
            } label: {
                Label(
                    store.fullScreen ? "Open reports as a popup" : "Open reports full screen",
                    systemImage: store.fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                )
            }
            Button(action: controller.open) {
                Label("Report a bug", systemImage: "ladybug")
            }
        }
    }
}

private struct Trip: Identifiable {
    let city: String
    let country: String
    let dates: String
    let price: String
    let colors: [Color]
    var id: String { city }
}

private let trips = [
    Trip(city: "Lisbon", country: "Portugal", dates: "12 – 16 May", price: "€840", colors: [Color(red: 0, green: 0.54, blue: 0.48), Color(red: 0.12, green: 0.53, blue: 0.9)]),
    Trip(city: "Kyoto", country: "Japan", dates: "3 – 11 Apr", price: "€2,310", colors: [Color(red: 0.85, green: 0.11, blue: 0.38), Color(red: 0.56, green: 0.14, blue: 0.67)]),
    Trip(city: "Reykjavík", country: "Iceland", dates: "20 – 24 Feb", price: "€1,120", colors: [Color(red: 0.22, green: 0.29, blue: 0.67), Color(red: 0, green: 0.67, blue: 0.76)]),
    Trip(city: "Marrakesh", country: "Morocco", dates: "8 – 13 Oct", price: "€690", colors: [Color(red: 0.96, green: 0.32, blue: 0.12), Color(red: 1, green: 0.7, blue: 0)]),
]

private struct TripsScreen: View {
    let logs: DiagnosticLogBuffer
    @State private var booking: Set<String> = []
    @State private var failed: Set<String> = []

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                ForEach(trips) { trip in
                    TripCard(trip: trip, booking: booking.contains(trip.city), failed: failed.contains(trip.city)) {
                        book(trip)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    private func book(_ trip: Trip) {
        booking.insert(trip.city)
        failed.remove(trip.city)
        logs.append(level: "INFO", tag: "Booking", message: "POST /bookings city=\(trip.city) token=demo-session-7f3a")
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            // The bug the sample asks you to report. The token above is redacted before it ever
            // reaches the log buffer.
            logs.append(level: "ERROR", tag: "Booking", message: "POST /bookings failed: HTTP 502 Bad Gateway")
            booking.remove(trip.city)
            failed.insert(trip.city)
        }
    }
}

private struct TripCard: View {
    let trip: Trip
    let booking: Bool
    let failed: Bool
    let onBook: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: trip.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading) {
                    Text(trip.city).font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                    Text(trip.country).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                }
                .padding(16)
            }
            .frame(height: 120)
            HStack {
                VStack(alignment: .leading) {
                    Text(trip.dates)
                    Text(trip.price).font(.headline)
                }
                Spacer()
                Button(action: onBook) {
                    if booking { ProgressView().controlSize(.small) } else { Text("Book") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(booking)
            }
            .padding(16)
            if failed {
                Label("Booking failed. Please try again later.", systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Color(red: 0.25, green: 0, blue: 0.04))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.98, green: 0.87, blue: 0.86))
            }
        }
        .background(Color.gray.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

private struct InboxScreen: View {
    let inbox: [BugReport]

    var body: some View {
        if inbox.isEmpty {
            Text("Reports you send show up here, exactly as your sender receives them.\n\nTap the bug icon to file one.")
                .foregroundStyle(.secondary)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach(Array(inbox.enumerated()), id: \.offset) { _, report in ReportCard(report: report) }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct ReportCard: View {
    let report: BugReport

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(report.plainTextDescription.components(separatedBy: "\n").first ?? "").font(.headline)
            Caption("description (Markdown)")
            Text(report.description)
                .font(.system(.caption, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            if !report.images.isEmpty {
                Caption("images (\(report.images.count) JPEG, \(report.images.reduce(0) { $0 + $1.data.count } / 1024) KB)")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(report.images.enumerated()), id: \.offset) { _, image in
                            if let decoded = PlatformImage(data: image.data) {
                                Image(platformImage: decoded).resizable().scaledToFit().frame(height: 140).clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
            if let logs = report.logs {
                Caption("logs (redacted)")
                Text(logs.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Caption("device")
            Text(report.device.description).font(.caption)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.caption2.weight(.medium)).foregroundStyle(.tint)
    }
}

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}
