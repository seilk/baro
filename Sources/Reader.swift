/// Decides, word by word, whether the keys spell Korean or English, so nobody has to switch keyboards for "PR".
///
/// A 27 x 27 table scores every pair of neighbouring keys. Its 729 weights are the characters of `weights`.
enum Reader {
    /// What a word touches. `ls -al`: English. `3n`, `$n$`: a sign. `\rho`: the backslash of a command.
    struct Touch: OptionSet {
        let rawValue: Int
        static let english = Touch(rawValue: 1), sign = Touch(rawValue: 2), command = Touch(rawValue: 4)
    }

    static func read(_ keys: [Key], hangul: [Hangul.Cell], isOpen: Bool, touching: Touch = []) -> [Hangul.Cell] {
        if korean.contains(String(hangul.map(\.text))) { return hangul }
        if touching.contains(.sign), keys.count == 1, "zgbn".contains(keys[0].letter) { return latin(keys[...]) }
        if touching.contains(.english), !hangul.contains(where: \.isSyllable) { return latin(keys[...]) }  // torch.nn

        let limit = touching.contains(.command) ? 40.0 : touching.contains(.english) ? 20 : -30
        let isLatin = isEnglish(keys[...], below: isOpen ? -55 : limit, isOpen: isOpen)  // -55: Korean must not flicker
        let isClean = !isLatin && strays(hangul, isOpen: isOpen) == 0
        if isOpen, isClean { return hangul }
        if !isOpen, isListed(keys[...]) || (isLatin && isListed(lastPart(keys[...]))) { return latin(keys[...]) }

        // English and Korean in one word: PR을, merge하고, GPU메모리, n개
        var best = 0.0
        var split: (at: Int, korean: [Hangul.Cell])?
        for i in keys.indices.dropFirst() {
            let (front, back) = (keys[..<i], keys[i...])
            if Hangul.isVowel(keys[i].jamo) || back.contains(where: \.isLatinCapital) { continue }
            if keys[i].isCapital, i + 1 < keys.count, keys[i + 1].isCapital { continue }
            let cells = Hangul.compose(back.map(\.jamo))
            guard cells.allSatisfy(\.isSyllable) else { continue }
            let word = String(cells.map(\.text))
            let value = score(back, isOpen: false)

            let name = lastPart(front)
            let isKnown = isListed(name)
            let isAcronym = front.count > 1 && front.allSatisfy(\.isCapital)
            let isLetter = front.count == 1 && front[0].isLatinCapital  // A안, C언어
            let isCount = front.count == 1 && "nki".contains(front[0].letter) && "개번명차분시일년월배등주회빵잡".contains(word.first!)
            let isVariable = front.count == 1 && "zgbn".contains(front[0].letter) && !isOpen  // n이 크면, z축
                && (["값", "축"].contains(word.first) || ("이가은는을를의에와과로으도만까부보랑".contains(word.first!) && particles.contains(word)))
            let isEnding = isCount || isVariable || (canFollowEnglish(word) && (word != "요" || isAcronym || isKnown))
            let isWord = !isEnding && !cells.contains(where: \.isRare)
                && (isAcronym || (isLetter && value >= 20)
                    || (cells.count > 1 && ((isKnown && value >= 0) || (hasCapital(front) && name.count > 1 && value >= 60))))

            let fits = isClean
                ? isListed(front) && (isEnding || (isWord && !risky.contains(letters(front))))
                    || (isEnding && touching.contains(.english) && isEnglish(front, below: limit))
                : (isEnding || isWord) && isEnglish(front, below: limit)
            guard fits || isCount || isVariable else { continue }
            let total = value + (isEnding ? 100 : 0) + (isKnown ? 200 : -score(front, isOpen: false))
                + (isAcronym || isCount ? 300 : isLetter && isWord ? 100 : 0)
            if total > best { (best, split) = (total, (i, cells)) }
        }
        if let split { return latin(keys[..<split.at]) + split.korean }
        return isLatin ? latin(keys[...]) : hangul
    }

    static func latin(_ keys: ArraySlice<Key>) -> [Hangul.Cell] {
        keys.map { Hangul.Cell(text: $0.latin, keys: 1, isSyllable: false) }
    }

    static func isSurelyKorean(_ keys: [Key]) -> Bool { score(keys[...], isOpen: false) > 10 }

    // MARK: - The classifier

