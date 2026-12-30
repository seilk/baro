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

    /// The language to turn a text into. Nil when it is better left alone: a name, a path, a number, a line of code.
    static func target(of text: String, inCode: Bool = false) -> Language? {
        guard isProse(text, inCode: inCode) else { return nil }
        let letters = text.filter(\.isLetter)
        let hangul = letters.filter(\.isHangul).count
        if hangul * 10 >= letters.count * 3 { return .english }  // Korean is full of English words, hardly ever the reverse
        if letters.allSatisfy(\.isASCII), text.split(whereSeparator: \.isWhitespace).count < 4 { return .korean }
        let language = NLLanguageRecognizer.dominantLanguage(for: text)
        return language == .english || language == nil ? .korean : Settings.foreign
    }

    private static func isProse(_ text: String, inCode: Bool) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        let letters = text.filter(\.isLetter).count
        let marks = text.filter { "{}[]<>=_|\\/@#$^&*+`~;".contains($0) }.count
        let isAlphabet = text.contains { $0.isLetter && $0.isASCII }
        guard letters >= 2, text.count <= longest else { return false }
        if words.count == 1, isAlphabet {
            return !inCode && text.wholeMatch(of: #/["'(“‘]?(\p{L}\p{Ll}+|\p{Lu}{2,6}s?)([-'’]\p{L}+)*["')”’.,;:!?]*/#) != nil
        }
        if inCode, words.count < 4 { return false }
        return letters * 100 >= text.filter { !$0.isWhitespace }.count * 60 && marks * 100 <= text.count * 6
    }

    /// Whether this is a piece of a program, however well explained in between. Before its lines are put together.
    static func isCode(_ text: String) -> Bool {
        let lines = text.prefix(longest).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.count > 3 && lines.filter { $0.contains(codeLine) && !$0.contains(where: \.isHangul) }.count * 3 >= lines.count
    }

    /// What a line of code ends or begins with, or has inside. A comment is none.
    private static let codeLine = #/^(?!//|\*|/\*)(?:.*[{};\\(\[]$|[)\]}]|.*[A-Za-z0-9_\])]\(|.* (?:=|==|!=|->|=>|&&|\|\||\+=|:=) |.*::|</?[A-Za-z]|"[\w-]+":|(?:import|from|return|let|var|const|def|func|fn|class|struct|enum|case|if|else|for|while|#include|#define|export|echo)\b.*[:(){}"'./]$)/#

    /// PDFs break every line where the column ends, sometimes inside a word. Real paragraphs stay apart.
    static func unwrap(_ text: String) -> String {
        var text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for (glued, letters) in [("ﬁ", "fi"), ("ﬂ", "fl"), ("ﬀ", "ff"), ("ﬃ", "ffi"), ("ﬄ", "ffl"), ("\u{AD}", ""), ("\u{2028}", "\n"), ("\u{2029}", "\n\n")] {
            text = text.replacingOccurrences(of: glued, with: letters)
        }
        let paragraphs = text.split(separator: #/\n[ \t]*\n\s*/#).map { paragraph -> String in
            let lines = paragraph.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let first = lines.first else { return "" }
            // Lines of a chat or a list are short, or end like sentences; lines of a column do not
            let isColumn = lines.count > 1 && lines.dropLast().filter { $0.count > 28 && !".!?:。".contains($0.last!) }.count * 2 >= lines.count - 1
            return lines.dropFirst().reduce(first) { text, line in
                if !isColumn { return text + "\n" + line }
                if text.hasSuffix("-"), line.first!.isLowercase { return text.dropLast() + line }
                return text + (text.last!.isLetter && !text.last!.isASCII && !text.last!.isHangul ? "" : " ") + line
            }
        }
        return paragraphs.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// What Gemini wrote: the passage, and below a line of dashes the terms in it. Works on the first half of an answer too.
    static func parts(of answer: String) -> (text: String, terms: [(term: String, meaning: String)]) {
        let lines = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let cut = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/-+/#) != nil }) else {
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
