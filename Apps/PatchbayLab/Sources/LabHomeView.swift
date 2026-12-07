import PBDesignSystem
import SwiftUI

enum Lab: String, CaseIterable, Identifiable {
    case physics, particles, materials, transitions, haptics, components, network

    var id: String { rawValue }

    var title: String {
        switch self {
        case .physics: "Physics Lab"
        case .particles: "Particle Lab"
        case .materials: "Material Lab"
        case .transitions: "Transition Lab"
        case .haptics: "Haptic Lab"
        case .components: "Components"
        case .network: "Network Lab"
        }
    }

    var subtitle: String {
        switch self {
        case .physics: "Spring · Inertia · Gestures"
        case .particles: "Dissolve · Flow · Assemble · Burst"
        case .materials: "Glass · Rim light · Dither"
        case .transitions: "Morph · Depth · Continuity"
        case .haptics: "Patterns · Timing · Sync"
        case .components: "Toggle · Hold · Mosaic · Device · Dissolve"
        case .network: "Bonjour · Transfer · Background"
        }
    }

    var symbol: String {
        switch self {
        case .physics: "point.topleft.down.to.point.bottomright.curvepath"
        case .particles: "circle.grid.3x3"
        case .materials: "square.on.square.intersection.dashed"
        case .transitions: "rectangle.portrait.on.rectangle.portrait.angled"
        case .haptics: "waveform.path"
        case .components: "square.stack.3d.up"
        case .network: "antenna.radiowaves.left.and.right"
        }
    }
}

struct LabHomeView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Lab.allCases) { lab in
                        NavigationLink(value: lab) {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lab.title)
                                    Text(lab.subtitle)
                                        .font(.pb(.footnote))
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: lab.symbol)
                            }
                        }
                    }
                } footer: {
                    Text("PATCHBAY INTERNAL DEVELOPMENT TOOL")
                        .font(.pbMono(.caption2))
                }
            }
            .navigationTitle("LAB / 001")
            .navigationDestination(for: Lab.self) { lab in
                switch lab {
                case .physics: PhysicsLabView()
                case .haptics: HapticLabView()
                case .particles: ParticleLabView()
                case .materials: MaterialLabView()
                case .transitions: TransitionLabView()
                case .components: ComponentsLabView()
                case .network: NetworkLabView()
                }
            }
        }
    }
}

struct LabPlaceholderView: View {
    let lab: Lab

    var body: some View {
        ContentUnavailableView(lab.title, systemImage: lab.symbol, description: Text("Milestone M1"))
            .navigationTitle(lab.title)
    }
}
