// Verifies a release manifest exactly the way the app does: the Ed25519
// signature over the canonical payload, checked against the public keys
// compiled into UpdateTrust.swift. tools/release.sh runs it on every release,
// so a manifest no installed app would accept never leaves this Mac.
//
// Usage: swift tools/verify_manifest.swift <latest.json> <UpdateTrust.swift>
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    print("FAIL \(message)")
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("usage: swift tools/verify_manifest.swift <latest.json> <UpdateTrust.swift>")
    exit(2)
}
guard let data = FileManager.default.contents(atPath: arguments[1]) else { fail("cannot read \(arguments[1])") }
guard let trust = try? String(contentsOfFile: arguments[2], encoding: .utf8) else { fail("cannot read \(arguments[2])") }

// Every base64 string in the trust file is a candidate key; the file holds
// nothing but the `rawPublicKeys` entries.
let pattern = try! NSRegularExpression(pattern: #""([A-Za-z0-9+/]{43}=)""#)
let keys = pattern.matches(in: trust, range: NSRange(trust.startIndex..., in: trust)).compactMap { match -> Curve25519.Signing.PublicKey? in
    guard let range = Range(match.range(at: 1), in: trust), let raw = Data(base64Encoded: String(trust[range])) else { return nil }
    return try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
}
guard !keys.isEmpty else { fail("no public key found in \(arguments[2])") }

guard let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let format = manifest["format"] as? Int,
      let version = manifest["version"] as? String,
      let build = manifest["build"] as? Int,
      let sha256 = manifest["sha256"] as? String,
      let url = manifest["url"] as? String,
      let signature = (manifest["signature"] as? String).flatMap({ Data(base64Encoded: $0) }) else {
    fail("the manifest is not the expected JSON shape")
}
guard format == 1 else { fail("unknown manifest format \(format)") }

// Byte-for-byte UpdateManifest.canonicalPayload().
let payload = Data("netisland-update v1\nversion:\(version)\nbuild:\(build)\nsha256:\(sha256)\nurl:\(url)".utf8)
guard signature.count == 64, keys.contains(where: { $0.isValidSignature(signature, for: payload) }) else {
    fail("the signature does not verify against the \(keys.count) compiled key(s)")
}
if let notes = manifest["notes"] as? String, !notes.isEmpty,
   let notesSigText = manifest["notesSignature"] as? String,
   let notesSig = Data(base64Encoded: notesSigText) {
    let notesPayload = Data("netisland-update-notes v1\n\(notes)".utf8)
    guard notesSig.count == 64,
          keys.contains(where: { $0.isValidSignature(notesSig, for: notesPayload) }) else {
        fail("the notes signature does not verify")
    }
}
print("OK latest.json: version \(version), build \(build); signature verifies against \(keys.count) compiled key(s)")
