import SwiftUI

/// Several facts on one line, set apart by space instead of a separator. When the line is too
/// narrow, the last one is cut short first.
struct SpacedTexts: View {
    private let texts: [String]

    init(_ texts: [String?]) {
        self.texts = texts.compactMap(\.self)
    }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                Text(text).layoutPriority(Double(-index))
            }
        }
        .lineLimit(1)
    }
}

/// Several facts on one line, each in its own quiet capsule. When the line is too narrow, the last
/// one is cut short first.
struct TextCapsules: View {
    private let texts: [String]

    init(_ texts: [String]) {
        self.texts = texts
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                Text(text)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(.primary.opacity(0.06), in: Capsule())
                    .layoutPriority(Double(-index))
            }
        }
        .lineLimit(1)
    }
}
