import Foundation

/// Turns 2-set (두벌식) key presses into Hangul. Pure functions, no state.
enum Hangul {
    /// One character on screen, and how many key presses made it.
    struct Cell: Equatable {
        var text: Character
        var keys: Int
        var isSyllable: Bool  // false for a jamo left on its own, such as ㅋ

        /// Outside the 2,350 syllables of KS X 1001, and so hardly ever part of a Korean word.
        var isRare: Bool { isSyllable && String(text).data(using: .korean)?.count != 2 }
    }

    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    private static let vowels = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    private static let finals = Array(" ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")

    private static let plain = Dictionary(uniqueKeysWithValues:
        zip("qwertyuiopasdfghjklzxcvbnm", "ㅂㅈㄷㄱㅅㅛㅕㅑㅐㅔㅁㄴㅇㄹㅎㅗㅓㅏㅣㅋㅌㅊㅍㅠㅜㅡ"))
    private static let shifted: [Character: Character] =
        ["q": "ㅃ", "w": "ㅉ", "e": "ㄸ", "r": "ㄲ", "t": "ㅆ", "o": "ㅒ", "p": "ㅖ"]

    private static let joined: [String: Character] = [
        "ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ",
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ",
        "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ",
    ]
    private static let split = Dictionary(uniqueKeysWithValues: joined.map { ($1, Array($0)) })

    /// Keys whose jamo changes with Shift. For every other key, Shift means a Latin capital.
    static func hasShiftedJamo(_ letter: Character) -> Bool { shifted[letter] != nil }

    static func jamo(_ letter: Character, shift: Bool) -> Character {
        (shift ? shifted[letter] : nil) ?? plain[letter]!
    }

    static func isVowel(_ jamo: Character) -> Bool { vowels.contains(jamo) }

    static func compose(_ input: [Character]) -> [Cell] {
        var cells: [Cell] = []
        var initial: Character?, vowel: Character?, final: Character?
        var count = 0

        func close() {
            guard count > 0 else { return }
            if let i = initial, let v = vowel {
                let index = (initials.firstIndex(of: i)! * 21 + vowels.firstIndex(of: v)!) * 28
                    + (final.map { finals.firstIndex(of: $0)! } ?? 0)
                cells.append(Cell(text: Character(UnicodeScalar(UInt32(0xAC00 + index))!), keys: count, isSyllable: true))
            } else {
                cells.append(Cell(text: (initial ?? vowel)!, keys: count, isSyllable: false))
            }
            (initial, vowel, final, count) = (nil, nil, nil, 0)
        }

        for j in input {
            if isVowel(j) {
                if let f = final {
                    // The last consonant belongs to the next syllable: 갃+ㅏ -> 각사
                    let parts = split[f]
                    final = parts?[0]
                    count -= 1
                    close()
                    (initial, vowel, count) = (parts?[1] ?? f, j, 2)
                } else if let v = vowel {
                    if let both = joined["\(v)\(j)"] {
                        vowel = both
                        count += 1
                    } else {
                        close()
                        (vowel, count) = (j, 1)
                    }
                } else {
                    vowel = j
                    count += 1
                }
            } else {
                if initial != nil, vowel != nil {
                    if let f = final, let both = joined["\(f)\(j)"] {
                        final = both
                        count += 1
                        continue
                    }
                    if final == nil, finals.contains(j) {
                        final = j
                        count += 1
                        continue
                    }
                }
                close()
                (initial, count) = (j, 1)
            }
        }
        close()
        return cells
    }
}

extension String.Encoding {
    fileprivate static let korean = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)))
}

extension Character {
    /// A letter left on its own, such as ㅋ.
    var isJamo: Bool { ("ㄱ"..."ㅣ").contains(self) }

    var isHangul: Bool { isJamo || ("가"..."힣").contains(self) }
}
