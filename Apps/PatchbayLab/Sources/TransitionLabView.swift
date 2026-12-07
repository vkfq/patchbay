import PBDesignSystem
import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// Transition Lab: continuity between states. One surface morphs instead of
/// views swapping; backgrounds step back; numbers roll.
struct TransitionLabView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                LabSection("Morphing menu", footer: "One surface is the button, the menu and the toast. Pick “Remind me later”.") {
                    MorphingMenuSample()
                }
                LabSection("Depth", footer: "The screen steps back while the actions come forward.") {
                    ActionGridSample()
                }
                LabSection("Zoom", footer: "Open a file, then swipe down or back to return.") {
                    ZoomSample()
                }
                LabSection("Rolling numbers", footer: nil) {
                    CounterSample()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Transition Lab")
        .onAppear { HapticEngine.shared.prewarm() }
    }
}

private struct LabSection<Content: View>: View {
    let title: String
    let footer: String?
    let content: Content

    init(_ title: String, footer: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            content
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Morphing menu → toast (reference 4)

private struct MorphingMenuSample: View {
    enum Surface { case closed, menu, toast }

    struct Item: Identifiable {
        let symbol: String
        let title: String
        var destructive = false
        var id: String { title }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var surface: Surface = .closed
    @State private var dismissal: Task<Void, Never>?

    private let items = [
        Item(symbol: "clock", title: "Remind me later"),
        Item(symbol: "bell.slash", title: "Mute device"),
        Item(symbol: "arrow.triangle.2.circlepath", title: "Pair again"),
        Item(symbol: "trash", title: "Forget device", destructive: true),
    ]
    private let stageHeight: CGFloat = 330
    private let inset: CGFloat = 16
    private let buttonSide: CGFloat = 52
    private let menuWidth: CGFloat = 236
    private let rowHeight: CGFloat = 46
    private let toastHeight: CGFloat = 60

    private var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.22) : PatchbayMotion.fluid.animation
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let frame = rect(for: surface, width: width)
            let shape = RoundedRectangle(cornerRadius: radius(for: surface), style: .continuous)

            ZStack(alignment: .topLeading) {
                backdrop
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if surface == .menu { set(.closed, haptic: PatchbayHaptics.soft) }
                    }

                ZStack(alignment: .topLeading) {
                    if surface == .closed {
                        Button {
                            set(.menu, haptic: PatchbayHaptics.soft)
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.title3.weight(.semibold))
                                .frame(width: buttonSide, height: buttonSide)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Device options")
                        .transition(.pbBlurScale(blur: 6, scale: 0.5))
                    }

                    VStack(spacing: 0) {
                        if surface == .menu {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                row(item)
                                    .transition(AsymmetricTransition(
                                        insertion: BlurScaleTransition(blur: 10, scale: 0.94, offset: CGSize(width: 0, height: 10))
                                            .animation(animation.delay(Stagger.delay(Double(index), initial: 0.05))),
                                        removal: .opacity
                                    ))
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .frame(width: menuWidth, alignment: .leading)

                    if surface == .toast {
                        toast(width: width - inset * 2)
                            .transition(AsymmetricTransition(
                                insertion: BlurScaleTransition(blur: 8, scale: 0.96)
                                    .animation(animation.delay(0.08)),
                                removal: BlurScaleTransition(blur: 6, scale: 0.9)
                            ))
                    }
                }
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .background(.thickMaterial, in: shape)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
                .shadow(color: .black.opacity(surface == .closed ? 0.14 : 0.24), radius: surface == .closed ? 10 : 26, y: 10)
                .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(height: stageHeight)
    }

    private var backdrop: some View {
        ZStack(alignment: .topLeading) {
            Color(.secondarySystemGroupedBackground)
            DitherFill(tint: PBColor.info.opacity(0.35), pattern: .dots, cell: 11)
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "desktopcomputer")
                    .font(.largeTitle)
                    .foregroundStyle(PBColor.info)
                Text("Workstation")
                    .font(.title2.weight(.semibold))
                Text("Connected · 5 GHz")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 22)
            .padding(.top, 96)
        }
    }

    private func row(_ item: Item) -> some View {
        Button {
            if item.title == "Remind me later" {
                set(.toast, haptic: PatchbayHaptics.rigid)
                scheduleDismissal()
            } else {
                set(.closed, haptic: PatchbayHaptics.tick)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol)
                    .frame(width: 22)
                Text(item.title)
                Spacer(minLength: 0)
            }
            .foregroundStyle(item.destructive ? PBColor.error : Color.primary)
            .padding(.horizontal, 16)
            .frame(width: menuWidth, height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    private func toast(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.fill")
                .font(.title3)
                .foregroundStyle(PBColor.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Reminder set")
                    .font(.subheadline.weight(.semibold))
                Text("Workstation · in 1 hour")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Undo") {
                dismissal?.cancel()
                set(.closed, haptic: PatchbayHaptics.tick)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(PBColor.accent)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .frame(width: width, height: toastHeight)
    }

    private func set(_ next: Surface, haptic: HapticCue) {
        withAnimation(animation) { surface = next }
        HapticEngine.shared.play(haptic)
    }

    private func scheduleDismissal() {
        dismissal?.cancel()
        dismissal = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, surface == .toast else { return }
            set(.closed, haptic: PatchbayHaptics.soft)
        }
    }

    private func rect(for surface: Surface, width: CGFloat) -> CGRect {
        switch surface {
        case .closed:
            return CGRect(x: width - inset - buttonSide, y: stageHeight - inset - buttonSide, width: buttonSide, height: buttonSide)
        case .menu:
            let height = CGFloat(items.count) * rowHeight + 12
            return CGRect(x: width - inset - menuWidth, y: stageHeight - inset - height, width: menuWidth, height: height)
        case .toast:
            return CGRect(x: inset, y: inset, width: width - inset * 2, height: toastHeight)
        }
    }

    private func radius(for surface: Surface) -> CGFloat {
        switch surface {
        case .closed: buttonSide / 2
        case .menu: 24
        case .toast: toastHeight / 2
        }
    }
}

private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.primary.opacity(0.08) : Color.clear)
    }
}

