// RemoteBanners.swift
import Foundation

/// The GitHub outage banner, from Remote Config. Pure: the caller passes the
/// config's values and the user's languages.
///
/// `github_outage` (Boolean) turns it on. `github_outage_text` (JSON) can
/// replace its text, by language: `{"en": "…", "fr": "…"}`. Empty, or
/// without the user's language, the banner shows the app's own text. A
/// malformed value shows nothing. The banner never changes the lock.
enum OutageBanner {
    enum Wording: Equatable {
        /// The app's own text.
        case standard
        /// The config's text in the user's language.
        case custom(String)
    }

    static func wording(on: Bool, config: String, languages: [String]) -> Wording? {
        guard on else { return nil }
        if config.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .standard }
        guard let texts = RemoteJSON.decode([String: String].self, from: config),
              !texts.isEmpty,
              texts.values.allSatisfy(RemoteJSON.isFilled) else { return nil }
        return LanguagePick.best(of: texts, for: languages).map(Wording.custom) ?? .standard
    }
}

/// A message for every user, from Remote Config's `message` (JSON):
///
/// ```json
/// {"id": "2027-01-pricing",
///  "link": "https://example.com/news",
///  "copy": {"en": {"title": "…", "text": "…", "linkTitle": "…"}}}
/// ```
///
/// `link` and `linkTitle` are optional. The copy is in the user's language,
/// or English when that isn't given; without either, nothing shows. Once
/// dismissed, a message with that `id` stays dismissed, on every device.
/// Empty, or malformed, shows nothing.
struct MessageBanner: Equatable {
    let id: String
    let title: String
    let text: String
    let link: URL?
    /// The link's label, when the config gives one.
    let linkTitle: String?

    /// The key it is dismissed under, in `SyncedMarkers.dismissedMessages`.
    var dismissalKey: String { "message.\(id)" }

    static let maximumIDLength = 64

    static func parse(_ config: String, languages: [String]) -> MessageBanner? {
        guard let message = RemoteJSON.decode(Config.self, from: config) else { return nil }
        let id = message.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= maximumIDLength, !message.copy.isEmpty,
              message.copy.values.allSatisfy({ RemoteJSON.isFilled($0.title) && RemoteJSON.isFilled($0.text) })
        else { return nil }
        var link: URL?
        if let written = message.link {
            guard let url = URL(string: written), url.scheme?.lowercased() == "https",
                  url.host(percentEncoded: false).map({ !$0.isEmpty }) == true else { return nil }
            link = url
        }
        guard let copy = LanguagePick.best(of: message.copy, for: languages) ?? message.copy["en"] else { return nil }
        let linkTitle = copy.linkTitle.flatMap { RemoteJSON.isFilled($0) ? $0 : nil }
        return MessageBanner(id: id, title: copy.title, text: copy.text, link: link, linkTitle: linkTitle)
    }

    private struct Config: Decodable {
        let id: String
        let link: String?
        let copy: [String: Copy]
    }

    private struct Copy: Decodable {
        let title: String
        let text: String
        let linkTitle: String?
    }
}

/// Picks the entry for the user's language from a config's entries keyed
/// by language ("en", "pt-BR", "zh-Hans").
enum LanguagePick {
    /// The first of `languages` (most preferred first, as
    /// `Locale.preferredLanguages`) that `entries` has, trying each language
    /// whole and then without its region or script: "pt-BR", then "pt".
    /// Keys match without case, and "_" reads as "-".
    static func best<Value>(of entries: [String: Value], for languages: [String]) -> Value? {
        var byKey: [String: Value] = [:]
        for (key, value) in entries {
            byKey[canonical(key)] = value
        }
        for language in languages {
            var parts = canonical(language).split(separator: "-").map(String.init)
            while !parts.isEmpty {
                if let value = byKey[parts.joined(separator: "-")] { return value }
                parts.removeLast()
            }
        }
        return nil
    }

    private static func canonical(_ language: String) -> String {
        language.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-").lowercased()
    }
}

/// Reading Remote Config's JSON values.
enum RemoteJSON {
    static func decode<Value: Decodable>(_ type: Value.Type, from config: String) -> Value? {
        guard let data = config.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Text with something in it besides spaces.
    static func isFilled(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
