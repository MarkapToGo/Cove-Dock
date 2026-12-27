import CryptoKit
import Foundation
import Security

/// Gets new versions of Cove Dock from its page on GitHub, the same way as Cove.
///
/// Every release is signed with a key that only the project has. The public half is below. Whatever doesn't fit is
/// never unpacked, even if it comes from the right address. An older version is never offered.
public struct Updates: Sendable {
    /// What a release says about itself. This text is what gets signed, and it holds the fingerprint of the download.
    public struct Release: Codable, Sendable, Equatable {
        /// Cove has the same key, so the text also says for which app it is.
        public let app: String, version: String, sha256: String, size: Int64
        public init(app: String = identifier, version: String, sha256: String, size: Int64) { (self.app, self.version, self.sha256, self.size) = (app, version, sha256, size) }
    }

    public enum Problem: Error, Equatable { case notSigned, damaged, wrongApp }

    public static let page = URL(string: "https://github.com/MarkapToGo/Cove-Dock/releases/latest")!
    public static let identifier = "app.cove.Dock"
    public static let standard = Updates(
        source: URL(string: "https://github.com/MarkapToGo/Cove-Dock/releases/latest/download/")!, publicKey: "ICmnAUacBFH0eg7l1p9R4uA06Ms/Mik5HLn1sugIR0M="
    )

    let source: URL, publicKey: String
    public init(source: URL, publicKey: String) { (self.source, self.publicKey) = (source, publicKey) }
    /// The same checks with files from another place, for trying it out.
    public func from(_ other: URL) -> Updates { Updates(source: other, publicKey: publicKey) }

    public static func isNewer(_ version: String, than current: String) -> Bool { version.compare(current, options: .numeric) == .orderedDescending }

    /// The newest release, or nil if this one is it.
    public func newest(after current: String) async throws -> Release? {
        let text = try await load("update.json"), signature = try await load("update.json.sig")
        let release = try read(text, signature: signature)
        return Self.isNewer(release.version, than: current) ? release : nil
    }

    func read(_ text: Data, signature: Data) throws -> Release {
        guard let key = Data(base64Encoded: publicKey).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }),
              let signature = Data(base64Encoded: signature, options: .ignoreUnknownCharacters), key.isValidSignature(signature, for: text),
              let release = try? JSONDecoder().decode(Release.self, from: text) else { throw Problem.notSigned }
        guard release.app == Self.identifier else { throw Problem.wrongApp }
        return release
    }

    /// Downloads and checks a release. The result waits on the same disk as the app, ready to change places with it.
    public func prepare(_ release: Release, for app: URL) async throws -> URL {
        let (file, response) = try await Self.session.download(from: source.appending(path: "Cove-Dock.zip"))
        try Self.check(response)
        return try Self.unpack(file, release, for: app)
    }

    static func unpack(_ archive: URL, _ release: Release, for app: URL) throws -> URL {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        guard Int64(data.count) == release.size, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == release.sha256 else { throw Problem.damaged }
        let work = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        try unzip(archive, to: work)
        let new = work.appending(path: "Cove Dock.app", directoryHint: .isDirectory)
        guard let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == identifier, info["CFBundleShortVersionString"] as? String == release.version else { throw Problem.wrongApp }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), nil) == errSecSuccess else { throw Problem.damaged }
        return new
    }

    static func unzip(_ archive: URL, to folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, folder.path]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// Lets a new version and the one in use change places in a single step, so there is always a whole app.
    /// The old one ends up among the temporary files, which macOS clears by itself.
    public static func exchange(_ app: URL, with new: URL) throws {
        if renamex_np(new.path, app.path, UInt32(RENAME_SWAP)) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Opens an app again as soon as this process has ended.
    public static func reopen(_ app: URL) {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh", "\(getpid())", app.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    /// Nothing is kept: no cookies, no cache.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        settings.timeoutIntervalForRequest = 30
        return URLSession(configuration: settings)
    }()

    private func load(_ name: String) async throws -> Data {
        let (data, response) = try await Self.session.data(from: source.appending(path: name))
        try Self.check(response)
        return data
    }

    private static func check(_ response: URLResponse) throws {
        if let answer = response as? HTTPURLResponse, answer.statusCode != 200 { throw URLError(.badServerResponse) }
    }
}