// MARK: - Depth: "+" → action grid (reference 7)

private struct ActionGridSample: View {
    struct Action: Identifiable {
        let symbol: String
        let title: String
        let tint: Color
        var id: String { title }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false
    @State private var last: String?

    private let actions = [
        Action(symbol: "folder.fill", title: "Folder", tint: PBColor.warning),
        Action(symbol: "qrcode.viewfinder", title: "Scan QR", tint: PBColor.info),
        Action(symbol: "text.cursor", title: "Text", tint: PBColor.success),
        Action(symbol: "doc.fill", title: "File", tint: PBColor.accent),
        Action(symbol: "photo.fill", title: "Photo", tint: Color(red: 0.95, green: 0.45, blue: 0.75)),
        Action(symbol: "doc.on.clipboard.fill", title: "Clipboard", tint: PBColor.info),
    ]
    private let recent = ["Design review.pdf", "IMG_2048.HEIC", "Interview.m4a", "Build 1.4.zip"]

    private var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.22) : PatchbayMotion.fluid.animation
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            screen
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .scaleEffect(open && !reduceMotion ? 0.92 : 1)
                .blur(radius: open && !reduceMotion ? 8 : 0)
                .overlay {
                    Color.black.opacity(open ? 0.32 : 0)
                        .allowsHitTesting(open)
                        .onTapGesture { toggle() }
                }

