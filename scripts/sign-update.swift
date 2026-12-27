// Writes update.json and its signature. Usage: COVE_UPDATE_KEY=… swift scripts/sign-update.swift <version> <Cove-Dock.zip> <folder>
import CryptoKit
import Foundation

let arguments = CommandLine.arguments, folder = URL(filePath: arguments[3])
guard let raw = ProcessInfo.processInfo.environment["COVE_UPDATE_KEY"].flatMap({ Data(base64Encoded: $0) }), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
    print("COVE_UPDATE_KEY is missing or not a key."); exit(1)
}
// The app only accepts the key that is written into it. Another one would cut everybody off from updates.
let source = try String(contentsOf: URL(filePath: "Sources/DockCore/Updates.swift"), encoding: .utf8)
guard ProcessInfo.processInfo.environment["COVE_TRIAL"] != nil || source.contains(key.publicKey.rawRepresentation.base64EncodedString()) else { print("This key doesn't fit the one in Updates.swift."); exit(1) }
let archive = try Data(contentsOf: URL(filePath: arguments[2]))
let hash = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
let text = Data(#"{"app":"app.cove.Dock","version":"\#(arguments[1])","sha256":"\#(hash)","size":\#(archive.count)}"#.utf8)
try text.write(to: folder.appending(path: "update.json"))
try Data(key.signature(for: text).base64EncodedString().utf8).write(to: folder.appending(path: "update.json.sig"))
print("Signed version \(arguments[1])")
