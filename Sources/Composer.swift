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

    enum Direction { case left, right }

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
    private var selected = 0  // characters from the caret to the other end of the selection, negative to the left

    init() {}

    /// Takes up text that was typed before. `selected` characters after the caret are selected.
    init(before: String, after: String, selected: Int = 0) {
        settle(before)
        (self.after, self.selected) = (after, selected)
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

    /// What is selected in `text`, in UTF-16 units. Empty, at the caret, when nothing is.
    var selection: Range<Int> {
        let caret = caret
        return selected < 0 ? caret - selectedText.utf16.count..<caret : caret..<caret + selectedText.utf16.count
    }

    var selectedText: String {
        String(selected < 0 ? beforeCaret(isOpen: true).suffix(-selected) : after.prefix(selected))
    }

    /// Where the selection was begun, in `finishedText`. The caret is at its other end.
    var finishedAnchor: Int {
        finishedCaret + (selected < 0 ? -selectedText.utf16.count : selectedText.utf16.count)
    }

    private func beforeCaret(isOpen: Bool) -> String {
        Context.read(before, after: after, isOpen: isOpen).joined()
    }

    // MARK: - Typing

    mutating func press(_ key: Key) {
        deleteSelection()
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
        deleteSelection()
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

    // MARK: - Editing
    // Each of these returns false when there is nothing for it to do.

    /// Reads the last word the other way: 햣 <-> git.
    @discardableResult
    mutating func flipLastWord() -> Bool {
        guard let index = before.lastIndex(where: { if case .word = $0 { true } else { false } }),
            case .word(var word) = before[index]
        else { return false }
        let shown = Context.read(before, after: after, isOpen: true)[index]
        word.script = shown == String(word.hangul.map(\.text)) ? .latin : .hangul
        before[index] = .word(word)
        return true
    }

    /// A character step is like the built-in Korean keyboard: one jamo of the syllable being composed, or else a
    /// whole character.
    @discardableResult
    mutating func deleteBackward(_ step: Step = .character) -> Bool {
        if deleteSelection() { return true }
        guard step == .character else {
            let text = beforeCaret(isOpen: false)
            settle(String(text.dropLast(Self.length(of: step, in: text.reversed()))))
            return !text.isEmpty
        }
        switch before.popLast() {
        case .text(let string)?:
            if string.count > 1 { before.append(.text(String(string.dropLast()))) }
        case .word(var word)?:
            word.keys.removeLast(word.isComposing ? 1 : word.cells(isOpen: true).last!.keys)
            word.start = min(word.start, word.keys.count)
            if !word.keys.isEmpty { before.append(.word(word)) }
        case nil:
            return false
        }
        return true
    }

    @discardableResult
    mutating func deleteForward(_ step: Step = .character) -> Bool {
        if deleteSelection() { return true }
        guard !after.isEmpty else { return false }
        after = String(after.dropFirst(Self.length(of: step, in: after)))
        return true
    }

    @discardableResult
    mutating func deleteSelection() -> Bool {
        guard selected != 0 else { return false }
        if selected < 0 { settle(String(beforeCaret(isOpen: false).dropLast(-selected))) } else { after = String(after.dropFirst(selected)) }
        selected = 0
        return true
    }

    /// Selecting is like everywhere on a Mac: a step by word stops where the selection was begun, and a step to the very
    /// end only ever adds to it.
    @discardableResult
    mutating func move(_ direction: Direction, by step: Step = .character, selecting: Bool = false) -> Bool {
        let isUnselected = !selecting && unselect(toward: direction)
        if isUnselected, step == .character { return true }
        var count = direction == .left ? Self.length(of: step, in: beforeCaret(isOpen: false).reversed()) : Self.length(of: step, in: after)
        let begun = direction == .left ? -selected : selected  // how far ahead that is
        if begun > 0, step == .word { count = min(count, begun) }
        if begun > 0, step == .all { selected = 0 }
        guard count > 0 else { return isUnselected }
        moveCaret(by: direction == .left ? -count : count)
        if selecting { selected += direction == .left ? count : -count }
        return true
    }

    /// Leaves the caret at one end of what was selected.
    @discardableResult
    mutating func unselect(toward direction: Direction) -> Bool {
        guard selected != 0 else { return false }
        if (selected < 0) == (direction == .left) { moveCaret(by: selected) }
        selected = 0
        return true
    }

    private mutating func moveCaret(by count: Int) {
        let text = beforeCaret(isOpen: false)
        if count < 0 {
            settle(String(text.dropLast(-count)))
            after = text.suffix(-count) + after
        } else {
            settle(text + after.prefix(count))
            after = String(after.dropFirst(count))
        }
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
            let gap = text.prefix { !isInWord($0) }.count
            return gap + text.dropFirst(gap).prefix(while: isInWord).count
        }
    }

    private static func isInWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "_'’".contains(character)
    }
}
