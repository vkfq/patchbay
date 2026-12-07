import Foundation
import Observation
import PBInfrastructure
import SwiftUI
import UIKit

/// App-wide state: the network service, this device's name and which
/// device files go to.
@MainActor
@Observable
final class AppModel {
    private(set) var service: LocalPeerService
    /// Lets a browser on the same Wi-Fi send and fetch files.
    private(set) var webDrop: WebDropServer
    /// Name of the device the user picked; falls back to the first one seen.
    var selectedPeer: String?

    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    /// Received files live here; the Files app shows them under
    /// On My iPhone › PATCHBAY › Received. (`Documents/Inbox` is reserved by
    /// iOS and not writable.)
    static let inbox = URL.documentsDirectory.appending(path: "Received", directoryHint: .isDirectory)
    private static let nameKey = "deviceName"

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.nameKey)
        let service = LocalPeerService(name: saved ?? UIDevice.current.name, inbox: Self.inbox)
        self.service = service
        webDrop = WebDropServer(service: service)
    }

    var deviceName: String { service.advertisedName }

    var target: DiscoveredPeer? {
        service.peers.first { $0.name == selectedPeer } ?? service.peers.first
    }

    var hasActiveTransfers: Bool {
        service.transfers.contains { $0.status == .active }
    }

    func start() {
        service.start()
    }

    /// Restarts advertising under a new name. Transfer history starts over.
    func rename(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != service.advertisedName else { return }
        UserDefaults.standard.set(trimmed, forKey: Self.nameKey)
        let browserWasOn = webDrop.isRunning
        webDrop.stop()
        service.stop()
        service = LocalPeerService(name: trimmed, inbox: Self.inbox)
        webDrop = WebDropServer(service: service)
        service.start()
        if browserWasOn { webDrop.start() }
    }

    /// Sends files that are already readable by the app (temporary copies).
    func send(_ urls: [URL]) {
        guard let target else { return }
        for url in urls { service.send(url, to: target) }
    }

    /// Copies files picked in the Files app out of their security scope, so
    /// the transfer can read them after the picker is gone.
    func sendPicked(_ urls: [URL]) {
        var copies: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                copies.append(try Self.temporaryCopy(of: url))
            } catch {
                service.log("Could not read \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        send(copies)
    }

    nonisolated static func temporaryCopy(of url: URL) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    // MARK: App lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            // Ask iOS for time to finish running transfers.
            if hasActiveTransfers, backgroundTask == .invalid {
                backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "PATCHBAY transfer") { [weak self] in
                    MainActor.assumeIsolated { self?.endBackgroundTask() }
                }
            }
        case .active:
            endBackgroundTask()
            // iOS drops Bonjour advertising while the app is suspended.
            service.resume()
            webDrop.resume()
        default:
            break
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
