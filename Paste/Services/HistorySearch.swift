import Foundation

enum HistorySearch {
    static func filter(_ entries: [ClipboardEntry], order: [UUID]?, query: String,
                       favoritesOnly: Bool, kind: String) -> [ClipboardEntry] {
        let ordered: [ClipboardEntry]
        if let order {
            let index = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            ordered = order.compactMap { index[$0] }
        } else { ordered = entries }
        return ordered.filter {
            (!favoritesOnly || $0.isFavorite) && (kind == "全部" || kind == $0.kind.title) && $0.matches(query)
        }
    }
}
