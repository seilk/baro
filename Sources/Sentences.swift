/// Cuts text into sentences, so that finished ones are translated once and then stay put.
enum Sentences {
    /// A sentence without the space around it, and the space or line break that follows it.
    struct Sentence: Equatable {
        var text: String
        var gap: String
    }

    private static let longest = 300  // characters; a longer sentence is cut at the next space

    static func split(_ text: String) -> [Sentence] {
        var sentences: [Sentence] = []
        var current = ""
        var gap = ""
        for character in text {
            if character.isWhitespace {
                gap.append(character)
                continue
            }
            if !gap.isEmpty {
                if isFinished(current, gap: gap) {
                    sentences.append(Sentence(text: current, gap: gap))
                    current = ""
                } else {
                    current += gap
                }
                gap = ""
            }
            current.append(character)
        }
        return sentences + [Sentence(text: current, gap: gap)]
    }

    private static func isFinished(_ sentence: String, gap: String) -> Bool {
        if gap.contains(where: \.isNewline) || sentence.count >= longest { return true }
        let end = sentence.reversed().drop { "\"'”’)]".contains($0) }
        // "1. " starts a list item; it does not end a sentence
        return end.first.map { ".?!…".contains($0) } ?? false && sentence.contains(where: \.isLetter)
    }
}
