import Foundation

private struct SearchFields: Equatable, Sendable {
    let text: String
    let source: String
    let kind: String
    let paths: [String]
    init(_ entry: ClipboardEntry) { text = (entry.customTitle ?? "") + "\n" + entry.text; source = entry.source.name; kind = entry.kind.title; paths = entry.filePaths }
}

private struct SearchDocument: Sendable {
    let fields: SearchFields
    let bytes: Data
    let analysis: ContentAnalysis
    init(_ fields: SearchFields, analysis: ContentAnalysis = ContentAnalysis()) {
        self.analysis = analysis
        self.fields = fields
        bytes = Self.normalized(([fields.text, fields.source, fields.kind] + fields.paths).joined(separator: "\n"))
    }
    static func normalized(_ string: String) -> Data {
        Data(string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).utf8)
    }
    func matches(_ tokens: [Data]) -> Bool { tokens.allSatisfy { bytes.range(of: $0) != nil } }
}

enum HistorySearch {
    static func ordered(_ entries: [ClipboardEntry], order: [UUID]?) -> [ClipboardEntry] {
        guard let order else { return entries }
        let index = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        return order.compactMap { index[$0] }
    }
    static func matches(_ entry: ClipboardEntry, query: String) -> Bool {
        let tokens = query.split(whereSeparator: \.isWhitespace).map { SearchDocument.normalized(String($0)) }
        return tokens.isEmpty || SearchDocument(SearchFields(entry)).matches(tokens)
    }
    static func filter(_ entries: [ClipboardEntry], order: [UUID]?, query: String,
                       favoritesOnly: Bool, kind: String) -> [ClipboardEntry] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map { SearchDocument.normalized(String($0)) }
        return ordered(entries, order: order).filter {
            (!favoritesOnly || $0.isFavorite) && (ContentKind.matchesFilter(kind, entryKind: $0.kind)) &&
            (tokens.isEmpty || SearchDocument(SearchFields($0)).matches(tokens))
        }
    }
}

/// One folded UTF-8 index shared by successive queries. No ICU collation work on each substring comparison.
actor HistorySearchIndex {
    private var documents: [UUID: SearchDocument] = [:]
    func prepare(_ entries: [ClipboardEntry]) throws {
        let retained = Set(entries.map(\.id))
        documents = documents.filter { retained.contains($0.key) }
        for entry in entries {
            try Task.checkCancellation()
            _ = document(for: entry)
        }
    }
    private func document(for entry: ClipboardEntry) -> SearchDocument {
        let fields = SearchFields(entry)
        if let document = documents[entry.id], document.fields == fields { return document }
        let document = SearchDocument(fields, analysis: ContentAnalyzer.analyze(entry))
        documents[entry.id] = document
        return document
    }
    func analyze(_ entries: [ClipboardEntry]) throws -> [UUID: ContentAnalysis] {
        try prepare(entries)
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.id, document(for: $0).analysis) })
    }
    func filter(_ entries: [ClipboardEntry], order: [UUID]?, query: String,
                favoritesOnly: Bool, kind: String, rule: SmartRule? = nil, commandsOnly: Bool = false) throws -> [ClipboardEntry] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map { SearchDocument.normalized(String($0)) }
        var result: [ClipboardEntry] = []
        for entry in HistorySearch.ordered(entries, order: order) {
            try Task.checkCancellation()
            let document = document(for: entry)
            guard !commandsOnly || document.analysis.command != nil, (!favoritesOnly || entry.isFavorite), document.analysis.matches(kind, entry: entry), rule?.matches(entry, analysis: document.analysis) != false else { continue }
            if tokens.isEmpty || document.matches(tokens) { result.append(entry) }
        }
        return result
    }
}
