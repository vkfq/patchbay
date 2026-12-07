import PBDesignSystem
import PBHaptics
import PBInfrastructure
import PBMotion
import PBRender
import SwiftUI
import UIKit

/// The hero of the home screen: this device on the left, the other one on
/// the right, and while a transfer runs, the file breaks into dots that
/// stream across in the direction the bytes go.
///
/// The stage only reads transfer state; a choreography maps each change
/// (started, verified, failed) onto the dots and the orbs.
struct TransferStage: View {
    let me: String
    let target: DiscoveredPeer?
    let peers: [DiscoveredPeer]
    let transfers: [TransferRecord]
    let permission: LocalNetworkPermission

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var field = DotField(shape: .symbol("doc.fill"))
    @State private var choreographer = Choreographer()
    @State private var focusID: String?
    @State private var dotsVisible = false
    @State private var link: DeviceNodeState = .idle
    @State private var incoming = false
    @State private var width: CGFloat = 0

    private let height: CGFloat = 250
    private let inset: CGFloat = 58

    private var active: TransferRecord? {
        transfers.first { $0.status == .active }
    }

    private var focus: TransferRecord? {
        transfers.first { $0.id == focusID }
    }

    /// The device on the right: whoever the running transfer is with, or
    /// the one files will go to next.
    private var other: (name: String, symbol: String)? {
        if let focus, link != .idle {
            let platform = peers.first { $0.name == focus.peer }?.platform
                ?? (focus.peer.hasPrefix("Browser") ? "web" : nil)
            return (focus.peer, deviceSymbol(for: platform))
        }
        if let target {
            return (target.name, deviceSymbol(for: target.platform))
        }
        return nil
    }

    var body: some View {
        ZStack {
            if let other {
                linkStage(other: other)
                    .transition(.pbBlurScale)
            } else {
                searching
                    .transition(.pbBlurScale)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(colorScheme == .dark ? Color.black : Color(white: 0.965))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            width = newWidth
            aim()
        }
        .animation(PatchbayMotion.fluid.animation, value: other?.name)
        .onChange(of: active?.id, initial: true) { _, id in
            if let id, let record = active { start(record, id: id) }
        }
        .onChange(of: focus?.status) { _, status in
            guard let status, active == nil else { return }
            switch status {
            case .verified: finish(failed: false)
            case .failed: finish(failed: true)
            case .active: break
            }
        }
        .onChange(of: colorScheme, initial: true) { _, scheme in style(for: scheme) }
        .onDisappear { choreographer.cancel() }
    }

    // MARK: Pieces

    private func linkStage(other: (name: String, symbol: String)) -> some View {
        ZStack {
            DotFieldView(field: field)
                .opacity(dotsVisible ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            HStack(alignment: .center) {
                node(symbol: "iphone", name: me, state: link == .failed ? .idle : link, size: 40)
                Spacer(minLength: 0)
                node(symbol: other.symbol, name: other.name, state: link, size: 52)
            }
            .padding(.horizontal, 6)

            caption
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 16)
        }
        .accessibilityElement(children: .combine)
    }

    private func node(symbol: String, name: String, state: DeviceNodeState, size: CGFloat) -> some View {
        VStack(spacing: 0) {
            DeviceNode(symbol: symbol, name: name, state: state, size: size, showsLabel: false)
            Text(name)
                .font(.pb(.caption, .medium))
                .lineLimit(1)
                .frame(maxWidth: inset * 2)
                .offset(y: -10)
        }
        .frame(width: inset * 2)
    }

    @ViewBuilder
    private var caption: some View {
        Group {
            if let focus, link != .idle {
                switch focus.status {
                case .active:
                    Text(focus.direction == .incoming ? "Receiving \(focus.name)" : "Sending \(focus.name)")
                        .foregroundStyle(.secondary)
                case .verified:
                    Label(focus.direction == .incoming ? "Received and verified" : "Delivered and verified", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(PBColor.success)
                case .failed:
                    Label("Transfer failed", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(PBColor.error)
                }
            } else {
                Text("Ready to send")
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.pb(.footnote, .medium))
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 24)
        .contentTransition(.opacity)
        .animation(PatchbayMotion.precise.animation, value: captionKey)
    }

    private var captionKey: String {
        guard let focus, link != .idle else { return "idle" }
        return "\(focus.id)-\(focus.status)"
    }

    private var searching: some View {
        VStack(spacing: 4) {
            DeviceNode(
                symbol: permission == .denied ? "wifi.slash" : "wifi",
                name: permission == .denied ? "Local network is off" : "Looking for devices",
                state: permission == .denied ? .failed : .discovering,
                size: 58
            )
            if permission == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.pb(.footnote, .semibold))
                .buttonStyle(.glass)
            } else {
                Text("Open PATCHBAY on another device on this Wi-Fi.")
                    .font(.pb(.footnote))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
        }
    }

    // MARK: Choreography

    /// Points the stream at the receiving orb (unit coordinates, centre 0).
    private func aim() {
        guard width > 0 else { return }
        let x = (width - 6 - inset) / width - 0.5
        field.flowTarget = CGPoint(x: incoming ? -x : x, y: -0.04)
    }

    private func style(for scheme: ColorScheme) {
        field.color = accentRGBA(for: scheme)
        field.additive = scheme == .dark
        field.apply(scheme == .dark ? .spectrum : .clean)
        field.shapeScale = 0.3
        field.spacing = 5
    }

    private func accentRGBA(for scheme: ColorScheme) -> SIMD4<Float> {
        let rgb: SIMD4<Float> = scheme == .dark
            ? SIMD4(0xA7, 0x8B, 0xFA, 0xFF)
            : SIMD4(0x79, 0x5D, 0xDE, 0xFF)
        return rgb / 255
    }

    private func start(_ record: TransferRecord, id: String) {
        focusID = id
        incoming = record.direction == .incoming
        aim()
        style(for: colorScheme)
        field.shape = .symbol(FileKind(fileName: record.name).symbol)

        if reduceMotion {
            choreographer.play(CueSheet("stage.start.reduced") {
                Beat.at(0, animation: .easeInOut(duration: 0.25)) { link = .connecting }
            })
            return
        }
        // The file gathers into its icon between the devices, then streams.
        choreographer.play(CueSheet("stage.start") {
            Beat.at(0) { field.behavior = .assemble }
            Beat.at(0, animation: .easeOut(duration: 0.35)) {
                dotsVisible = true
                link = .connecting
            }
            Beat.at(0.55) { field.behavior = .flow }
        })
    }

    private func finish(failed: Bool) {
        if reduceMotion {
            choreographer.play(CueSheet("stage.finish.reduced") {
                Beat.at(0, animation: .easeInOut(duration: 0.25)) { link = failed ? .failed : .connected }
                Beat.at(2.4, animation: .easeInOut(duration: 0.4)) { link = .idle }
            })
            return
        }
        choreographer.play(CueSheet(failed ? "stage.failed" : "stage.verified") {
            Beat.at(0, animation: PatchbayMotion.fluid.animation) {
                if failed { field.color = SIMD4(1, 0.47, 0.52, 1) }
                field.behavior = .dissolve
                link = failed ? .failed : .connected
            }
            if !failed {
                Beat.at(0.05) { field.burst(strength: 520) }
            }
            Beat.at(1.1, animation: .easeOut(duration: 0.6)) { dotsVisible = false }
            Beat.at(2.6, animation: PatchbayMotion.cinematic.animation) { link = .idle }
            Beat.at(2.6) { style(for: colorScheme) }
        })
    }
}