            VStack(spacing: 22) {
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(0..<2, id: \.self) { row in
                        GridRow {
                            ForEach(0..<3, id: \.self) { column in
                                let index = row * 3 + column
                                ZStack {
                                    if open {
                                        tile(actions[index])
                                            .transition(AsymmetricTransition(
                                                insertion: BlurScaleTransition(blur: 12, scale: 0.6, offset: CGSize(width: 0, height: 24))
                                                    .animation(animation.delay(Stagger.delay(distanceFromButton(row: row, column: column), step: 0.045))),
                                                removal: BlurScaleTransition(blur: 8, scale: 0.8, offset: CGSize(width: 0, height: 12))
                                            ))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 86)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)

                Button(action: toggle) {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .rotationEffect(.degrees(open ? 135 : 0))
                        .frame(width: 60, height: 60)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(open ? "Close" : "New transfer")
            }
            .padding(.bottom, 18)
        }
        .frame(height: 400)
        .background(Color.black)
    }

    private var screen: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(last.map { "\($0) · ready to send" } ?? "Recent")
                .font(.headline)
                .contentTransition(.opacity)
            ForEach(recent, id: \.self) { name in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(PBColor.accent.opacity(0.18))
                        .frame(width: 38, height: 38)
                        .overlay(Image(systemName: "doc").foregroundStyle(PBColor.accent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.subheadline.weight(.medium))
                        Text("Workstation").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func tile(_ action: Action) -> some View {
        Button {
            last = action.title
            HapticEngine.shared.play(PatchbayHaptics.rigid)
            withAnimation(animation) { open = false }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: action.symbol)
                    .font(.title2)
                    .foregroundStyle(action.tint)
                Text(action.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
            }
        }
        .buttonStyle(PressScaleStyle())
    }

    /// Tiles nearest the button enter first, so the grid unfolds from it.
    private func distanceFromButton(row: Int, column: Int) -> Double {
        Double(1 - row) * 1.6 + Double(abs(column - 1))
    }

    private func toggle() {
        withAnimation(animation) { open.toggle() }
        HapticEngine.shared.play(PatchbayHaptics.soft)
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(PatchbayMotion.precise.animation, value: configuration.isPressed)
    }
}

// MARK: - Zoom: card → detail

private struct ZoomFile: Identifiable {
    let id: String
    let symbol: String
    let size: String
    let tint: Color
    let pattern: DitherPattern
}

private struct ZoomSample: View {
    @Namespace private var zoom

    private let files = [
        ZoomFile(id: "Moodboard.png", symbol: "photo.fill", size: "8.2 MB", tint: PBColor.accent, pattern: .dots),
        ZoomFile(id: "Launch cut.mov", symbol: "film.fill", size: "412 MB", tint: PBColor.info, pattern: .diagonal),
        ZoomFile(id: "Contract.pdf", symbol: "doc.text.fill", size: "1.1 MB", tint: PBColor.success, pattern: .checker),
    ]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(files) { file in
                NavigationLink {
                    ZoomDetailView(file: file)
                        .navigationTransition(.zoom(sourceID: file.id, in: zoom))
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        thumbnail(file)
                            .matchedTransitionSource(id: file.id, in: zoom)
                        Text(file.id)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Text(file.size)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { HapticEngine.shared.play(PatchbayHaptics.soft) })
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func thumbnail(_ file: ZoomFile) -> some View {
        ZStack {
            Color(.tertiarySystemGroupedBackground)
            DitherFill(tint: file.tint, pattern: file.pattern, cell: 6)
            Image(systemName: file.symbol)
                .font(.title)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 6)
        }
        .frame(height: 112)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct ZoomDetailView: View {
    let file: ZoomFile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ZStack {
                    Color(.tertiarySystemGroupedBackground)
                    DitherFill(tint: file.tint, pattern: file.pattern, cell: 9)
                    Image(systemName: file.symbol)
                        .font(.system(size: 64))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 12)
                }
                .frame(height: 340)

                VStack(alignment: .leading, spacing: 6) {
                    Text(file.id)
                        .font(.title2.weight(.semibold))
                    Text("\(file.size) · from Workstation · 2 min ago")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)

                Button {
                    HapticEngine.shared.play(PatchbayHaptics.success)
                } label: {
                    Label("Send to iPad", systemImage: "arrow.up.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(file.tint)
                .padding(.horizontal, 20)
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(file.id)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Rolling numbers

private struct CounterSample: View {
    @State private var files = 12
    @State private var speed = 84.2
    @State private var live = false

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(files)")
                        .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: Double(files)))
                    Text("files")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(speed.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 32, weight: .medium, design: .monospaced))
                        .contentTransition(.numericText(value: speed))
                    Text("MB/s")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button { change(-1) } label: {
                    Image(systemName: "minus").frame(width: 36, height: 28)
                }
                .accessibilityLabel("Remove a file")
                Button { change(1) } label: {
                    Image(systemName: "plus").frame(width: 36, height: 28)
                }
                .accessibilityLabel("Add a file")
                Button("+25") { change(25) }
                Spacer()
                Toggle("Live", isOn: $live)
                    .fixedSize()
            }
            .buttonStyle(.bordered)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .task(id: live) {
            guard live else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                if Task.isCancelled { break }
                withAnimation(PatchbayMotion.precise.animation) {
                    speed = min(max(speed + Double.random(in: -14...14), 12), 160)
                }
            }
        }
    }

    private func change(_ delta: Int) {
        withAnimation(PatchbayMotion.precise.animation) { files = max(0, files + delta) }
        HapticEngine.shared.play(PatchbayHaptics.tick)
    }
}
