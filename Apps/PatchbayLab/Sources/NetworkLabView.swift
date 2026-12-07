import PBDesignSystem
import PBHaptics
import PBInfrastructure
import PBMotion
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Network Lab (M1.5 spike): finds PATCHBAY devices over Bonjour and moves
/// files both ways, verified by SHA-256. The other end can be the desktop
/// peer: `python tools/desktop-peer/patchbay_peer.py serve` on a PC on the
/// same Wi-Fi.
struct NetworkLabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var service = LocalPeerService(
        name: "PB Lab iPhone",
        // Not "Inbox": Documents/Inbox is reserved by iOS for files opened from
        // other apps, and the app may not create files there.
        inbox: URL.documentsDirectory.appending(path: "Received", directoryHint: .isDirectory)
    )
    @State private var selected: String?
    @State private var importing = false
    @State private var preparing = false
    @State private var background = BackgroundTime()

    private var target: DiscoveredPeer? {
        service.peers.first { $0.name == selected } ?? service.peers.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                LabSection("This device", footer: permissionFooter) {
                    StatusCard(service: service)
                }
                LabSection("Nearby", footer: service.peers.isEmpty ? "On your PC: python tools/desktop-peer/patchbay_peer.py serve" : "Tap a device to choose where files go.") {
                    devices
                }
                LabSection("Transfers", footer: "Received files are in Files › On My iPhone › PB Lab › Received.") {
                    TransferList(service: service)
                }
                LabSection("Event log", footer: "Try sending a big file and switching apps: the log shows what iOS allows in the background.") {
                    EventLog(service: service)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Network Lab")
        .onAppear {
            service.start()
            HapticEngine.shared.prewarm()
        }
        .onDisappear { service.stop() }
        .onChange(of: scenePhase) { _, phase in phaseChanged(phase) }
        .onChange(of: outcomeCount.verified) { old, new in
            if new > old { HapticEngine.shared.play(PatchbayHaptics.success) }
        }
        .onChange(of: outcomeCount.failed) { old, new in
            if new > old { HapticEngine.shared.play(PatchbayHaptics.warning) }
        }
        .onChange(of: service.peers.count) { old, new in
            if new > old { HapticEngine.shared.play(PatchbayHaptics.pulse) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { sendPicked(url) }
        }
    }

    private var permissionFooter: String? {
        switch service.permission {
        case .denied: "Local network access is off. Turn it on in Settings › Privacy & Security › Local Network › PB Lab."
        case .unknown: "iOS asks for local network access the first time."
        case .granted: nil
        }
    }

    // MARK: Devices

    private var devices: some View {
        VStack(spacing: 16) {
            if service.peers.isEmpty {
                DeviceNode(symbol: "wifi", name: "No devices yet", state: service.permission == .denied ? .failed : .discovering)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(service.peers) { peer in
                            Button {
                                selected = peer.name
                                HapticEngine.shared.play(PatchbayHaptics.tick)
                            } label: {
                                DeviceNode(symbol: symbol(for: peer), name: peer.name, state: state(for: peer), size: 64)
                                    .opacity(target?.name == peer.name ? 1 : 0.45)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    sendTestFile()
                } label: {
                    Label(preparing ? "Preparing…" : "Send 25 MB", systemImage: "shippingbox")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(PBColor.accent)

                Button {
                    importing = true
                } label: {
                    Label("From Files", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .disabled(target == nil || preparing)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func symbol(for peer: DiscoveredPeer) -> String {
        switch peer.platform {
        case "windows": "pc"
        case "ios": "iphone"
        case "macos": "laptopcomputer"
        default: "desktopcomputer"
        }
    }

    private func state(for peer: DiscoveredPeer) -> DeviceNodeState {
        guard let latest = service.transfers.first(where: { $0.peer == peer.name }) else { return .idle }
        switch latest.status {
        case .active: return .connecting
        case .verified: return .connected
        case .failed: return .failed
        }
    }

    private var outcomeCount: (verified: Int, failed: Int) {
        service.transfers.reduce(into: (0, 0)) { count, record in
            switch record.status {
            case .verified: count.0 += 1
            case .failed: count.1 += 1
            case .active: break
            }
        }
    }

    // MARK: Sending

    private func sendTestFile() {
        guard let peer = target else { return }
        preparing = true
        HapticEngine.shared.play(PatchbayHaptics.soft)
        Task {
            let url = await Task.detached(priority: .userInitiated) {
                Self.makeTestFile(megabytes: 25)
            }.value
            preparing = false
            if let url { service.send(url, to: peer) } else { service.log("Could not create the test file") }
        }
    }

    private func sendPicked(_ url: URL) {
        guard let peer = target else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let copy = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
            let destination = copy.appending(path: url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: destination)
            HapticEngine.shared.play(PatchbayHaptics.soft)
            service.send(destination, to: peer)
        } catch {
            service.log("Could not read \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Random bytes, so compression anywhere on the path can't flatter the speed.
    nonisolated private static func makeTestFile(megabytes: Int) -> URL? {
        let url = FileManager.default.temporaryDirectory.appending(path: "PATCHBAY test \(megabytes) MB.bin")
        let count = megabytes * 1024 * 1024
        var data = Data(count: count)
        data.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress { arc4random_buf(base, count) }
        }
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    // MARK: Background

    private func phaseChanged(_ phase: ScenePhase) {
        let active = service.transfers.contains { $0.status == .active }
        switch phase {
        case .background:
            if active {
                background.begin { service.log($0) }
                service.log(String(format: "App in background with a transfer running · iOS grants %.0f s", UIApplication.shared.backgroundTimeRemaining))
            } else {
                service.log("App in background")
            }
        case .active:
            background.end()
            service.log("App in foreground")
            service.resume()
        default:
            break
        }
    }
}

/// Asks iOS for extra time when the app leaves the screen mid-transfer and
/// logs when that time runs out.
@MainActor
private final class BackgroundTime {
    private var task: UIBackgroundTaskIdentifier = .invalid

    func begin(log: @escaping @MainActor (String) -> Void) {
        guard task == .invalid else { return }
        let started = Date()
        task = UIApplication.shared.beginBackgroundTask(withName: "PATCHBAY transfer") { [weak self] in
            MainActor.assumeIsolated {
                log(String(format: "Background time expired after %.0f s", Date().timeIntervalSince(started)))
                self?.end()
            }
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

// MARK: - Pieces

private struct StatusCard: View {
    let service: LocalPeerService

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "iphone")
                .font(.title2)
                .foregroundStyle(PBColor.accent)
                .frame(width: 44, height: 44)
                .glassEffect(.regular, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.advertisedName)
                    .font(.pb(.headline))
                Text(statusText)
                    .font(.pb(.caption))
                    .foregroundStyle(statusColor)
            }
            Spacer()
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var statusText: String {
        switch service.permission {
        case .granted: service.isRunning ? "Visible on this Wi-Fi" : "Stopped"
        case .denied: "Local network access denied"
        case .unknown: service.isRunning ? "Starting…" : "Stopped"
        }
    }

    private var statusColor: Color {
        switch service.permission {
        case .granted: PBColor.success
        case .denied: PBColor.error
        case .unknown: Color.secondary
        }
    }
}

private struct TransferList: View {
    let service: LocalPeerService

    var body: some View {
        VStack(spacing: 0) {
            if service.transfers.isEmpty {
                Text("Nothing sent or received yet.")
                    .font(.pb(.subheadline))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            }
            ForEach(service.transfers.prefix(8)) { record in
                TransferRow(record: record)
                if record.id != service.transfers.prefix(8).last?.id {
                    Divider().padding(.leading, 18)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground))
    }
}

private struct TransferRow: View {
    let record: TransferRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: record.direction == .incoming ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                    .foregroundStyle(tint)
                Text(record.name)
                    .font(.pb(.subheadline, .medium))
                    .lineLimit(1)
                Spacer()
                Text(LocalPeerService.format(bytes: record.total))
                    .font(.pbMono(.caption))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: record.fraction)
                .tint(tint)
            HStack {
                Text(detail)
                Spacer()
                Text(String(format: "%.1f MB/s", record.throughput / 1_000_000))
            }
            .font(.pbMono(.caption2))
            .foregroundStyle(.secondary)
        }
        .padding(18)
    }

    private var tint: Color {
        switch record.status {
        case .active: PBColor.accent
        case .verified: PBColor.success
        case .failed: PBColor.error
        }
    }

    private var detail: String {
        let peer = record.direction == .incoming ? "from \(record.peer)" : "to \(record.peer)"
        switch record.status {
        case .active: return peer
        case .verified(let sha): return "\(peer) · sha256 \(sha.prefix(10))… ✓"
        case .failed(let message): return "\(peer) · \(message)"
        }
    }
}

private struct EventLog: View {
    let service: LocalPeerService

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(service.events.suffix(40).reversed()) { event in
                HStack(alignment: .top, spacing: 8) {
                    Text(event.time.formatted(.dateTime.hour().minute().second()))
                        .foregroundStyle(.tertiary)
                    Text(event.text)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.pbMono(.caption2))
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
    }
}
