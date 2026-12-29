import AppKit

/// Where the panel goes, on small and large screens, for text of any size in any place.
func spotTests() {
    for screen in [NSRect(x: 0, y: 0, width: 1920, height: 775), NSRect(x: 0, y: 70, width: 1512, height: 870), NSRect(x: -1280, y: 200, width: 1280, height: 690)] {
        for (dx, wide) in [(0.02, 0.35), (0.05, 0.9), (0.3, 0.4), (0.6, 0.38)] {
            for high in [16.0, 60, 250, 500, 640] {
                for dy in [0.02, 0.4, 0.95] {
                    for letters in [30, 160, 700, 2500] as [CGFloat] {
                        let text = NSRect(
                            x: screen.minX + screen.width * dx, y: screen.minY + (screen.height - high) * dy, width: screen.width * wide, height: high)
                        let place = Panel.Place(
                            first: NSRect(x: text.minX, y: text.maxY - 16, width: text.width, height: 16),
                            last: NSRect(x: text.minX, y: text.minY, width: text.width, height: 16), isWhole: true)
                        let guess = { (width: CGFloat) -> CGFloat in (letters * 12.5 / (width - 46)).rounded(.up) * 20 + 14 }
                        let spot = Spot(at: place, indent: 11, on: screen, height: guess)
                        func frame(_ height: CGFloat) -> NSRect {
                            let height = min(height, spot.limit)
                            return NSRect(x: spot.x, y: spot.top(for: height) - height, width: spot.width, height: height)
                        }
                        let name = "\(letters) letters for \(text) on \(screen)"
                        let (opened, finished) = (frame(guess(spot.width)), frame(guess(spot.width) + 45))
                        expect(screen.contains(opened) && screen.contains(finished), true, "on the screen: \(name)")
                        expect(abs(frame(guess(spot.width) - 20).maxY - opened.maxY) < 0.01, true, "does not move: \(name)")
                        let room = max(text.minY - screen.minY, screen.maxY - text.maxY) - 16
                        let beside = max(text.minX - screen.minX, screen.maxX - text.maxX) - 16
                        if beside >= 380 || room >= min(guess(516) + 46, (screen.height - 16) * 0.85) {
                            expect(finished.intersects(text), false, "does not cover the text: \(name)")
                        }
                        // Everything can be read at once if there is so much space
                        if guess(606) + 45 < (screen.height - 16) * 0.85, spot.width > 500 {
                            expect(finished.height, guess(spot.width) + 45, "all of it: \(name)")
                        }
                    }
                }
            }
        }
    }
}
