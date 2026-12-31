import Foundation

/// Web pages give every sign of a formula a line of its own: "the loss 𝐿(𝜃) is" is copied as "the loss ⏎𝐿⏎(⏎𝜃⏎)⏎ is".
enum Formulas {
    static func join(in text: String) -> String {
        guard text.contains(sign) else { return text }
        let text = text.replacing(hidden, with: "")
        var joined = "", rest = text[...]
        while let run = rest.firstMatch(of: lonely)?.range {
            let before = rest[..<run.lowerBound], formula = rest[run], isInSentence = before.last == " "
            joined += before
            rest = rest[run.upperBound...]
            guard formula.contains(sign) || isInSentence && rest.first(where: { $0 != "\n" })?.isLetter == false else {
                joined += formula
                continue
            }
            // One that does not belong to a sentence stays on its own
            if let last = joined.last, last.isLetter || ":,.".contains(last) { joined += "\n" }
            if let drawing = drawing(of: formula, in: text[formula.startIndex...]) {
                joined += text[formula.startIndex..<drawing.lowerBound].filter { $0 != "\n" }
                rest = text[drawing.upperBound...]
            } else {
                joined += formula.filter { $0 != "\n" }
            }
            if rest.first == "\n" { rest.removeFirst() }
            if let next = rest.first, next.isCased || next == "\n" { joined += next.isLowercase ? " " : "\n" }
        }
        return joined + rest
    }

    /// KaTeX, in the answers of most chat assistants, has all signs twice: in their order, and then the way they are drawn.
    private static func drawing(of formula: Substring, in text: Substring) -> Range<String.Index>? {
        let count = formula.filter { !$0.isWhitespace }.count
        let signs = Array(text.indices.lazy.filter { !text[$0].isWhitespace }.prefix(count * 2))
        // Both halves have the same signs if these add up to the same
        let sums = signs.reduce(into: [0]) { $0.append($0.last! &+ String(text[$1]).precomposedStringWithCompatibilityMapping.hashValue) }
        for half in (1...count).reversed() where half * 2 < sums.count && sums[half] &* 2 == sums[half * 2] {
            let drawing = signs[half]..<text.index(after: signs[half * 2 - 1])
            if !text[drawing].contains(slanted), half * 2 >= count || text[..<drawing.lowerBound].contains(slanted) { return drawing }
        }
        return nil
    }

    private static let slanted = #/[\u{1D400}-\u{1D7FF}]/#
    private static let sign = #/[[\p{Sm}\p{Greek}\u{1D400}-\u{1D7FF}]--[+<=>|~]]/#
    /// Lines like "𝑥", "(" and "log".
    private static let lonely = #/(?:^|\n)(?:\S{1,20}(?:\n|$))+/#
    private static let hidden = #/\n?[\u{200B}\u{2060}-\u{2064}]+/#
}
