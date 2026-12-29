/// Types `input` the way a person would: letters are key presses, everything else is added as is.
/// "<" is Backspace, "^" flips the last word, "{" and "}" move the caret.
func typed(_ input: String, into start: Composer = Composer()) -> Composer {
    var composer = start
    for character in input {
        switch character {
        case "<": composer.deleteBackward()
        case "^": composer.flipLastWord()
        case "{": composer.moveLeft()
        case "}": composer.moveRight()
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
    composer.moveLeft(.word)
    expect(composer.caret, 7)
    composer.moveLeft(.word)
    expect(composer.caret, 3)
    composer.deleteForward()
    expect(composer.text, "안녕 세요 ㅎㅎ")
    composer.moveRight(.word)
    expect(composer.caret, 5)
    composer.deleteBackward(.word)
    expect(composer.text, "안녕  ㅎㅎ")
    composer.moveRight(.all)
    expect(composer.caret, 6)
    composer.deleteBackward(.word)
    expect(composer.text, "안녕  ")
    composer.deleteBackward(.all)
    expect(composer.isEmpty, true)

    // Every state survives any order of keys
    var random = SystemRandomNumberGenerator()
    let keys = Array("abcdefghijklmnopqrstuvwxyzQWERTOP 1.<<<<^{{}}")
    var broken = 0
    for _ in 0..<20_000 {
        var composer = typed(String((0..<12).map { _ in keys.randomElement(using: &random)! }))
        if composer.caret > composer.text.utf16.count { broken += 1 }
        for _ in 0..<40 { composer.deleteForward(); composer.deleteBackward() }
        if !composer.isEmpty { broken += 1 }
    }
    expect(broken, 0, "random keys")
}
