import AppKit
import InputMethodKit

// How long Baro itself takes, without the model and the network: make bench
// The app that is typed in is simulated, and the panel is drawn off the screen.

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
InputController.panel.window.alphaValue = 0

/// Runs `work` for each item and prints the median and the slowest hundredth.
func measure<T>(_ name: String, _ items: [T], rounds: Int, before: () -> Void = {}, _ work: (T) -> Void) {
    var times: [Double] = []
    for round in 0...rounds {
        before()
        for item in items {
            let start = DispatchTime.now().uptimeNanoseconds
            work(item)
            if round > 0 { times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6) }  // the first round warms up
        }
        RunLoop.main.run(until: Date())
    }
    times.sort()
    func ms(_ part: Double) -> String { String(format: "%8.3f", times[min(times.count - 1, Int(Double(times.count) * part))]) }
    print("\(name.padding(toLength: 58, withPad: " ", startingAt: 0)) \(ms(0.5)) \(ms(0.99)) ms")
}

print("\("".padding(toLength: 58, withPad: " ", startingAt: 0))   median     p99")

let sentence = Array("ghrtl tlrks ehltlf Eo dlrj gksqjs qhkwntlf tn dlTdmfRkdy?")  // 혹시 시간 되실 때 이거 한번 봐주실 수 있을까요?
var composer = Composer()
measure("Hangul from keys, one key", sentence, rounds: 200, before: { composer = Composer() }) { key in
    if key.isLetter {
        composer.press(Key(letter: Character(key.lowercased()), shift: key.isUppercase))
    } else {
        composer.add(String(key))
    }
    _ = composer.text
}

var session = Session()
measure("One key, everything Baro does until the panel is drawn", sentence, rounds: 40, before: {
    InputController.active?.deactivateServer(session.field)
    session = Session()
}) { key in
    session.type(String(key))
    session.translator.reply(.preview("Hi, could you take a look at this when you get a chance?"))
    InputController.panel.window.displayIfNeeded()
}
session.key(kVK_Escape)

let korean = "이 차이는 대부분 드래프트 모델이 같은 코퍼스로 학습돼서, 타깃 모델이 자신 없는 바로 그 지점에서 확신을 보이기 때문이다. "
let place = Panel.Place(first: NSRect(x: 300, y: 700, width: 500, height: 16), last: NSRect(x: 300, y: 664, width: 500, height: 16), isWhole: true)
for (name, length) in [("a sentence", 1), ("a page of 2,000 characters", 28)] {
    let whole = String(repeating: korean, count: length)
    let parts = stride(from: 12, through: whole.count, by: 12).map { String(whole.prefix($0)) }
    let guess = Highlighter.typeset(whole, [])
    let panel = InputController.panel
    measure("New words in a translation, \(name)", parts, rounds: length == 1 ? 40 : 4, before: { panel.hide(for: .highlight) }) { part in
        panel.showTranslation(Highlighter.typeset(part, []), guess: guess, insertion: .never, copying: nil, notice: nil, at: place)
        panel.window.displayIfNeeded()
    }
    panel.hide(for: .highlight)
}

var usage = rusage_info_v4()
let isRead = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
if isRead == 0 { print(String(format: "Memory of this program at its peak: %.0f MB", Double(usage.ri_lifetime_max_phys_footprint) / 1_048_576)) }
