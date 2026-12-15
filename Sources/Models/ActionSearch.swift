import Foundation

/// Fuzzy title matching that understands Chinese via pinyin: "jt" / "jietu" / "截图" all match 截图.
public enum ActionSearch {
    public struct Keys: Sendable, Equatable {
        public let plain: String     // lowercased title without spaces
        public let pinyin: String    // full pinyin without spaces
        public let initials: String  // first letter of every pinyin syllable / latin word
    }

    public static func keys(for title: String) -> Keys {
        let lower = title.lowercased()
        let latin = (lower.applyingTransform(.mandarinToLatin, reverse: false) ?? lower)
            .applyingTransform(.stripDiacritics, reverse: false) ?? lower
        let words = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return Keys(
            plain: lower.replacingOccurrences(of: " ", with: ""),
            pinyin: words.joined(),
            initials: String(words.compactMap(\.first))
        )
    }

    /// Higher is better; nil means no match.
    public static func score(query rawQuery: String, keys: Keys) -> Int? {
        let query = rawQuery.lowercased().replacingOccurrences(of: " ", with: "")
        guard !query.isEmpty else { return 0 }
        if keys.plain.hasPrefix(query) { return 100 }
        if keys.initials.hasPrefix(query) { return 90 }
        if keys.pinyin.hasPrefix(query) { return 80 }
        if keys.plain.contains(query) { return 60 }
        if keys.initials.contains(query) { return 50 }
        if keys.pinyin.contains(query) { return 40 }
        return nil
    }

    public static func filter(_ actions: [QuickAction], query: String, cache: inout [String: Keys]) -> [QuickAction] {
        let scored: [(QuickAction, Int)] = actions.compactMap { action in
            let k: Keys
            if let cached = cache[action.title] {
                k = cached
            } else {
                k = keys(for: action.title)
                cache[action.title] = k
            }
            return score(query: query, keys: k).map { (action, $0) }
        }
        return scored.enumerated()
            .sorted { lhs, rhs in
                lhs.element.1 != rhs.element.1 ? lhs.element.1 > rhs.element.1 : lhs.offset < rhs.offset
            }
            .map(\.element.0)
    }
}
