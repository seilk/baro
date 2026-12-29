// Draws the menu bar icon: 바 cut out of a rounded rectangle. Usage: swift icon.swift <out.pdf>
import AppKit

var page = CGRect(x: 0, y: 0, width: 22, height: 16)
let pdf = CGContext(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, mediaBox: &page, nil)!
pdf.beginPDFPage(nil)

let font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
let line = CTLineCreateWithAttributedString(NSAttributedString(string: "바", attributes: [.font: font]))
let run = (CTLineGetGlyphRuns(line) as! [CTRun])[0]
var glyph = CGGlyph()
CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
let runFont = (CTRunGetAttributes(run) as! [CFString: Any])[kCTFontAttributeName] as! CTFont
let shape = CTFontCreatePathForGlyph(runFont, glyph, nil)!
let box = shape.boundingBoxOfPath
var center = CGAffineTransform(translationX: page.midX - box.midX, y: page.midY - box.midY)

pdf.addPath(CGPath(roundedRect: CGRect(x: 2, y: 0.5, width: 18, height: 15), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
pdf.addPath(shape.copy(using: &center)!)
pdf.fillPath(using: .evenOdd)
pdf.endPDFPage()
pdf.closePDF()
