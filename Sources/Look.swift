import AppKit

/// How Baro looks: plain glass, the system's own text colours, and green only where it says something. docs/DESIGN.md says why.
enum Look {
    // MARK: - Colours

    static let green = color(0x2F8F66, 0x5CC299, strong: 0x1E6B4A, 0x86DFB6)  // copied; more is coming
    static let key = color(0x2F8F66, 0x3A9D73, strong: 0x1E6B4A, 0x2B7D59)  // Return works now
    static let onKey = NSColor.white
    static let selection = color(0x2F8F66, 0x4DB487, alpha: 0.28)
    static let button = color(0xFFFFFF, 0x3E3E40)  // the one that closes the panel
    static let frost = color(0xF6F6F6, 0x292929, alpha: 0.62)  // in the glass
    static let veil = color(0xF6F6F6, 0x292929, alpha: 0.5)  // on it, so that neither the words nor the colours of the page disturb the reading

    /// Light, dark, and both of them with more contrast.
    private static func color(_ light: UInt32, _ dark: UInt32, strong strongLight: UInt32? = nil, _ strongDark: UInt32? = nil, alpha: CGFloat = 1) -> NSColor {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
        let normal = (color(light), color(dark)), strong = (color(strongLight ?? light), color(strongDark ?? dark))
        return NSColor(name: nil) {
            let colors = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? strong : normal
            return $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? colors.1 : colors.0
        }
    }

    // MARK: - Type

    /// All lines of a kind are equally high, with their letters at the same height, in Korean and in English.
    final class Line: NSObject {
        let height: CGFloat
        let baseline: CGFloat
        let before: CGFloat  // above a paragraph

        init(_ height: CGFloat, baseline: CGFloat, before: CGFloat = 0) { (self.height, self.baseline, self.before) = (height, baseline, before) }

        static let key = NSAttributedString.Key("dev.baro.line")
        static let typing = Line(20, baseline: 15), reading = Line(23, baseline: 16.5), small = Line(16, baseline: 12)
        static let term = Line(20, baseline: 14.5), firstTerm = Line(20, baseline: 14.5, before: 17)
    }

    static func typeset(
        _ text: String, _ line: Line, size: CGFloat = 14, weight: NSFont.Weight = .regular, color: NSColor = .labelColor, indent: CGFloat = 0
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakStrategy = .standard  // never in the middle of a Korean word
        (paragraph.headIndent, paragraph.tabStops) = (indent, indent == 0 ? [] : [NSTextTab(textAlignment: .left, location: indent)])
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: paragraph, Line.key: line,
        ])
    }

    /// A translation, with the technical terms in two columns below it.
    static func typeset(_ text: String, _ terms: [(term: String, meaning: String)]) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: typeset(text, .reading))
        func name(_ term: String, _ line: Line, _ indent: CGFloat) -> NSAttributedString { typeset(term, line, size: 12, weight: .semibold, indent: indent) }
        let widths = terms.map { ceil(name($0.term, .term, 0).size().width) }
        let column = (widths.filter { $0 <= 160 }.max() ?? 0) + 14
        for (index, (term, width)) in zip(terms, widths).enumerated() {
            let (line, isWide) = (index == 0 ? Line.firstTerm : .term, width > 160)  // the meaning of a wide one goes below it
            result.append(typeset("\n", index == 0 ? .reading : .term))
            result.append(name(term.term, line, isWide ? 0 : column))
            result.append(typeset(
                (isWide ? "\n" : "\t") + term.meaning, isWide ? .term : line, size: 12, color: .secondaryLabelColor, indent: isWide ? 0 : column))
        }
        return result
    }

    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .medium) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }

    // MARK: - Motion

    static var isStill: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let out = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)  // starts at once and slows down
    static let away = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.6, 1)  // so that the eye can follow what goes
}

extension CALayer {
    /// What a layer is does not change with this, only what is seen for a moment. `staying` keeps the end until it is taken off.
    func move(_ key: String, from: Any, to: Any, after delay: Double = 0, for duration: Double, by curve: CAMediaTimingFunction = Look.out, staying: Bool = false) {
        guard !Look.isStill() else { return }
        let motion = CABasicAnimation(keyPath: key)
        (motion.fromValue, motion.toValue, motion.duration) = (from, to, duration)
        motion.timingFunction = curve
        if delay > 0 { motion.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay }
        (motion.fillMode, motion.isRemovedOnCompletion) = (staying ? .both : .backwards, !staying)
        add(motion, forKey: key)
    }

    /// As the system's own controls move: quick, with a hint of a swing at the end.
    func spring(_ key: String, from: Any, to: Any, for duration: Double = 0.3, bounce: Double = 0.18) {
        guard !Look.isStill() else { return }
        let motion = CASpringAnimation(perceptualDuration: duration, bounce: bounce)
        (motion.keyPath, motion.fromValue, motion.toValue, motion.duration) = (key, from, to, motion.settlingDuration)
        add(motion, forKey: key)
    }
}

extension CATransform3D {
    /// Scales around a point.
    init(scale: CGFloat, around point: CGPoint = .zero, shift: CGPoint = .zero) {
        self = CATransform3DScale(
            CATransform3DMakeTranslation(point.x * (1 - scale) + shift.x, point.y * (1 - scale) + shift.y, 0), scale, scale, 1)
    }
}
