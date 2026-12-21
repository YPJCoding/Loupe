import Foundation

/// Pure HEX color parsing for pasted text.
///
/// Only recognizes **complete** tokens that begin with `#`:
/// - `#RGB`
/// - `#RRGGBB`
/// - `#RRGGBBAA`
///
/// It deliberately rejects:
/// - bare 6‑digit numbers without `#` (avoids false positives on verification codes / order IDs),
/// - invalid lengths (`#1234`, `#1234567`, …),
/// - hex runs embedded inside longer words (e.g. `#0A84FFfoo`).
public enum HexColorParser {
    /// Parses a whole string as a single color token (surrounding whitespace allowed).
    public static func parse(_ raw: String) -> HexColor? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        return parseHexDigits(Array(trimmed.dropFirst()))
    }

    /// Maximum number of leading characters scanned for a color token (performance cap).
    public static let maxScanLength = 1024

    /// Scans free-form `text` and returns the first valid color token, respecting
    /// word boundaries so partial/embedded sequences are ignored.
    ///
    /// Only the first ``maxScanLength`` characters are inspected so a huge (up to 2 MB)
    /// text record cannot stall the list rendering path.
    public static func firstColor(in text: String) -> HexColor? {
        // `prefix` walks at most `maxScanLength` characters, so a 2 MB record never triggers a
        // full grapheme-cluster count on the main thread.
        let boundedText = String(text.prefix(maxScanLength))
        let characters = Array(boundedText)
        var index = 0
        while index < characters.count {
            if characters[index] == "#" {
                let precedingIsBoundary = index == 0 || !isWordCharacter(characters[index - 1])
                if precedingIsBoundary {
                    var end = index + 1
                    while end < characters.count, characters[end].isHexDigit {
                        end += 1
                    }
                    let run = Array(characters[(index + 1)..<end])
                    let followingIsBoundary = end >= characters.count || !isWordCharacter(characters[end])
                    if followingIsBoundary, let color = parseHexDigits(run) {
                        return color
                    }
                    index = end
                    continue
                }
            }
            index += 1
        }
        return nil
    }

    // MARK: - Internals

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    private static func parseHexDigits(_ digits: [Character]) -> HexColor? {
        guard digits.allSatisfy({ $0.isHexDigit }) else { return nil }
        let values = digits.compactMap { $0.hexDigitValue }
        switch values.count {
        case 3:
            let r = values[0] * 17
            let g = values[1] * 17
            let b = values[2] * 17
            return makeColor(r: r, g: g, b: b, a: 255)
        case 6:
            return makeColor(
                r: values[0] * 16 + values[1],
                g: values[2] * 16 + values[3],
                b: values[4] * 16 + values[5],
                a: 255
            )
        case 8:
            return makeColor(
                r: values[0] * 16 + values[1],
                g: values[2] * 16 + values[3],
                b: values[4] * 16 + values[5],
                a: values[6] * 16 + values[7]
            )
        default:
            return nil
        }
    }

    private static func makeColor(r: Int, g: Int, b: Int, a: Int) -> HexColor {
        HexColor(
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            alpha: Double(a) / 255.0
        )
    }
}
