import PBDesignSystem
import PBRender
import SwiftUI
import UniformTypeIdentifiers

/// What kind of file a transfer carries: decides its icon, color and dot
/// texture, so a glance at the mosaic says "video" or "document".
enum FileKind {
    case image, video, audio, document, archive, other

    init(fileName: String) {
        let ext = (fileName as NSString).pathExtension
        guard let type = UTType(filenameExtension: ext) else {
            self = .other
            return
        }
        if type.conforms(to: .image) {
            self = .image
        } else if type.conforms(to: .movie) || type.conforms(to: .video) {
            self = .video
        } else if type.conforms(to: .audio) {
            self = .audio
        } else if type.conforms(to: .archive) {
            self = .archive
        } else if type.conforms(to: .text) || type.conforms(to: .pdf) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet) || type.conforms(to: .compositeContent) {
            self = .document
        } else {
            self = .other
        }
    }

    var symbol: String {
        switch self {
        case .image: "photo.fill"
        case .video: "film.fill"
        case .audio: "waveform"
        case .document: "doc.text.fill"
        case .archive: "archivebox.fill"
        case .other: "doc.fill"
        }
    }

    var color: Color {
        switch self {
        case .image: PBColor.warning
        case .video: PBColor.accent
        case .audio: PBColor.success
        case .document, .archive, .other: PBColor.info
        }
    }

    var pattern: DitherPattern {
        switch self {
        case .image: .dots
        case .video: .diagonal
        case .audio: .cross
        case .document, .archive, .other: .checker
        }
    }

    var label: String {
        switch self {
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        case .document: "Document"
        case .archive: "Archive"
        case .other: "File"
        }
    }
}

/// SF Symbol for a peer's platform.
func deviceSymbol(for platform: String?) -> String {
    switch platform {
    case "windows": "pc"
    case "ios": "iphone"
    case "ipados": "ipad"
    case "macos": "laptopcomputer"
    case "web": "globe"
    default: "desktopcomputer"
    }
}
