import Foundation

/// The history search rule, the same on every platform (docs/ui-guidelines.md, 历史页布局).
/// Android has the same rule in `domain/RecordSearch.kt`; keep the two and their tests in step.
public struct RecordSearch: Equatable, Sendable {
    private let terms: [String]
    private let columnsPerLine: Int

    /// Splits on whitespace; a record matches when its text contains every term, in any order.
    /// `columnsPerLine` estimates what a list row fits, in half-width columns; the default is a
    /// little under a phone row.
    public init(_ query: String, columnsPerLine: Int = 30) {
        self.columnsPerLine = columnsPerLine
        terms = Self.normalized(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// False for an empty or blank query, which matches everything.
    public var isActive: Bool { !terms.isEmpty }

    public func matches(_ text: String) -> Bool {
        guard isActive else { return true }
        let text = Self.normalized(text)
        return terms.allSatisfy { text.range(of: $0, options: .literal) != nil }
    }

    /// Keeps the order of the records.
    public func filter(_ records: [CarrierRecord]) -> [CarrierRecord] {
        isActive ? records.filter { matches($0.text) } : records
    }

    /// A piece of a list row's text; matched pieces are highlighted.
    public struct Segment: Equatable, Sendable {
        public let text: String
        public let isMatch: Bool
    }

    /// The row text split at the matches. It starts at the beginning when the first match should
    /// fit in the row's two lines, otherwise "…" and a few characters before that match.
    public func excerpt(of text: String) -> [Segment] {
        let characters = Array(text)
        let (isMatch, first) = matches(in: characters)
        guard let first else { return [Segment(text: text, isMatch: false)] }

        var start = 0
        if !fitsInTwoLines(characters[..<first.upperBound]) {
            start = first.lowerBound
            while start > 0, first.lowerBound - start < Self.leadingContext, !characters[start - 1].isNewline { start -= 1 }
            // Not from the middle of an English word, nor on the space after it.
            while start > 0, start < first.lowerBound, Self.isWordPart(characters[start - 1]), Self.isWordPart(characters[start]) { start += 1 }
            while start < first.lowerBound, characters[start].isWhitespace { start += 1 }
        }
        let end = min(characters.count, max(first.upperBound, start + Self.maximumLength))
        return (start > 0 ? [Segment(text: "…", isMatch: false)] : []) + Self.segments(characters, isMatch, in: start..<end)
    }

    /// The whole text split at the matches.
    public func segments(of text: String) -> [Segment] {
        let characters = Array(text)
        let (isMatch, first) = matches(in: characters)
        guard first != nil else { return [Segment(text: text, isMatch: false)] }
        return Self.segments(characters, isMatch, in: characters.indices)
    }

    private static func segments(_ characters: [Character], _ isMatch: [Bool], in range: Range<Int>) -> [Segment] {
        var segments: [Segment] = []
        var index = range.lowerBound
        while index < range.upperBound {
            let next = (index..<range.upperBound).first { isMatch[$0] != isMatch[index] } ?? range.upperBound
            segments.append(Segment(text: String(characters[index..<next]), isMatch: isMatch[index]))
            index = next
        }
        return segments
    }

    /// Which characters belong to a match, and where the first match is.
    private func matches(in characters: [Character]) -> (isMatch: [Bool], first: Range<Int>?) {
        guard isActive else { return ([], nil) }
        // Normalized text with the character each unit came from, to map matches back.
        var units: [UInt16] = []
        var owners: [Int] = []
        for (index, character) in characters.enumerated() {
            for unit in Self.normalized(String(character)).utf16 {
                units.append(unit)
                owners.append(index)
            }
        }
        var isMatch = [Bool](repeating: false, count: characters.count)
        var first: Range<Int>?
        for term in terms.map({ Array($0.utf16) }) {
            var start = 0
            while start + term.count <= units.count {
                guard units[start] == term[0], units[start..<start + term.count].elementsEqual(term) else {
                    start += 1
                    continue
                }
                let match = owners[start]..<owners[start + term.count - 1] + 1
                for index in match { isMatch[index] = true }
                if first.map({ match.lowerBound < $0.lowerBound }) ?? true { first = match }
                start += term.count
            }
        }
        return (isMatch, first)
    }

    private static let leadingContext = 8
    /// More than two lines can show.
    private static let maximumLength = 200

    private static func isWordPart(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }

    private func fitsInTwoLines(_ characters: ArraySlice<Character>) -> Bool {
        var line = 0
        var column = 0
        for character in characters {
            if character.isNewline {
                line += 1
                column = 0
            } else {
                let width = character.isASCII ? 1 : 2
                if column + width > columnsPerLine {
                    line += 1
                    column = 0
                }
                column += width
            }
            if line > 1 { return false }
        }
        return true
    }

    /// Case and full/half width do not matter: "ＡＢＣ" and "abc" are the same.
    private static func normalized(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
    }
}
