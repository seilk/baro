/// Types `input` the way a person would: letters are key presses, everything else is added as is.
/// "<" is Backspace, "^" flips the last word, "{" and "}" move the caret.
func typed(_ input: String, into start: Composer = Composer()) -> Composer {
    var composer = start
    for character in input {
        switch character {
        case "<": composer.deleteBackward()
        case "^": composer.flipLastWord()
        case "{": composer.move(.left)
        case "}": composer.move(.right)
        case "a"..."z", "A"..."Z":
            composer.press(Key(letter: Character(character.lowercased()), shift: character.isUppercase))
        default: composer.add(String(character))
        }
    }
    return composer
}

func composerTests() {
    // Korean and English in one sentence, without switching keyboards
    expect(typed("dkssudgktpdy").text, "안녕하세요")
    expect(typed("PRdmf merge gkrh deploy goTdjdy").text, "PR을 merge 하고 deploy 했어요")
    expect(typed("wlrma rPtlsrkdy?").text, "지금 계신가요?")
    expect(typed("gkgk zzz").text, "하하 ㅋㅋㅋ")
    expect(typed("ls").finishedText, "ls")
    expect(typed("git status").finishedText, "git status")

    // A word still being typed may change its reading once it is finished
    expect(typed("and").finishedText, "and")
    expect(typed("and ").text, "and ")

    // Backspace takes a jamo from the syllable being composed, then whole characters
    expect(typed("gks").text, "한")
    expect(typed("gks<").text, "하")
    expect(typed("gks<<").text, "ㅎ")
    expect(typed("gksrmf<<<").text, "한")
    expect(typed("gksrmf<<<<").text, "")
    expect(typed("gks <").text, "한")
    expect(typed("gks <<").text, "")
    expect(typed("gks <r").text, "한ㄱ", "a finished syllable does not take new letters")
    expect(typed("<<<").isEmpty, true)

    // Flipping by hand, both ways
    expect(typed("go").text, "해")
    expect(typed("go^").text, "go")
    expect(typed("go^^").text, "해")
    expect(typed("go^ ").finishedText, "go ")

    // Moving the caret and editing in the middle
    expect(typed("dkssud{{").caret, 0)
    expect(typed("dkssud{").caret, 1)
    expect(typed("dkssud{{{{").text, "안녕")
    expect(typed("dkssud{{gk").text, "하안녕")
    expect(typed("dkssud{gk").text, "안하녕")
    expect(typed("dkssud{gk").caret, 2)
    expect(typed("dkssud{<").text, "녕")
    expect(typed("dkssud{}gk").text, "안녕하")
    expect(typed("PRdmf {{{").text, "PR을 ")
    expect(typed("PRdmf {{{").caret, 1)

    var composer = typed("dkssud gktpdy gg")
    composer.move(.left, by: .word)
    expect(composer.caret, 7)
    composer.move(.left, by: .word)
    expect(composer.caret, 3)
    composer.deleteForward()
    expect(composer.text, "안녕 세요 ㅎㅎ")
    composer.move(.right, by: .word)
    expect(composer.caret, 5)
    composer.deleteBackward(.word)
    expect(composer.text, "안녕  ㅎㅎ")
    composer.move(.right, by: .all)
    expect(composer.caret, 6)
    composer.deleteBackward(.word)
    expect(composer.text, "안녕  ")
    composer.deleteBackward(.all)
    expect(composer.isEmpty, true)

    // Selecting, by word and all the way
    composer = typed("dkssud, gktpdy. gg")
    composer.move(.left, by: .word, selecting: true)
    expect(composer.selectedText, "ㅎㅎ")
    composer.move(.left, by: .word, selecting: true)
    expect(composer.selectedText, "하세요. ㅎㅎ")
    expect(composer.selection, 4..<11)
    expect(composer.finishedAnchor, 11)
    composer.move(.right, by: .word, selecting: true)
    expect(composer.selectedText, ". ㅎㅎ", "a step back takes it from the other end")
    composer.move(.left, by: .all, selecting: true)
    expect(composer.selectedText, "안녕, 하세요. ㅎㅎ")
    expect(composer.move(.left, by: .all, selecting: true), false)
    composer.move(.right)
    expect(composer.caret, 11, "without Shift the caret goes to the end of the selection")
    expect(composer.selection.isEmpty, true)
    expect(composer.move(.right), false)

    // What was selected is replaced by what is typed, or deleted
    composer = typed("dkssud gktpdy")
    composer.move(.left, by: .word, selecting: true)
    expect(typed("gk", into: composer).text, "안녕 하")
    expect(typed("!", into: composer).text, "안녕 !")
    expect(typed("<", into: composer).text, "안녕 ")
    composer.deleteForward(.word)
    expect(composer.text, "안녕 ")
    composer = typed("dkssud gktpdy{{{{{{")
    composer.move(.right, by: .word, selecting: true)
    expect(composer.selection, 0..<2)
    expect(composer.finishedAnchor, 0)
    expect(typed("gk", into: composer).text, "하 하세요")
    composer.move(.left, by: .word, selecting: true)
    expect(composer.selection.isEmpty, true, "back where it was begun")

    // Every state survives any order of keys
    var random = SystemRandomNumberGenerator()
    let keys = Array("abcdefghijklmnopqrstuvwxyzQWERTOP 1.<<<<^{{}}")
    var broken = 0
    for _ in 0..<20_000 {
        var composer = typed(String((0..<12).map { _ in keys.randomElement(using: &random)! }))
        if composer.caret > composer.text.utf16.count { broken += 1 }
        for _ in 0..<6 {
            let before = composer.finishedText
            composer.move(Bool.random() ? .left : .right, by: [.character, .word, .all].randomElement()!, selecting: Bool.random())
            let (range, length) = (composer.selection, composer.text.utf16.count)
            if range.lowerBound < 0 || range.upperBound > length || composer.finishedText != before || range.count != composer.selectedText.utf16.count { broken += 1 }
        }
        for _ in 0..<40 { composer.deleteForward(); composer.deleteBackward() }
        if !composer.isEmpty { broken += 1 }
    }
    expect(broken, 0, "random keys")
}
