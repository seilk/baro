/// Shows the model on this Mac how people really write, as earlier turns of a chat. The turns stay in the model's memory,
/// so they cost nothing while you type.
enum Prompt {
    typealias Pair = (korean: String, english: String)

    /// The control tokens around the messages of a chat. The two sizes of Hy-MT3 use different ones.
    struct Format {
        let start, korean, english, end: String

        static let all = [
            Format(start: "", korean: "<|startoftext|>", english: "<|extra_0|>", end: "<|eos|>"),  // 7B
            Format(
                start: "<｜hy_begin▁of▁sentence｜>", korean: "<｜hy_User｜>", english: "<｜hy_Assistant｜>",
                end: "<｜hy_place▁holder▁no▁2｜>"),  // 1.8B
        ]
    }

    static func instruction(for language: Language) -> String {
        """
        Translate the following text into \(language.rawValue.capitalized). Note that you should only output the translated \
        result without any additional explanation:


        """
    }

    static let examples: [Pair] = [
        ("내일 뵙겠습니다!", "See you tomorrow!"),
        ("앞으로 잘 부탁드려요.", "Looking forward to working with you."),
        ("고생 많으셨어요. 얼른 쉬세요.", "Thanks for all your hard work. Go get some rest."),
        ("저는 이만 먼저 들어가 보겠습니다.", "I'm heading home for the day."),
        ("코드 머지하고 바로 배포할게요.", "I'll merge the code and deploy it right away."),
        ("말씀하신 부분 수정했는데 확인 부탁드립니다.", "I fixed the part you mentioned. Could you take a look?"),
        ("아직 작업 중이라 조금만 기다려 주세요.", "I'm still working on it, so please give me a little more time."),
        ("어제 메일 보냈는데 아직 답이 없네요.", "I emailed them yesterday, but I haven't heard back yet."),
        ("뭐 하나만 여쭤봐도 될까요?", "Can I ask you something?"),
        ("헐 진짜? ㅋㅋㅋ 말도 안 돼", "Wait, really? lol no way"),
        ("와 미쳤다 ㅋㅋ", "Whoa, that's insane lol"),
        ("나 먼저 갈게, 재밌게 놀아!", "I'm gonna head out. Have fun!"),
        ("오늘은 먼저 들어가볼게요, 월요일에 봬요!", "I'm heading out for today. See you on Monday!"),
        ("됐어, 그냥 나 혼자 갈게", "Never mind, I'll just go by myself"),
        ("이따 6시에 회사 앞에서 만나", "Let's meet in front of the office at 6"),
        ("아 배고파 ㅠㅠ 뭐 먹지", "Ugh, I'm so hungry 😭 What should I eat"),
        ("오늘은 나가기 귀찮다", "I can't be bothered to go out today"),
        ("그건 좀 아닌 것 같은데...", "I don't think that's a good idea..."),
        ("테스트 먼저 돌려보고 깨지는 거 있으면 고쳐줘.", "Run the tests first and fix anything that breaks."),
        ("이 코드 좀 더 깔끔하게 정리해줘", "Clean this code up a bit"),
        ("엑셀 파일 읽어서 그래프 그려주는 스크립트 하나 짜줘", "Write me a script that reads an Excel file and draws a graph"),
        ("useEffect 안에서 fetch 하지 말고 loader로 옮겨줘.", "Don't fetch inside useEffect. Move it to a loader."),
        ("캐시 켜니까 훨씬 빨라졌네", "Turning on the cache made it a lot faster"),
        ("이미지 용량 줄이니까 이제 로딩이 빠르네", "I compressed the images, and now it loads fast"),
        ("방금 한 거 취소하고 원래대로 돌려놔.", "Undo that and put it back the way it was."),
        ("검토하신 후 의견 주시면 감사하겠습니다.", "I'd appreciate your feedback once you've had a chance to review it."),
        ("지난주에 말씀드린 건으로 다시 연락드립니다.", "I'm following up on what we discussed last week."),
        ("번거로우시겠지만 한 번만 더 확인해 주시겠어요?", "Sorry for the trouble, but could you check it one more time?"),
        ("교수님, 안녕하세요. 이번 주 세미나 발표를 맡은 김민수입니다.", "Dear Professor, this is Minsu Kim. I'm presenting at this week's seminar."),
    ]
}
