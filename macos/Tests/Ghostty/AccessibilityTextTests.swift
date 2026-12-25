import Foundation
import Testing
@testable import Ghostty

struct AccessibilityTextTests {
    /// The emoji is four bytes and two UTF-16 code units, and the accented
    /// letter is two bytes and one unit.
    private let text = "é 😀 first\nsecond\n"

    @Test func convertsByteOffsets() {
        let sut = Ghostty.AccessibilityText(text: text, cursor: 8, selection: 3..<7)
        #expect(sut.cursor == 5)
        #expect(sut.selectedRange == NSRange(location: 2, length: 2))
        #expect(sut.string(in: sut.selectedRange) == "😀")
    }

    @Test func findsLines() {
        let sut = Ghostty.AccessibilityText(text: text, cursor: 15, selection: 15..<15)
        #expect(sut.line(at: sut.cursor) == 1)
        #expect(sut.cursorLine == "second")
        #expect(sut.range(ofLine: 1) == NSRange(location: 11, length: 6))
        #expect(sut.range(ofLine: 2) == NSRange(location: 18, length: 0))
        #expect(sut.range(ofLine: 3).location == NSNotFound)
    }

    @Test(arguments: [
        ("$ hi", 4, "$ h", 3, "i"), // backspace
        ("$ hi", 4, "$ h ", 3, "i"), // erased with a space
        ("$ héy", 6, "$ hé", 5, "y"), // in bytes
        ("$ abc", 4, "$ ac", 3, "b"), // in the middle
        ("$ rm foo", 8, "$ rm ", 5, "foo"), // a word
        ("$ hi", 4, "$ hi", 3, nil), // only moved
        ("$ hi  ", 6, "$ hi ", 5, nil), // only a space
        ("$ hi", 4, "$ history", 9, nil), // typed
        ("$ hi", 4, "# h", 3, nil), // something else changed too
    ] as [(String, UInt, String, UInt, String?)])
    func findsDeletedText(old: String, oldCursor: UInt, new: String, newCursor: UInt, deleted: String?) {
        func text(_ line: String, _ cursor: UInt) -> Ghostty.AccessibilityText {
            .init(text: "first\n" + line + "\n", cursor: 6 + cursor, selection: (6 + cursor)..<(6 + cursor))
        }
        #expect(text(new, newCursor).deletedText(since: text(old, oldCursor)) == deleted)
    }

    @Test func clampsRanges() {
        let sut = Ghostty.AccessibilityText(text: text, cursor: 0, selection: 0..<0)
        #expect(sut.string(in: NSRange(location: 11, length: 100)) == "second\n")
        #expect(sut.string(in: NSRange(location: 19, length: 1)) == nil)
        #expect(sut.line(at: 1000) == 2)
    }
}