    private static func isEnglish(_ keys: ArraySlice<Key>, below limit: Double, isOpen: Bool = false) -> Bool {
        if hasCapital(keys) || (!isOpen && isListed(keys)) { return true }
        let cells = Hangul.compose(keys.map(\.jamo))
        if !cells.contains(where: \.isSyllable) { return strays(cells, isOpen: isOpen) > 0 }
        return score(keys, isOpen: isOpen) <= limit
    }

    /// Above zero leans Korean, below zero leans English.
    private static func score(_ keys: ArraySlice<Key>, isOpen: Bool) -> Double {
        var sum = -5
        var last = 0  // 0 is the edge of the word, 1...26 are a...z
        for key in keys {
            let next = Int(key.letter.asciiValue!) - 96
            sum += weights[last * 27 + next]
            last = next
        }
        if !isOpen { sum += weights[last * 27] }

        let cells = Hangul.compose(keys.map(\.jamo))
        let stray = strays(cells, isOpen: isOpen)
        guard stray > 0 else { return Double(sum) }
        if Hangul.isVowel(cells[0].text) { sum -= 13 }
        let count = cells.count - (isOpen && startsNextSyllable(cells) ? 1 : 0)
        return Double(sum) - 13 - 8 * Double(stray) / Double(count)
    }

    /// Capitals are proof of English, unless Shift was just held a little too long after ㄲ or ㅆ.
    private static func hasCapital(_ keys: ArraySlice<Key>) -> Bool {
        var run = 0
        for key in keys {
            if run == 0, key.isLatinCapital { return true }
            run = key.isCapital ? run + 1 : 0
            if run == 3 { return true }
        }
        return false
    }

    private static func startsNextSyllable(_ cells: [Hangul.Cell]) -> Bool {
        cells.last.map { !$0.isSyllable && !Hangul.isVowel($0.text) } ?? false
    }

    /// Jamo left on their own, not counting chat shorthand such as ㅋㅋㅋ or ㅇㅋ.
    private static func strays(_ all: [Hangul.Cell], isOpen: Bool) -> Int {
        let cells = isOpen && startsNextSyllable(all) ? all.dropLast() : all[...]
        let count = cells.filter { !$0.isSyllable }.count
        let tail = String(cells.reversed().prefix { !$0.isSyllable }.map(\.text).reversed())
        guard count > 0, tail.count == count else { return count }
        return Shorthand.contains(tail) ? 0 : count
    }

    // MARK: - Words

    private static func letters(_ keys: ArraySlice<Key>) -> String { String(keys.map(\.letter)) }

    /// Task in handleAddTask
    private static func lastPart(_ keys: ArraySlice<Key>) -> ArraySlice<Key> {
        guard let i = keys.lastIndex(where: \.isCapital), i == keys.startIndex || !keys[i - 1].isCapital else { return keys }
        return keys[i...]
    }

    private static func isListed(_ keys: ArraySlice<Key>) -> Bool {
        if keys.dropFirst().contains(where: { $0.isCapital && !$0.isLatinCapital }) { return false }
        let word = letters(keys)
        return english.contains(word) || (word.last == "s" && english.contains(String(word.dropLast())))
    }

    /// A particle, or a form of 하다 or 되다.
    private static func canFollowEnglish(_ word: String) -> Bool {
        if particles.contains(word) { return true }
        let second = word.dropFirst().first
        switch word.first! {
        case "했", "합", "한", "할", "함", "됐", "된", "될", "됨", "됩": return true
        case "시": return second.map { "키켜킨킬켰".contains($0) } ?? false
        case "해": return second.map { "서요줘주야도라봐보놓둬버달드볼본진졌지".contains($0) } ?? true
        case "돼": return second.map { "서요야도".contains($0) } ?? true
        case "하": return second.map { "는고면지기다네니나려자시세던도게며거라실신".contains($0) } ?? false
        case "되": return second.map { "는고면지기다어었네니나게며던도".contains($0) } ?? false
        default: return false
        }
    }

