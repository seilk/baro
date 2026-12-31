import Foundation

/// Tells language from code. In a language the words stand on their own, with spaces between them, whatever formulas, links and
/// signs there are in between. In code the signs hold the words together.
enum Prose {
    /// A text without the formulas, code, tags and links in it, and how many words are left. Nil for a piece of a program.
    static func words(in text: String) -> (text: String, count: Int)? {
        let text = command.replacingMatches(in: extras.replacingMatches(in: text, with: " "), with: "$1")
        var (words, signs) = (0, 0)  // what stands between two spaces: a word, or something with signs in it
        var (lines, code) = (0, 0)
        for line in spaceless.replacingMatches(in: text, with: " $0 ").split(whereSeparator: \.isNewline).map(String.init) {
            let all = piece.numberOfMatches(in: line), own = word.numberOfMatches(in: line)
            guard all > 0 else { continue }
            lines += 1
            if codeLine.hasMatch(in: line), !sentence.hasMatch(in: line) {
                code += 1
                signs += all - neutral.numberOfMatches(in: line)
            } else {
                words += own
                signs += all - own - neutral.numberOfMatches(in: line)
            }
        }
        // A program is one, however well it is explained in between
        if lines > 3, code * 3 >= lines { return nil }
        return words > 0 && words * 10 >= (words + signs) * 6 ? (text, words) : nil
    }

    // MARK: - Patterns

    private static let extras = Pattern(
        #"(`+)[\s\S]+?\1"#,
        #"\$\$[\s\S]+?\$\$|\\\([\s\S]+?\\\)|\\\[[\s\S]+?\\\]|<math[\s\S]*?</math>"#,
        #"\\?\$(?=\S)[^$]{1,400}?(?<=[^\s\\])\\?\$(?![0-9A-Z(])"#,  // $x$, but not the prices in "from $5 to $7"
        #"\\(?:cite\w*|\w*ref|label|begin|end)\*?(?:\[[^\]]*\])*\{[^{}]*\}"#,
        #"</?[a-z][a-z0-9]*(?:\s[^<>]*)?/?>"#,
        #"(?<=\])\([^()\s]*\)|\{\{[^{}]*\}\}"#)
    private static let command = Pattern(#"\\[A-Za-z]+\*?\{([^{}]*)\}"#)

    /// Korean has its particles right behind signs and foreign words, and Japanese and Chinese have no spaces at all.
    private static let spaceless = Pattern(#"[가-힣]+|[\p{Han}\p{Hiragana}\p{Katakana}ー]{1,4}"#)

    private static let piece = Pattern(#"\S+"#)
    /// Letters, with nothing but quotes, brackets, emphasis and punctuation around them. No fooBar, and no letter on its own.
    private static let own = #"(?<!\S)(?!\S*[a-z][A-Z])["'“‘«(\[{*_~#>|]*(?:[\p{L}\p{M}\x{AD}]{2,}|[aAI가-힣\p{Han}\p{Hiragana}\p{Katakana}])(?:[-'’/][\p{L}\p{M}]+)*[-)\]}"'”’»*_~|.,;:!?…。、]*(?!\S)"#
    private static let word = Pattern(own)
    /// As common in a language as in code: names such as ResNet-50 and python3, numbers, lone letters and lone signs. And smileys.
    private static let neutral = Pattern(
        "(?!" + own + #")(?<!\S)(?:["'(\[*]*(?:\d[\d.,:%/×-]*\p{L}{0,4}|[A-Z][\w./@+-]*|\p{L}+\d+|\p{L})[)\]"'.,;:!?*%(]*|[^\p{L}\p{N}\s=<>{}\\$^@;_]+)(?!\S)"#,
        #"(?<!\S)(?:[:;=]['-]?[()DPp3/|]+|\^[_.]*\^+|[->][_.]+[-<]|<3)(?!\S)"#)

    /// What a line of code ends or begins with, or has inside. f(x) and model(s) are none.
    private static let codeLine = Pattern(
        #"[{};\\]\s*$|(?<![:;=-])[(\[]\s*$|^\s*[)\]}]|(?:\w\w|[\])])\((?!e?s\)|[A-Z]+s?\))|\S (?:=|==|!=|->|=>|&&|\|\||\+=|:=) |^\s*["'][\w-]+["']:"#,
        #"^\s*#(?:include|define|if|ifdef|ifndef|endif|else|pragma)\b"#,
        #"^\s*(?:import|from|return|let|var|const|def|func|fn|class|struct|enum|case|if|elif|else|for|while|with|try|export|echo|static|private|public)\b.*[:(){}"'./;,]\s*$"#)
    /// Five words in a row, Korean, or a sign of mathematics: this line is none after all.
    private static let sentence = Pattern("(?:" + own + #"\s*){5}|[가-힣]|[[\p{Sm}\p{Greek}\x{1D400}-\x{1D7FF}]&&[^+<=>|~]]"#)

    private struct Pattern {
        private let expression: NSRegularExpression

        init(_ choices: String...) { expression = try! NSRegularExpression(pattern: choices.joined(separator: "|")) }

        func replacingMatches(in text: String, with template: String) -> String {
            expression.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: text.utf16.count), withTemplate: template)
        }

        func numberOfMatches(in text: String) -> Int {
            expression.numberOfMatches(in: text, range: NSRange(location: 0, length: text.utf16.count))
        }

        func hasMatch(in text: String) -> Bool {
            expression.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil
        }
    }
}
