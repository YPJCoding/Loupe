import LoupeCore
import Testing

struct HexColorParserTests {
    @Test func parsesShortRGB() throws {
        let color = try #require(HexColorParser.parse("#abc"))
        #expect(color.red == 170.0 / 255.0)
        #expect(color.green == 187.0 / 255.0)
        #expect(color.blue == 204.0 / 255.0)
        #expect(color.alpha == 1)
        #expect(color.hasAlpha == false)
        #expect(color.canonicalHex == "#AABBCC")
    }

    @Test func parsesSixDigitHex() throws {
        let color = try #require(HexColorParser.parse("#0A84FF"))
        #expect(color.red255 == 0x0A)
        #expect(color.green255 == 0x84)
        #expect(color.blue255 == 0xFF)
        #expect(color.alpha == 1)
        #expect(color.canonicalHex == "#0A84FF")
    }

    @Test func parsesEightDigitHexWithAlpha() throws {
        let color = try #require(HexColorParser.parse("#0A84FF80"))
        #expect(color.alpha255 == 0x80)
        #expect(color.hasAlpha)
        #expect(color.canonicalHex == "#0A84FF80")
    }

    @Test func isCaseInsensitiveAndTrimsWhitespace() throws {
        let color = try #require(HexColorParser.parse("  #aAbBcC \n"))
        #expect(color.canonicalHex == "#AABBCC")
    }

    @Test func rejectsInvalidLengthsAndMissingHash() {
        #expect(HexColorParser.parse("123456") == nil)      // no '#'
        #expect(HexColorParser.parse("#1234") == nil)      // 4 digits
        #expect(HexColorParser.parse("#1234567") == nil)   // 7 digits
        #expect(HexColorParser.parse("#123456789") == nil) // 9 digits
        #expect(HexColorParser.parse("#gggggg") == nil)    // non-hex
        #expect(HexColorParser.parse("") == nil)
        #expect(HexColorParser.parse("#") == nil)
    }

    @Test func firstColorRequiresCompleteToken() {
        #expect(HexColorParser.firstColor(in: "color: #0A84FF.") != nil)
        #expect(HexColorParser.firstColor(in: "value=#abc;") != nil)
        // Embedded inside a longer word -> rejected.
        #expect(HexColorParser.firstColor(in: "abc#0A84FF") == nil)
        #expect(HexColorParser.firstColor(in: "#0A84FFzz") == nil)
        // Bare 6-digit number without '#' must not match.
        #expect(HexColorParser.firstColor(in: "order 123456 shipped") == nil)
        // Invalid length inside text.
        #expect(HexColorParser.firstColor(in: "code #1234 here") == nil)
    }

    @Test func firstColorReturnsFirstValidToken() throws {
        let color = try #require(HexColorParser.firstColor(in: "palette #111 then #222"))
        #expect(color.canonicalHex == "#111111")
    }

    @Test func scansOnlyLeadingWindow() throws {
        #expect(HexColorParser.maxScanLength == 1024)
        let within = String(repeating: "a", count: 1000) + " #ABCDEF"
        let withinColor = try #require(HexColorParser.firstColor(in: within))
        #expect(withinColor.canonicalHex == "#ABCDEF")

        // Token starting past the 1024-character scan window is ignored.
        let beyond = String(repeating: "a", count: HexColorParser.maxScanLength) + " #ABCDEF"
        #expect(HexColorParser.firstColor(in: beyond) == nil)
    }
}