    private static let particles: Set<String> = {
        let stems = words("에 에서 에게 으로 로 와 과 로서 으로서 로부터 으로부터 까지 부터 만으로 들 님")
        let ends = words("는 도 만 의 은 이 을 과 에 처럼")
        return stems.union(stems.flatMap { stem in ends.map { stem + $0 } }).union(words("""
            가 간 급 께 나 내 는 도 든 등 때 란 랑 를 만 문 및 별 뿐 상 식 씨 씩 였 요 용 은 을 의 이 인 일 전 죠 중 쪽 측 팀 형 후 간에 간의 같은 같이 군요 급의 께서
            내에 내의 냐고 네요 는요 니까 도요 든지 라고 라는 라도 라면 라서 랑도 랑은 로써 로요 마다 만요 만을 만의 만이 만큼 문에 문은 문을 문이 밖에 번째 별로 보다 뿐만 뿐이
            상에 상의 에요 여야 였다 였던 였어 예요 용도 용은 용을 용이 은요 이고 이기 이나 이냐 이네 이다 이든 이라 이란 이랑 이며 이면 이야 이었 이죠 인가 인데 인듯 인지 일까
            일지 전에 조차 중에 지만 짜리 처럼 후에 거든요 급으로 까지요 내에서 때문에 만큼만 만큼은 만큼의 번째가 번째는 번째도 번째로 번째에 번째의 별로는 보다는 부터요 상에서 에서요
            였는데 였어요 였으면 였지만 용으로 으로써 으로요 이군요 이냐고 이네요 이니까 이라고 이라는 이라니 이라도 이라면 이라서 이랑도 이랑은 이래요 이므로 이시면 이어야 이었다 이었던
            이었어 이에요 이지만 인가요 인데요 인듯요 일까요 입니까 입니다 잖아요 더라고요 였습니다 이거든요 이라는데 이신가요 이었는데 이었어요 이었으면 이었지만 이잖아요 중이에요 이더라고요
            이었습니다
            """))
    }()

    /// Korean words the letters alone get wrong.
    private static let korean = words("개째 걍 깨끗 남겨둔 노무 믿겨 믿겨요 믿냐 믿소 샤딩 소든 애교 야채 참견 침략 향")

    /// English words the letters alone get wrong. None of them reads as a Korean word...
    private static let english = words("""
        aah abs abstract accepts acl adjusts admiral admob ado adult adults agent agnes ago ahh ai aid air ajax
        alan alarm alexis alfred align alright also alt always amen americans amx ana ancient and android angel
        angela angels angie angle angry ann answer ant anxiety anybody apache api app apt argh arms arxiv ask
        asked asks asp assign asynctask attempts attn audio auth author authority auto avoid awk awkward aws aye
        bark batch beans behalf benchmark bingo botframework branch breaks buddha bug build cakephp campaign
        cargo causal chair chairman chan chang chaos chap charity charm chatgpt cheap check checkpoint checks
        cheek chen chffffff chicago chosen chris christian chrome ci cia circle circus citizen citizens city
        ckeditor clan clang clark claude claudia clause clay clean clerk cli client cmake cnt coach coal cock
        cocoa cocos codex commit confused copilot corn corps corpse corpus cos cow cpp cpu crawl crush css csv
        cuda curl curlrc cursor curtis custody cut cvpr cycle daddy dark dataset dcgan dcp defaults deploy depth
        design desk dial diana diane diary dick didn die diego diff dig dim dirt dirty discord disk disturb
        ditch div dizzy django dll doc dock docker doctor doesn dog dogs dotenv down download downtown dozen
        dplyr dpo dropdown drown drugs drum drums drupal dry dtensor dual due dug dutch duty dylan ee efforts
        ego egypt eight element elena else elvis emacs email emma emnlp emoji empty endless ends enemy enforce
        enforced england enjoy enjoyed ensemble entity entry enums env envy epochs equal erm error euros excel
        exp extjs eye facebook fans fbi field fifth fifty fight figma file filesystems fireworks firm fish fit
        fix flag flame flash flask flesh flew flu flush fmt focus fog foreign forgiven forgot fork form formal
        forms fort forth forty fox framework frameworks fraud fsdp fuck fuel fur fyi gal gasp gcp gdb gee gemini
        germans ggml gguf giant gift gig girl girlfriend girls git github gitk gitlab given glad glass glenn
        gmail goal gods goes gold golf goods gosh gotcha gpt gpu grandma groans growls gruntjs gtk gut guts gym
        half hans hdmi heh himself homework html http https hugo humans iccv iclr icml id ide idle indians
        inform instagram ios ip ipad iphone issue items jacobians java jax jdbc jeans jerk jestjs jira js json
        jsonl jsp judgment jvm kafka kakao karl kernel kirk kpi kubernetes landmarks latex laughs ldap leaks leo
        lgtm link linux llm log logdir lora loss mac mark markdown marks mask means mechanisms merge mkdir mmm
        moans model moe mongo mustn mvvm mysql nah nccl ndk neo netbeans netflix network neurips notion npmrc
        nvm oauth ocr odb odbc offload okr openai openssl organs orleans orm os otto outlook overleaf owns paper
        paperwork park pc pdf pdo plans playframework plsql politicians pork ppt pr problems proj prompt push pw
        pyspark python pytorch qa quant quanto quark que queen query queue quid quote rag raj ransom rebuttal
        redis review rhythm rich rick rid rifle rig right risk risks ritual roads rock rocks rodney roi romeo
        rory rosa rosie rot row rpc rpn rspec rub rubygems rush russia russian russians rusty ruth rxjs ryan sbt
        scans scoffs scotland scp sdk sdpa seems self server sftp sgd sglang shadow shake shame shane shape
        shark sharks sharp shawn she sheep shock shoe short shot show shown sick sigh sighs sight sign signal
        signalr signals signs sir siren sirens sis sit six sixth skew skip sky slack slams slap sleep sleeps
        slept smack smash smtp smudge snack snake snakes snap snapshot sneak soap social society socks soda soft
        softly softmax solr sorrow sorry sort sorts span spark spawn speak speaks special specific spend spent
        sperm spray sprint sql ssh ssl stark stl stt subsystems such suck sucks sudo sue suffix survival
        survivor susan svn sword sworn sycl sydney symptoms systemctl systemd systems talks task tasks tbd tcp
        teams teddy temp tensor tensorrt terms test their them theme themselves then theory they threw throw
        thrown ticket tie tight tiktok timm tissue title tmp tmpfs tmux today todd todo todos toe toes toggle
        token tokyo topk torch torchao torchrl torn total towel town tpu tqdm tradeoff transform trl truck
        trucks truth tts turkey turn turns turtle turtles tutorial tv twitter two udp ui url usb usual uwp ux
        val vba via vic victor victory video videos vietnam vimrc virus visit visitor visual vital vllm vlm vmap
        vodka vpn vscode vue vuejs vuetify walk walks waveforms web weeks whale whatsapp whatsoever wheel wheels
        when whew who whoa widow width wifi windows winforms wish witch with witness word wordpress words
        workflow workloads workshop world worlds worm worn worry worth wow wsdl wso wyatt xcode xlnet xml xpath
        xpu yaml york youtube zack zip zlib zoe zoom zsh zshrc
        """)

