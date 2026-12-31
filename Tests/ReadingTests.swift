/// What the words around it say about a word, and chat shorthand.
func readingTests() {
    // Two English words and nothing surely Korean: the whole sentence is English
    expect(typed("I want to go home.").finishedText, "I want to go home.")
    expect(typed("can you do it for me?").finishedText, "can you do it for me?")
    expect(typed("Thank you so much! dlrj qhsofrpdy.").finishedText, "Thank you so much! 이거 보낼게요.")
    expect(typed("Next.js fh qkRnrh deploy goTdjdy.").finishedText, "Next.js 로 바꾸고 deploy 했어요.")

    // Korean typed right after a digit or an English word
    expect(typed("3tldp aksskdy.").finishedText, "3시에 만나요.")
    expect(typed("PRdl CIeh xhdrhkgoTdjdy.").finishedText, "PR이 CI도 통과했어요.")
    expect(typed("ls -al").finishedText, "ls -al")
    expect(typed("foo_bar.ts").finishedText, "foo_bar.ts")

    expect(typed("torch.nn dml tensor fmf GPUfh dhfaruTdj").finishedText, "torch.nn 의 tensor 를 GPU로 옮겼어")
    expect(typed("wlsWk nn").finishedText, "진짜 ㅜㅜ")

    // Faces and laughs stay Korean letters
    expect(typed("b_b").finishedText, "ㅠ_ㅠ")
    expect(typed("wlsWk zzzz").finishedText, "진짜 ㅋㅋㅋㅋ")

    // Answers of one letter
    expect(typed("gkswks r?").finishedText, "한잔 ㄱ?")
    expect(typed("wlrma r").finishedText, "지금 ㄱ")
    expect(typed("d").finishedText, "ㅇ")
    expect(typed("s").finishedText, "ㄴ")
    expect(typed("tkdrhksrPtn r rkqt").finishedText, "상관계수 r 값")
    expect(typed("dir 3s").finishedText, "약 3s")
    expect(typed("dir 3 s").finishedText, "약 3 s")
    expect(typed("Is it r?").finishedText, "Is it r?")
    expect(typed("R?").finishedText, "R?")

    // LaTeX, escapes, variables and paths
    for (keys, text) in [
        (#"$\rho$fmf zldnrh $n$dms wnfdu"#, #"$\rho$를 키우고 $n$은 줄여"#), (#"$a + b = c$dlek"#, #"$a + b = c$이다"#), (#"\hat\rhosms qlxka"#, #"\hat\rho는 비탐"#),
        (#"\ndmfh wnfdmf qkRnj"#, #"\n으로 줄을 바꿔"#), ("ndl zmaus smfu", "n이 크면 느려"), ("x, y, z whkvy", "x, y, z 좌표"), ("b = 3 dlek", "b = 3 이다"),
        ("~/.zshrcdp cnrk", "~/.zshrc에 추가"), ("rm -rf whtla", "rm -rf 조심"), (#"C:\tkdydwk"#, #"C:\사용자"#), (#"C:\Users\anstj"#, #"C:\Users\문서"#),
        ("sp b", "네 ㅠ"), ("wlsWk z", "진짜 ㅋ"),
    ] { expect(typed(keys).finishedText, text, keys) }
    expect(typed(#"$\rho"#).text, #"$\rho"#)
    expect(typed(#"C:\tkdydwk"#).text, #"C:\사용자"#)

    // Finishing a word never changes the word still being typed
    for word in ["go", "do", "gks", "PR", "dkssud"] {
        expect(typed("I want to " + word).text.hasSuffix(typed(word).text), true, word)
    }

    // Shorthand is spelled out for the model only
    expect(Shorthand.spellOut("ㅇㅋ 내일 봐"), "오케이 내일 봐")
    expect(Shorthand.spellOut("ㅊㅋㅊㅋ"), "축하해")
    expect(Shorthand.spellOut("배고파ㅠㅠ"), "배고파 😭")
    expect(Shorthand.spellOut("진짜 웃기다 ㅋㅋㅋㅋㅋ"), "진짜 웃기다 lol")
    expect(Shorthand.spellOut("감사합니다 ㅎㅎ"), "감사합니다 :)")
    expect(Shorthand.spellOut("ㅎㅎ 네"), "haha 네")
    expect(Shorthand.spellOut("안녕하세요~ 반가워요~~"), "안녕하세요, 반가워요!")
    expect(Shorthand.spellOut("3~4시쯤 PR 올릴게요"), "3~4시쯤 PR 올릴게요")
    expect(Shorthand.spellOut("한잔 ㄱ?"), "한잔 가자?")
    expect(Shorthand.spellOut("ㅁㄴㅇㄹ"), "ㅁㄴㅇㄹ", "unknown letters are left alone")

    // The English ends the way the Korean ends
    expect(LocalTranslator.matchEnd(of: "See you tomorrow.", to: "내일 봐"), "See you tomorrow")
    expect(LocalTranslator.matchEnd(of: "See you tomorrow.", to: "내일 봐."), "See you tomorrow.")
    expect(LocalTranslator.matchEnd(of: "See you tomorrow.", to: "내일 봐!"), "See you tomorrow!")
    expect(LocalTranslator.matchEnd(of: "Hmm...", to: "음"), "Hmm...")
    expect(LocalTranslator.matchEnd(of: "Where?", to: "어디"), "Where?")
}
