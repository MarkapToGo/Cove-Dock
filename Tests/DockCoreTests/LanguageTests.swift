import Foundation
import Testing

/// Every language has every text, and the app uses no text that is missing.
struct LanguageTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func texts(_ language: URL) throws -> [String: String] {
        try #require(NSDictionary(contentsOf: language.appending(path: "Localizable.strings")) as? [String: String], "\(language.lastPathComponent)")
    }

    @Test func allLanguagesAreComplete() throws {
        let files = FileManager.default, languages = try files.contentsOfDirectory(at: Self.root.appending(path: "Resources"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "lproj" }
        #expect(languages.count == 10)
        let english = try texts(Self.root.appending(path: "Resources/en.lproj"))
        for language in languages {
            let texts = try texts(language)
            #expect(Set(texts.keys) == Set(english.keys), "\(language.lastPathComponent)")
            for (key, value) in texts {
                #expect(!value.isEmpty)
                // A missing or extra place for a name would crash or show nonsense.
                #expect(key.matches(of: /%@/).count == value.matches(of: /%(\d\$)?@/).count, "\(language.lastPathComponent): \(key)")
            }
        }
        for file in try files.contentsOfDirectory(at: Self.root.appending(path: "Sources/CoveDock"), includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            for used in try String(contentsOf: file, encoding: .utf8).matches(of: /text\("([^"\\]+)"\)/) { #expect(english[String(used.1)] != nil, "\(used.1)") }
        }
    }
}
