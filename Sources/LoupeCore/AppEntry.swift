import Foundation

public struct AppEntry: Equatable, Hashable, Sendable {
    public let url: URL
    public let path: String
    public let displayName: String
    public let fileName: String
    public let pinyinFull: String
    public let pinyinInitials: String
    public let englishInitials: String
    public let normalizedDisplayName: String
    public let normalizedFileName: String
    let alternatePinyinFulls: [String]
    let alternatePinyinInitials: [String]
    let compactFileName: String
    let displayWords: [String]
    let fileWords: [String]

    public init(url: URL, displayName: String, fileName: String) {
        self.url = url
        self.path = url.path
        self.displayName = displayName
        self.fileName = fileName

        let displayAnalysis = PinyinHelper.analyze(displayName)
        pinyinFull = displayAnalysis.full
        pinyinInitials = displayAnalysis.initials
        alternatePinyinFulls = displayAnalysis.alternateFulls
        alternatePinyinInitials = displayAnalysis.alternateInitials
        englishInitials = fileName == displayName
            ? displayAnalysis.initials
            : PinyinHelper.initials(fileName)

        let normalizedDisplay = SearchEngine.normalize(displayName)
        let normalizedFile = fileName == displayName ? normalizedDisplay : SearchEngine.normalize(fileName)
        normalizedDisplayName = normalizedDisplay
        normalizedFileName = normalizedFile
        compactFileName = normalizedFile.filter { !$0.isWhitespace }
        displayWords = SearchEngine.words(inRaw: displayName)
        fileWords = fileName == displayName ? displayWords : SearchEngine.words(inRaw: fileName)
    }

    public static func == (lhs: AppEntry, rhs: AppEntry) -> Bool {
        lhs.path == rhs.path && lhs.displayName == rhs.displayName && lhs.fileName == rhs.fileName
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(path)
        hasher.combine(displayName)
        hasher.combine(fileName)
    }
}
