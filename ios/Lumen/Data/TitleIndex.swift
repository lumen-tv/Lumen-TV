import Foundation

/// A list of titles prepared for "contains" searches: every title in lower case, one after the
/// other in one block of bytes. Preparing them once and scanning raw bytes finds text in 45,000
/// titles in about a millisecond; `localizedCaseInsensitiveContains` on each took over 60.
/// Compose note: like keeping a lower-cased copy of each name, but in a single ByteArray.
struct TitleIndex: Sendable {
    private var bytes: [UInt8] = []
    /// Where each title starts in `bytes`, plus the end of the last one.
    private var starts: [Int] = [0]

    init(_ titles: [String]) {
        bytes.reserveCapacity(titles.count * 28)
        starts.reserveCapacity(titles.count + 1)
        for title in titles {
            bytes.append(contentsOf: Self.fold(title).utf8)
            bytes.append(0x0A) // a line break, so a match can't run into the next title
            starts.append(bytes.count)
        }
    }

    /// Positions of the titles containing `text` (any case), in list order, at most `limit`.
    func matches(_ text: String, limit: Int = .max) -> [Int] {
        let needle = Array(Self.fold(text).utf8)
        guard !needle.isEmpty, !needle.contains(0x0A) else { return [] }
        var found: [Int] = []
        bytes.withUnsafeBytes { all in
            guard let base = all.baseAddress else { return }
            var at = 0, title = 0
            while found.count < limit, at < all.count,
                  let hit = memmem(base + at, all.count - at, needle, needle.count) {
                let offset = UnsafeRawPointer(hit) - base
                while starts[title + 1] <= offset { title += 1 }
                found.append(title)
                at = starts[title + 1] // one match per title is enough
            }
        }
        return found
    }

    /// The `limit` closest matches: the shortest titles (most of the title is what you typed),
    /// in list order when equally long.
    func closest(_ text: String, limit: Int) -> [Int] {
        let all = matches(text)
        return Array(all.sorted { (starts[$0 + 1] - starts[$0], $0) < (starts[$1 + 1] - starts[$1], $1) }.prefix(limit))
    }

    private static func fold(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        return text.folding(options: .caseInsensitive, locale: .current).precomposedStringWithCanonicalMapping
    }
}
