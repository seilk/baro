/// What the words around it say about a word.
enum Context {
    /// The text of every piece: each word read on its own first, then again with its neighbours in view.
    static func read(_ pieces: [Composer.Piece], after: String, isOpen: Bool) -> [String] {
        let open = isOpen ? pieces.count - 1 : nil  // the word still being typed is left alone
        let alone = pieces.enumerated().map { index, piece in
            switch piece {
            case .text(let string): return string
            case .word(let word): return word.text(isOpen: index == open)
            }
        }
        var result = alone
        var start = 0
        for end in 1...max(1, pieces.count) where end >= pieces.count || endsSentence(pieces[end]) {
            let sentence = start..<min(end, pieces.count)
            let isEnglish = isEnglish(pieces[sentence], alone[sentence]) && !(end >= pieces.count && after.contains(where: \.isHangul))
            for index in sentence {
                guard case .word(let word) = pieces[index], word.script == nil else { continue }
                let isCommand = index > 0 && isCommand(alone[..<index])
                if index == open {
                    if isCommand { result[index] = String(word.keys.map(\.latin)) }
                } else if isFace(pieces, at: index) || isAnswer(word, after: alone[sentence.lowerBound..<index].joined(), before: (alone + [after])[index + 1]) {
                    result[index] = String(word.hangul.map(\.text))
                } else if isEnglish {
                    result[index] = String(word.keys.map(\.latin))
                } else {
                    let before = Array(alone[max(0, index - 2)..<index].joined().reversed())
                    let after = Array((alone[(index + 1)...] + [after]).prefix(2).joined())
                    let touching = touch(before, after).union(isCommand ? [.english, .command] : [])
                    if !touching.isEmpty { result[index] = word.text(isOpen: false, touching: touching) }
                }
            }
            start = end
        }
        return result
    }

    /// The two pieces to the left of the word, read backwards, and the two to the right of it.
    private static func touch(_ before: [Character], _ after: [Character]) -> Reader.Touch {
        func isLatin(_ character: Character?) -> Bool { character.map { $0.isASCII && $0.isLetter } ?? false }
        func isDigit(_ character: Character?) -> Bool { character.map { $0.isASCII && $0.isNumber } ?? false }
        func isSign(_ character: Character?, _ signs: String) -> Bool { character.map(signs.contains) ?? false }

        var touch: Reader.Touch = []
        if isDigit(before.first) || isDigit(after.first)
            || isSign(before.first, "(=^+*<>[_-/$`{|\\") || isSign(after.first, "^+*=>])_-/$`}|([")
            || before.first == " " && isSign(before.dropFirst().first, "=+*/<>&")  // a + b
            || after.first == " " && isSign(after.dropFirst().first, "=+*/<>&")
            || isLatin(before.last) && [",", " ,"].contains(String(before.dropLast()))  // x, y, z
            || isLatin(after.last) && [",", ", "].contains(String(after.dropLast())) {
            touch.insert(.sign)
        }
        let flag = before.drop { "-./@".contains($0) }  // ls -al
        if isLatin(before.drop { "./_-@:=+#&\\".contains($0) }.first) || isLatin(after.drop { "./_-@:=+#&\\".contains($0) }.first)
            || (flag.count < before.count && flag.first == " " && isLatin(flag.dropFirst().first))
            || (after.count > 3 && after.starts(with: " -") && isLatin(after[2])) {  // rm -rf
            touch.insert(.english)
        }
        return touch
    }

    /// \rho, \hat\rho and \n, but not C:\Users\문서.
    private static func isCommand(_ before: ArraySlice<String>) -> Bool {
        guard before.last?.last == "\\" else { return false }
        var rest = before.joined()[...]
        while rest.popLast() == "\\" {
            let word = rest.reversed().prefix(while: \.isLetter)
            if word.count < 2 { return rest.last.map { !":\\".contains($0) } ?? true }
            rest.removeLast(word.count)
        }
        return false
    }

    /// Two English words, and not one that is surely Korean: "I want to go" must not become "I want 새 해".
    private static func isEnglish(_ pieces: ArraySlice<Composer.Piece>, _ texts: ArraySlice<String>) -> Bool {
        var count = 0
        for (piece, text) in zip(pieces, texts) {
            if case .word(let word) = piece {
                if text.allSatisfy(\.isASCII) {
                    if text.count > 1 || text == "I" || text == "a" { count += 1 }
                } else if text.contains(where: \.isASCII) || word.script != nil || Reader.isSurelyKorean(word.keys) {
                    return false
                }
            } else if text.contains(where: \.isHangul) {
                return false
            }
        }
        return count >= 2
    }

    private static func endsSentence(_ piece: Composer.Piece) -> Bool {
        guard case .text(let text) = piece else { return false }
        return text.contains(where: \.isNewline) || text.drop { !".?!…".contains($0) }.contains(where: \.isWhitespace)
    }

    /// ㄱ? is "shall we?", ㅇ is yes, ㄴ is no: alone, or as the last word after Korean.
    private static func isAnswer(_ word: Composer.Word, after before: String, before next: String) -> Bool {
        guard word.keys.count == 1, "rds".contains(word.keys[0].latin), next.first.map({ "?!~".contains($0) }) ?? true else { return false }
        let last = before.reversed().drop(while: \.isWhitespace)
        return before.isEmpty || (last.count < before.count && last.first?.isHangul == true)
    }

    /// ㅠ_ㅠ, ㅡ.ㅡ
    private static func isFace(_ pieces: [Composer.Piece], at index: Int) -> Bool {
        func eye(_ index: Int) -> Key? {
            guard pieces.indices.contains(index), case .word(let word) = pieces[index], word.keys.count == 1 else { return nil }
            return word.keys[0]
        }
        func isNose(_ index: Int) -> Bool {
            if case .text(let text) = pieces[index] { ["_", ".", "-"].contains(text) } else { false }
        }
        guard let key = eye(index), "bnmgzd".contains(key.letter) else { return false }
        return eye(index - 2) == key && isNose(index - 1) || eye(index + 2) == key && isNose(index + 1)
    }
}
