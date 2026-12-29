import Foundation

var checks = 0
var failures = 0

func expect<T: Equatable>(_ value: T, _ expected: T, _ note: String = "", line: Int = #line, file: String = #fileID) {
    checks += 1
    if value == expected { return }
    failures += 1
    print("\(file):\(line): \(note.isEmpty ? "" : note + ": ")got \(value), expected \(expected)")
}

composerTests()
readingTests()
sentencesTests()
controllerTests()

print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
