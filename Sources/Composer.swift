/// A letter key as it was pressed. A word keeps its keys, so it can be read as Hangul or as Latin at any time.
struct Key: Equatable {
    let letter: Character  // a...z
    var shift = false
    var capsLock = false

    var jamo: Character { Hangul.jamo(letter, shift: shift) }
    var latin: Character { isCapital ? Character(letter.uppercased()) : letter }
    var isCapital: Bool { shift != capsLock }

    /// A capital that Korean has no use for. Shift with one of QWERTOP makes ㅃㅉㄸㄲㅆㅒㅖ.
    var isLatinCapital: Bool { isCapital && !Hangul.hasShiftedJamo(letter) }
}

/// The text being typed: what the field shows, underlined, until it is committed.
struct Composer {
    enum Step { case character, word, all }

    enum Script { case hangul, latin }

    struct Word {
        var keys: [Key] = []
        var start = 0  // first key of the syllable being composed; it never joins the syllable before it
        var script: Script?  // set when the user flips the word by hand

        var isComposing: Bool { start < keys.count }

        var hangul: [Hangul.Cell] {
            Hangul.compose(keys[..<start].map(\.jamo)) + Hangul.compose(keys[start...].map(\.jamo))
        }

        func cells(isOpen: Bool, touching: Reader.Touch = []) -> [Hangul.Cell] {
            switch script {
            case .hangul: return hangul
            case .latin: return Reader.latin(keys[...])
            case nil: return Reader.read(keys, hangul: hangul, isOpen: isOpen, touching: touching)
            }
        }

        func text(isOpen: Bool, touching: Reader.Touch = []) -> String {
            String(cells(isOpen: isOpen, touching: touching).map(\.text))
        }
    }

    enum Piece {
        case word(Word)
        case text(String)
    }

    private var before: [Piece] = []
    private var after = ""  // right of the caret

    init() {}

    /// Takes up text that was typed before.
    init(before: String, after: String) {
        settle(before)
        self.after = after
    }

    var isEmpty: Bool { before.isEmpty && after.isEmpty }

    /// What the field shows. The word at the caret may still change its reading.
    var text: String { beforeCaret(isOpen: true) + after }

    /// The same text with every word read as finished.
    var finishedText: String { beforeCaret(isOpen: false) + after }

    /// Where the caret is in `text`, in UTF-16 units.
    var caret: Int { beforeCaret(isOpen: true).utf16.count }

    /// Where it is in `finishedText`.
    var finishedCaret: Int { beforeCaret(isOpen: false).utf16.count }

    private func beforeCaret(isOpen: Bool) -> String {
        Context.read(before, after: after, isOpen: isOpen).joined()
    }

    // MARK: - Typing

    mutating func press(_ key: Key) {
        var word = Word()
        if case .word(let last)? = before.last {
            word = last
            before.removeLast()
        }
        word.keys.append(key)
        word.start = word.keys.count - word.hangul.last!.keys
        before.append(.word(word))
    }

    /// Adds a space, digit or punctuation mark, which ends the current word.
    mutating func add(_ string: String) {
        switch before.last {
        case .text(let text)?:
            before[before.count - 1] = .text(text + string)
        case .word(var word)?:
            word.start = word.keys.count
            before[before.count - 1] = .word(word)
            fallthrough
        case nil:
            before.append(.text(string))
        }
    }

    /// Reads the last word the other way: 햣 <-> git.
    mutating func flipLastWord() {
        guard let index = before.lastIndex(where: { if case .word = $0 { true } else { false } }),
            case .word(var word) = before[index]
        else { return }
        let shown = Context.read(before, after: after, isOpen: true)[index]
        word.script = shown == String(word.hangul.map(\.text)) ? .latin : .hangul
        before[index] = .word(word)
    }

    // MARK: - Editing

    /// A character step is like the built-in Korean keyboard: one jamo of the syllable being composed, or else a
    /// whole character.
    mutating func deleteBackward(_ step: Step = .character) {
        guard step == .character else {
            let text = beforeCaret(isOpen: false)
            settle(String(text.dropLast(Self.length(of: step, in: text.reversed()))))
            return
        }
        switch before.popLast() {
        case .text(let string)?:
            if string.count > 1 { before.append(.text(String(string.dropLast()))) }
        case .word(var word)?:
            word.keys.removeLast(word.isComposing ? 1 : word.cells(isOpen: true).last!.keys)
            word.start = min(word.start, word.keys.count)
            if !word.keys.isEmpty { before.append(.word(word)) }
        case nil:
            break
        }
    }

    mutating func deleteForward() {
        after = String(after.dropFirst())
    }

    mutating func moveLeft(_ step: Step = .character) {
        let text = beforeCaret(isOpen: false)
        let count = Self.length(of: step, in: text.reversed())
        settle(String(text.dropLast(count)))
        after = text.suffix(count) + after
    }

    mutating func moveRight(_ step: Step = .character) {
        let count = Self.length(of: step, in: after)
        settle(beforeCaret(isOpen: false) + after.prefix(count))
        after = String(after.dropFirst(count))
    }

    /// Words the caret has passed keep the reading they had.
    private mutating func settle(_ text: String) {
        before = text.isEmpty ? [] : [.text(text)]
    }

    private static func length(of step: Step, in text: some Collection<Character>) -> Int {
        switch step {
        case .character: return min(1, text.count)
        case .all: return text.count
        case .word:
            let gap = text.prefix(while: \.isWhitespace).count
            return gap + text.dropFirst(gap).prefix { !$0.isWhitespace }.count
        }
    }
}
