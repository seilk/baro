import Foundation
import NaturalLanguage

/// Highlighted text, made fit for translation.
enum Passage {
    static let longest = 5000  // characters

    /// The lines of a text put together again. Of a very long one only as much as is translated at once, up to the end of a sentence.
    static func cut(_ text: String) -> (passage: String, isCut: Bool) {
        let part = text.prefix(longest * 2), passage = unwrap(String(part)), start = passage.prefix(longest)
        if part.endIndex == text.endIndex, start.endIndex == passage.endIndex { return (passage, false) }
        let end = start.lastIndex { ".!?。\n".contains($0) }.map(start.index(after:)) ?? start.endIndex
        let whole = start.distance(from: start.startIndex, to: end) > longest / 2 ? start[..<end] : start
        return (whole.trimmingCharacters(in: .whitespacesAndNewlines), true)
    }

    /// The language to turn a text into. Nil when it is better left alone: a name, a path, a number, a piece of a program.
    static func target(of text: String, inCode: Bool = false) -> Language? {
        let text = Formulas.join(in: String(text.prefix(longest))).trimmingCharacters(in: .whitespacesAndNewlines)
        let isOneWord = !text.contains { $0.isWhitespace || $0.isLetter && !$0.isCased }  // Japanese has no spaces, but no cases either
        if isOneWord, inCode || text.wholeMatch(of: oneWord) == nil { return nil }
        guard let (words, count) = Prose.words(in: text), !inCode || count > 3 else { return nil }
        let pieces = words.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }
        // Korean is full of English words, hardly ever the reverse
        if pieces.filter({ $0.contains(where: \.isHangul) }).count * 10 >= pieces.count * 3 { return .english }
        if pieces.count < 4, words.allSatisfy(\.isASCII) { return .korean }
        let language = NLLanguageRecognizer.dominantLanguage(for: words)
        return language == .english || language == nil ? .korean : Settings.foreign
    }

    /// Straggler, "well-known", GPUs. Not getUserName or a/b.c
    private static let oneWord = #/["'(“‘]?(\p{L}\p{Ll}+|\p{Lu}{2,6}s?)([-'’]\p{L}+)*["')”’.,;:!?]*/#

    /// PDFs break every line where the column ends, sometimes inside a word. Real paragraphs stay apart.
    static func unwrap(_ text: String) -> String {
        var text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for (glued, letters) in [("ﬁ", "fi"), ("ﬂ", "fl"), ("ﬀ", "ff"), ("ﬃ", "ffi"), ("ﬄ", "ffl"), ("\u{AD}", ""), ("\u{2028}", "\n"), ("\u{2029}", "\n\n")] {
            text = text.replacingOccurrences(of: glued, with: letters)
        }
        let paragraphs = Formulas.join(in: text).split(separator: #/\n[ \t]*\n\s*/#).map { paragraph -> String in
            let lines = paragraph.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let first = lines.first else { return "" }
            // Lines of a chat or a list are short, or end like sentences; lines of a column do not
            let isColumn = lines.count > 1 && lines.dropLast().filter { $0.count > 28 && !".!?:。".contains($0.last!) }.count * 2 >= lines.count - 1
            var text = first
            for (previous, line) in zip(lines, lines.dropFirst()) {
                if !isColumn || line.prefixMatch(of: ownLine) != nil || previous.hasPrefix("#") {
                    text += "\n" + line
                } else if text.hasSuffix("-"), line.first!.isLowercase {
                    text = text.dropLast() + line
                } else {
                    text += (text.last!.isLetter && !text.last!.isASCII && !text.last!.isHangul ? "" : " ") + line
                }
            }
            return text
        }
        return paragraphs.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Items of a list, headings and rows of a table, in Markdown, LaTeX and terminals.
    private static let ownLine = #/(?:[-*•▪◦‣>]|\#{1,6}|\d{1,2}[.)])\s|[|│├┌└]|\\(?:item|begin|end|(?:sub)*section)\b/#

    /// What Gemini wrote: the passage, and below a line of §§§ the terms in it. Works on the first half of an answer too.
    static func parts(of answer: String) -> (text: String, terms: [(term: String, meaning: String)]) {
        let lines = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let cut = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/§+/#) != nil }) else {
            return (answer.trimmingCharacters(in: .whitespacesAndNewlines), [])
        }
        let terms = lines[(cut + 1)...].compactMap { line -> (String, String)? in
            let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, !pair[1].isEmpty else { return nil }
            return (pair[0].trimmingCharacters(in: ["-", "•", "·", "*", " "]), pair[1])
        }
        return (lines[..<cut].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), terms)
    }
}
