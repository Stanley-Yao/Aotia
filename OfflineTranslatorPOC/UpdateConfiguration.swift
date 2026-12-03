import Foundation

struct UpdateConfiguration {
    let feedURL: URL
    let publicKey: Data

    init?(info: [String: Any]) {
        guard let feed = info["SUFeedURL"] as? String,
              let url = URL(string: feed), url.scheme == "https",
              let rawHost = url.host, !rawHost.isEmpty,
              url.user == nil, url.password == nil,
              let key = info["SUPublicEDKey"] as? String,
              let data = Data(base64Encoded: key), data.count == 32 else { return nil }
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host != "example.com", !host.hasSuffix(".example.com") else { return nil }
        feedURL = url
        publicKey = data
    }
}