    /// ...but these begin one: 헷갈려 is gpt + 갈려.
    private static let risky = words("alt amen ana and ant apt ci cos goal gpt gut rock rot ryan slap worn")

    private static func words(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    // MARK: - Weights

    /// One character per weight, from -46 (!) to 46 (}). Row: previous key, column: next key, both in ^abc...z order.
    /// Trained on word frequencies from OpenSubtitles and Stack Overflow tags.
    private static let weights: [Int] = #"""
        ORAGOX?JMVGQTELWE_WEQGTOUXXNP>DL_FNV2QYD2E`BZ4@NZT:I>LDDKDXCSSRIQTQRPDPRQQRGPRSHP
        IINNZGTPE>fKXEjGWRPTJGRSPMOLJV]PB]dpW`ejyUIk`[XeXY^YaW?5EBE5OKo@ZeEVHaRO7HCBIN7:P
        TOZRhSN]zGdc^fkJkY_XOUU[UUSBOWU[?\LU>\|b^cWKTLZGRQTQMPSLPYxJulI>RpjLRAQafn]H]bYBY
        S;K3N8G5UNOM>C.7DP@79KDSJQJhUPTo]mZSPQW\XTLTblbmJPdVSSUZRa|Px^YGSY\\TIXgqdoPYj`PY
        ZIRg`Fbb\BUZ;WU?MfbaiGYi^6^VJKS^KwUTBSU>EQAFYpkOKNX_LSIMQSMOr;THiMhUIEW]n[RKScVOR
        OQDEXYVVTLPS9A6;BdBVU:N7POPTEPSeITTIIRZFTSFKZ^Y_IWYXPUcSQS]UYWkJbgWBldYRZaYGQUSPQ
        Y;UV_=\_v,pddXbCnWWV[KS`EJPIJRSMN`fIHya]YXYXIhFAOOc\IU>=VCfJT[EF`cgduKQTORMFS^UGQ
        UPCJY=Z=QEQN8<8QKZDZNRN[OQJNEBPXEVS`/Xad\_IYQUWSGNSPUPSDSP_>VSZ>ritcgEQR[FU]RUUuR
        ETTMZPTRaDNb`S\ZUPUZCLPRPNPEBNP_BSOSNQZPNHJMQKDMNQTQPPDLOQSESP]GW\ddUIWQQTQPPTPLK
        """#.utf8.filter { $0 > 32 }.map { Int($0) - 79 }
}
