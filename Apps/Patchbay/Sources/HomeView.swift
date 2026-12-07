import PBDesignSystem
import PBHaptics
import PBInfrastructure
import PBMotion
import PhotosUI
import QuickLook
import SwiftUI
import UIKit

/// The home screen: who's nearby, where files go, and what's moving.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showingSettings = false
    @State private var preview: URL?

    private var service: LocalPeerService { model.service }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TransferStage(
                        me: model.deviceName,
                        target: model.target,
                        peers: service.peers,
                        transfers: service.transfers,
                        permission: service.permission
                    )

                    if service.peers.count > 1 {
                        PeerPicker(peers: service.peers, selected: model.target?.name) { name in
                            model.selectedPeer = name
                            HapticEngine.shared.play(PatchbayHaptics.tick)
                        }
                        .transition(.pbBlurScale(y: -6))
                    }

                    sendButtons

                    BrowserDropCard(server: model.webDrop)

                    transfersSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
                .animation(PatchbayMotion.fluid.animation, value: service.peers.count)
            }
            .scrollIndicators(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("PATCHBAY")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsSheet() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result, !urls.isEmpty {
                    HapticEngine.shared.play(PatchbayHaptics.soft)
                    model.sendPicked(urls)
                }
            }
            .onChange(of: photoItems) { _, items in loadPhotos(items) }
            .quickLookPreview($preview)
        }
        .onAppear { HapticEngine.shared.prewarm() }
        .onChange(of: outcomes.verified) { old, new in
            if new > old { HapticEngine.shared.play(PatchbayHaptics.success) }
        }
        .onChange(of: outcomes.failed) { old, new in
            if new > old { HapticEngine.shared.play(PatchbayHaptics.warning) }
        }
        .onChange(of: service.peers.count) { old, new in
            if new > old { HapticEngine.shared.play(PatchbayHaptics.pulse) }
        }
    }

    // MARK: Sending

    private var sendButtons: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $photoItems, maxSelectionCount: 20, matching: .any(of: [.images, .videos])) {
                Label("Photos", systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(PBColor.accent)

            Button {
                importing = true
            } label: {
                Label("Files", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .font(.pb(.callout, .semibold))
        .controlSize(.large)
        .disabled(model.target == nil)
        .opacity(model.target == nil ? 0.5 : 1)
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photoItems = []
        HapticEngine.shared.play(PatchbayHaptics.soft)
        Task {
            var urls: [URL] = []
            for item in items {
                do {
                    if let media = try await item.loadTransferable(type: PickedMedia.self) {
                        urls.append(media.url)
                    }
                } catch {
                    service.log("Could not load a photo: \(error.localizedDescription)")
                }
            }
            model.send(urls)
        }
    }

    // MARK: Transfers

    @ViewBuilder
    private var transfersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Transfers")
                .font(.pb(.headline))
                .padding(.top, 6)

            if service.transfers.isEmpty {
                Text("Files you send and receive show up here. Received files are also in Files › On My iPhone › PATCHBAY.")
                    .font(.pb(.footnote))
                    .foregroundStyle(.secondary)
            }

            ForEach(service.transfers.prefix(30)) { record in
                TransferCard(record: record)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard record.status != .active, let url = record.fileURL,
                              FileManager.default.fileExists(atPath: url.path) else { return }
                        preview = url
                    }
                    .transition(.pbBlurScale(y: -10))
            }
        }
        .animation(PatchbayMotion.fluid.animation, value: service.transfers.map(\.id))
    }

    private var outcomes: (verified: Int, failed: Int) {
        service.transfers.reduce(into: (0, 0)) { count, record in
            switch record.status {
            case .verified: count.0 += 1
            case .failed: count.1 += 1
            case .active: break
            }
        }
    }
}

/// Turns the browser drop on and shows the address to type on the computer.
private struct BrowserDropCard: View {
    let server: WebDropServer
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "globe")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(server.isRunning ? PBColor.info : Color.secondary)
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular, in: .circle)
                    .symbolEffect(.pulse, options: .repeating, isActive: server.isRunning && server.url != nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Any computer, no app")
                        .font(.pb(.subheadline, .semibold))
                    Text(server.isRunning ? "Open this address in a browser on the same Wi-Fi." : "Send files from a browser on the same Wi-Fi.")
                        .font(.pb(.caption))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Toggle("Browser drop", isOn: Binding(
                    get: { server.isRunning },
                    set: { on in
                        HapticEngine.shared.play(on ? PatchbayHaptics.rigid : PatchbayHaptics.soft)
                        if on { server.start() } else { server.stop() }
                    }
                ))
                .labelsHidden()
                .tint(PBColor.info)
            }

            if server.isRunning, let url = server.url {
                Button {
                    UIPasteboard.general.string = url
                    copied = true
                    HapticEngine.shared.play(PatchbayHaptics.tick)
                } label: {
                    HStack {
                        Text(url.replacingOccurrences(of: "http://", with: ""))
                            .font(.pbMono(.callout, .semibold))
                            .foregroundStyle(PBColor.info)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .textSelection(.enabled)
                        Spacer()
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(PBColor.info.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .transition(.pbBlurScale(y: -6))
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.6))
                    copied = false
                }
            } else if let problem = server.problem {
                Text(problem)
                    .font(.pb(.caption))
                    .foregroundStyle(PBColor.error)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(PatchbayMotion.fluid.animation, value: server.url)
    }
}

/// Chooses which nearby device files go to.
private struct PeerPicker: View {
    let peers: [DiscoveredPeer]
    let selected: String?
    let select: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(peers) { peer in
                    let isSelected = peer.name == selected
                    Button {
                        select(peer.name)
                    } label: {
                        Label(peer.name, systemImage: deviceSymbol(for: peer.platform))
                            .font(.pb(.subheadline, .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .foregroundStyle(isSelected ? PBColor.accent : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(isSelected ? .regular.tint(PBColor.accent.opacity(0.18)).interactive() : .regular.interactive(), in: .capsule)
                    .animation(PatchbayMotion.precise.animation, value: isSelected)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

/// A photo or video from the library, copied to a temporary file the app
/// can read for as long as the transfer takes. Photos hands over files with
/// random names, so they get readable ones ("Video 2026-12-07 03.41.12.mov").
struct PickedMedia: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PickedMedia(url: try copy(received.file, as: "Video"))
        }
        FileRepresentation(importedContentType: .image) { received in
            PickedMedia(url: try copy(received.file, as: "Photo"))
        }
    }

    private static func copy(_ file: URL, as kind: String) throws -> URL {
        let copy = try AppModel.temporaryCopy(of: file)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = formatter.string(from: Date())
        let ext = file.pathExtension.isEmpty ? "" : "." + file.pathExtension.lowercased()
        let named = copy.deletingLastPathComponent().appending(path: "\(kind) \(stamp)\(ext)")
        try FileManager.default.moveItem(at: copy, to: named)
        return named
    }
}
