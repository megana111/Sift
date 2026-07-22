import SwiftUI
import UIKit

struct SourceThumbnailView: View {
    let source: SourceItem?
    var size: CGFloat = 56

    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Group {
            if let image = environment.thumbnailImage(for: source) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Theme.Colors.tertiaryFill
                    Image(systemName: placeholderSymbol)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        .accessibilityLabel(accessibilityDescription)
    }

    private var placeholderSymbol: String {
        switch source?.sourceType {
        case .url: return "link"
        case .note, .sharedText: return "note.text"
        case .sharedImage, .photo, .screenshot, .none: return "photo"
        }
    }

    private var accessibilityDescription: String {
        guard let source else { return "No source preview" }
        return "\(source.sourceType.displayName) preview"
    }
}
