import CoreFoundation
import Foundation

public enum PinyinHelper {
    public struct Analysis: Equatable, Sendable {
        public let full: String
        public let initials: String
        public let alternateFulls: [String]
        public let alternateInitials: [String]

        public init(full: String, initials: String, alternateFulls: [String] = [], alternateInitials: [String] = []) {
            self.full = full
            self.initials = initials
            self.alternateFulls = alternateFulls
            self.alternateInitials = alternateInitials
        }
    }

    /// Common polyphonic Chinese characters in macOS app names whose CFStringTransform default
    /// pronunciation differs from everyday usage (e.g. 音乐 -> yin le vs yin yue).
    private static let commonPolyphoneOverrides: [Character: String] = [
        "乐": "yue",
        "重": "chong",
        "长": "chang",
        "行": "hang",
        "调": "tiao",
        "藏": "cang",
        "传": "chuan",
        "数": "shu"
    ]

    public static func analyze(_ name: String) -> Analysis {
        let converted = latin(name)
        let full = normalize(converted).filter { $0.isLetter || $0.isNumber }
        let initials = extractInitials(from: converted)

        var altFulls: [String] = []
        var altInitials: [String] = []
        if name.contains(where: { commonPolyphoneOverrides[$0] != nil }) {
            let overridden = latinReplacingPolyphones(name)
            let altFull = normalize(overridden).filter { $0.isLetter || $0.isNumber }
            let altInit = extractInitials(from: overridden)
            if !altFull.isEmpty, altFull != full { altFulls.append(altFull) }
            if !altInit.isEmpty, altInit != initials { altInitials.append(altInit) }
        }
        return Analysis(full: full, initials: initials, alternateFulls: altFulls, alternateInitials: altInitials)
    }

    public static func full(_ name: String) -> String {
        analyze(name).full
    }

    public static func initials(_ name: String) -> String {
        extractInitials(from: latin(name))
    }

    private static func extractInitials(from text: String) -> String {
        let raw = text.split { !$0.isLetter && !$0.isNumber }.map { word -> String in
            guard let first = word.first else { return "" }
            var initials = String(first)
            for index in word.indices.dropFirst() where word[index].isUppercase {
                let previous = word[word.index(before: index)]
                let next = word.index(after: index)
                if !previous.isUppercase || (next < word.endIndex && word[next].isLowercase) {
                    initials.append(word[index])
                }
            }
            return initials
        }.joined()
        return normalize(raw)
    }

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private static func latin(_ name: String) -> String {
        if name.utf8.allSatisfy({ $0 < 0x80 }) { return name }
        let text = NSMutableString(string: name)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformToLatin, false)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformStripDiacritics, false)
        return text as String
    }

    private static func latinReplacingPolyphones(_ name: String) -> String {
        var result = ""
        var chunk = ""
        func flushChunk() {
            guard !chunk.isEmpty else { return }
            result.append(latin(chunk))
            chunk.removeAll(keepingCapacity: true)
        }
        for character in name {
            if let override = commonPolyphoneOverrides[character] {
                flushChunk()
                if let last = result.last, !last.isWhitespace { result.append(" ") }
                result.append(override)
                result.append(" ")
            } else {
                chunk.append(character)
            }
        }
        flushChunk()
        return result
    }
}
