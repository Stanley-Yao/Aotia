import Foundation
import CryptoKit

private final class EnclosureReader: NSObject, XMLParserDelegate {
    let expectedURL: String
    var enclosure: [String: String]?
    init(expectedURL: String) { self.expectedURL = expectedURL }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        if elementName == "enclosure", attributeDict["url"] == expectedURL { enclosure = attributeDict }
    }
}

@main struct UpdateSignatureTests {
    static func main() throws {
        guard CommandLine.arguments.count == 4,
              let keyData = Data(base64Encoded: CommandLine.arguments[1]) else { fatalError("Pass public key, signed appcast, and archive") }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        let feed = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
        let text = String(decoding: feed, as: UTF8.self)
        let pattern = #"<!-- sparkle-signatures:\nedSignature: ([A-Za-z0-9+/=]+)\nlength: ([0-9]+)\n-->\s*$"#
        let regex = try NSRegularExpression(pattern: pattern)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let signatureRange = Range(match.range(at: 1), in: text),
              let lengthRange = Range(match.range(at: 2), in: text),
              let signature = Data(base64Encoded: String(text[signatureRange])),
              let length = Int(text[lengthRange]) else { fatalError("Signed feed metadata is missing") }
        let signed = Data(feed.prefix(length))
        precondition(length > 0 && length < feed.count && key.isValidSignature(signature, for: signed), "The published feed must verify under the app's public key")
        var changedFeed = signed
        changedFeed[length / 2] ^= 1
        precondition(!key.isValidSignature(signature, for: changedFeed), "Changing release metadata must invalidate its signature")
        let expectedURL = "https://aotia.app/updates/" + URL(fileURLWithPath: CommandLine.arguments[3]).lastPathComponent
        let reader = EnclosureReader(expectedURL: expectedURL)
        let parser = XMLParser(data: signed)
        parser.delegate = reader
        guard parser.parse(), let enclosure = reader.enclosure,
              let encoded = enclosure["sparkle:edSignature"], let archiveSignature = Data(base64Encoded: encoded),
              let expectedLength = enclosure["length"].flatMap(Int.init) else { fatalError("Signed feed lacks an archive signature/length") }
        precondition(enclosure["url"] == expectedURL, "The signed enclosure must point to the immutable release URL")
        let archive = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]), options: .mappedIfSafe)
        precondition(archive.count == expectedLength && key.isValidSignature(archiveSignature, for: archive), "Update bytes must match the signed enclosure")
        var changedArchive = archive
        changedArchive[min(8192, changedArchive.count / 2)] ^= 1
        precondition(!key.isValidSignature(archiveSignature, for: changedArchive), "A modified update archive must be rejected before extraction")
        print("PASS: appcast and archive verify with bundled public key; mutated feed and archive are rejected")
    }
}
