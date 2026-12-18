import CoreFoundation
import Foundation

public enum PinyinHelper {
    public struct Analysis: Equatable, Sendable {
        public let full: String
        public let initials: String
    }

    public static func analyze(_ name: String) -> Analysis {
        let converted = latin(name)
        let full = normalize(converted).filter { $0.isLetter || $0.isNumber }
        let initials = extractInitials(from: converted)
        return Analysis(full: full, initials: initials)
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
}
