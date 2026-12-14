import Foundation
import Testing
@testable import PasteCore

private func sample(_ text: String, kind: ContentKind = .text) -> ClipboardEntry {
    ClipboardEntry(kind: kind, text: text, capturedAt: .now, source: CaptureSource(name: "Fixture", bundleID: nil), fingerprint: ClipboardEntry.digest(kind: kind, data: Data(text.utf8)), byteCount: text.utf8.count)
}
struct ContentAnalysisTests {
    @Test func colorsRecognizeOnlyCompleteValidValues() {
        for text in ["#123", "#1234", "#021322", "#112233AA", " RGB(2, 19, 34) ", "rgb(100% 0% 50% / 25%)", "hsl(120, 100%, 50%)", "hsla(240deg 100% 50% / .5)"] {
            #expect(ContentAnalyzer.analyze(sample(text)).color != nil, "\(text)")
        }
        for text in ["#02132", "#12345g", "#123456789", "red", "prefix #123", "rgb(256,0,0)", "rgb(-1 0 0)", "rgba(0,0,0,2)", "rgb(1, 2 3)", "hsl(120,100,50)"] {
            #expect(ClipboardColor.parse(text) == nil, "\(text)")
        }
        #expect(ContentAnalyzer.analyze(sample("#02132")).invalidColor)
        #expect(!ContentAnalyzer.analyze(sample("Ticket #02132 please")).invalidColor)
    }
    @Test func conversionsPreserveAlphaAndChannelValues() throws {
        let original = try #require(ClipboardColor.parse("#1234"))
        #expect(original.hex == "#11223344")
        for value in [original.rgb, original.hsl] {
            let converted = try #require(ClipboardColor.parse(value))
            #expect(abs(converted.red-original.red) < 0.001)
            #expect(abs(converted.green-original.green) < 0.001)
            #expect(abs(converted.blue-original.blue) < 0.001)
            #expect(abs(converted.alpha-original.alpha) < 0.001)
        }
        #expect(ClipboardColor.parse("hsl(-120 100% 50%)")?.hex == "#0000FF")
        #expect(ClipboardColor.parse("rgb(0 0 0)")?.rgb == "rgb(0 0 0)")
    }
    @Test func jsonFormattingChangesWhitespaceOnly() throws {
        let text = #"{ "large": 900719925474099312345, "n": 1.2300e+5, "s": " a,{}\" ", "duplicate":1, "duplicate":2,"empty": [ ] }"#
        let entry = sample(text)
        let result = ContentAnalyzer.analyze(entry)
        #expect(result.isJSON && result.codeLanguage == "JSON")
        let pretty = try #require(ContentAnalyzer.formatJSON(text, pretty: true))
        let compact = try #require(ContentAnalyzer.formatJSON(text, pretty: false))
        #expect(compact.contains("900719925474099312345"))
        #expect(compact.contains("1.2300e+5"))
        #expect(compact.contains(#""duplicate":1,"duplicate":2"#))
        #expect(ContentAnalyzer.formatJSON(pretty, pretty: false) == compact)
        #expect(entry.text == text && entry.richTextData == nil)
        #expect(ContentAnalyzer.analyze(sample(#"{"a":}"#)).invalidJSON)
        #expect(ContentAnalyzer.formatJSON("{\"a\":}", pretty: true) == nil)
        #expect(!ContentAnalyzer.analyze(sample("12345")).isJSON)
        for invalid in ["[1,]", "{\"a\":1,}", "[1, \n]", "{\"a\":01}"] { #expect(!ContentAnalyzer.validJSON(invalid)) }
    }
    @Test func recognitionIsBoundedAndDoesNotInterpretProseAsCode() {
        for text in ["Hello world", "Please select a color for the next meeting.", "My class starts at 9", "hello@example.com", "2026-11-13", "42", "#02132"] {
            #expect(ContentAnalyzer.analyze(sample(text)).codeLanguage == nil)
        }
        for (text, language) in [("func greet() {\n print(\"Hi\")\n}", "Swift"), ("def greet(name):\n    return name", "Python"), ("const value = 42;", "JavaScript / TypeScript"), ("SELECT id FROM users WHERE id = 1;", "SQL"), ("package main\nfunc main() {}", "Go"), ("```rust\nlet x = 2;\n```", "Rust")] {
            #expect(ContentAnalyzer.analyze(sample(text)).codeLanguage == language)
        }
        let huge = "{\"x\":\"" + String(repeating: "x", count: ContentAnalyzer.maximumJSONBytes) + "\"}"
        #expect(!ContentAnalyzer.analyze(sample(huge)).isJSON)
        #expect(ContentAnalyzer.formatJSON(huge, pretty: true) == nil)
        #expect(!ContentAnalyzer.validJSON(String(repeating: "[", count: 65) + String(repeating: "]", count: 65)))
    }
    @Test func domainsMatchBoundariesNotURLSubstrings() {
        let rule = SmartRule(kind: .domain, domain: "Example.COM")
        for (url, expected) in [("https://example.com/a", true), ("https://api.example.com/a", true), ("https://notexample.com", false), ("https://example.com.evil.test", false), ("https://evil.test/?url=example.com", false), ("https://example.com@evil.test", false)] {
            let entry = sample(url, kind: .link)
            #expect(rule.matches(entry, analysis: ContentAnalyzer.analyze(entry)) == expected)
        }
        let international = sample("https://bücher.de/page", kind: .link)
        #expect(SmartRule(kind: .domain, domain: "xn--bcher-kva.de").matches(international, analysis: ContentAnalyzer.analyze(international)))
        let strict = SmartRule(kind: .domain, domain: "example.com", includesSubdomains: false)
        let sub = sample("https://api.example.com", kind: .link)
        #expect(!strict.matches(sub, analysis: ContentAnalyzer.analyze(sub)))
        for invalid in ["example.com/path", "example.com:443", "https://example.com", "foo..com", "-example.com", "example.com@evil.test"] { #expect(SmartRule.normalizedDomain(invalid) == nil) }
    }
    @Test func smartBoardsPersistWithoutPinningAndSearchIntersectsRules() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = HistoryRepository(directory: dir)
        _ = try await repo.load(policy: HistoryPolicy())
        let color = try await repo.insert(ClipboardCapture(content: .text("#123"), source: CaptureSource(name: "Palette", bundleID: nil))).entries[0]
        _ = try await repo.insert(ClipboardCapture(content: .text("ordinary"), source: CaptureSource(name: "Notes", bundleID: nil)))
        let board = Pinboard(name: "Palette", rule: SmartRule(kind: .color))
        let saved = try await repo.savePinboard(board)
        #expect(saved.entries.allSatisfy { !$0.isProtected })
        #expect(saved.pinboards.first?.order.isEmpty == true)
        await #expect(throws: (any Error).self) { try await repo.pin(color.id, to: board.id) }
        let reopened = HistoryRepository(directory: dir)
        let loaded = try await reopened.load(policy: HistoryPolicy())
        #expect(loaded.pinboards.first?.rule == board.rule)
        let index = HistorySearchIndex()
        #expect(try await index.filter(loaded.entries, order: nil, query: "123", favoritesOnly: false, kind: "all", rule: board.rule).map(\.id) == [color.id])
        #expect(try await index.filter(loaded.entries, order: nil, query: "ordinary", favoritesOnly: false, kind: "all", rule: board.rule).isEmpty)
        let edited = try await repo.editText(color.id, text: "now ordinary")
        #expect(try await index.filter(edited.entries, order: nil, query: "", favoritesOnly: false, kind: "color").isEmpty)
        #expect(try await repo.removePinboard(board.id).entries.count == 2)
    }
    @Test func smartDefinitionsSyncWithoutMaterializingMembership() async throws {
        let dir = try temporaryHistory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = HistoryRepository(directory: dir.appendingPathComponent("a")), b = HistoryRepository(directory: dir.appendingPathComponent("b"))
        for repo in [a,b] {
            _ = try await repo.load(policy: HistoryPolicy())
            _ = try await repo.configureSync(enabled: true, deviceName: "Fixture")
            _ = try await repo.bindSyncAccount("test", generation: "g")
        }
        let board = Pinboard(name: "Code", rule: SmartRule(kind: .code))
        _ = try await a.savePinboard(board)
        let pending = try await a.syncPending(account: "test", generation: "g")
        #expect(pending.contains { $0.operation.schema == 2 && $0.operation.board?.rule == board.rule })
        let remote = try await b.applySyncPage(SyncPage(changes: pending, token: Data([1]), more: false), account: "test", generation: "g")
        #expect(remote.pinboards.first?.rule == board.rule && remote.entries.isEmpty)
        var edit = board; edit.rule = SmartRule(kind: .domain, domain: "example.com")
        _ = try await a.savePinboard(edit)
        let changes = try await a.syncPending(account: "test", generation: "g")
        let updated = try await b.applySyncPage(SyncPage(changes: changes, token: Data([2]), more: false), account: "test", generation: "g")
        #expect(updated.pinboards.first?.rule == edit.rule)
    }
}

struct CommandTests {
    @Test func shellExamplesAndProse() {
        for value in ["git", "git status", "git add .\ngit commit -m \"hello\"\ngit push",
                      "go mod tidy", "GOOS=linux GOARCH=amd64 go build -o ./bin/server ./cmd/server",
                      "cargo build --release", "rustup update", "sudo systemctl restart nginx",
                      "sudo -u root systemctl restart nginx",
                      "ssh user@example.org", "docker run -d \\\n  --name demo redis", "ls", "pwd",
                      "$ git log", "user@host:~$ systemctl status nginx", "./deploy.sh production",
                      "/usr/bin/python3 script.py",
                      "ps aux | grep nginx | awk '{print $2}'", "cd backend && go mod tidy && go build",
                      "TAG=v1.2.3\ndocker build -t app:$TAG .",
                      "#!/usr/bin/env bash\nset -euo pipefail\nif [ -f Cargo.toml ]; then\n  cargo test\nfi",
                      "curl -X POST https://api.example.com -d '{\n  \"a\": 1\n}'",
                      "open -a Xcode", "make test", "kill -9 1234", "which swift", "service nginx restart",
                      "cat README.md", "ping 8.8.8.8", "echo $PATH", "poetry install",
                      "```bash\n# example\nkubectl get pods\n```"] {
            let analysis = ContentAnalyzer.analyze(sample(value))
            #expect(analysis.command != nil && analysis.codeLanguage == "Shell", "\(value)")
        }
        for value in ["go", "go to school", "git is a tool", "Git 是版本控制工具", "请执行 git status",
                      "git status\nOn branch main", "fn main() {}", "func main() {}", "export const foo = 1;",
                      "SELECT * FROM users", "https://example.org", "go build\nerror: failed", "# a comment",
                      "/Applications/Visual Studio Code.app", "/Users/alice/My Documents/report.pdf",
                      "/login page not found", "./README.md", "./src/main.swift",
                      "open door", "make coffee", "find peace", "free", "free trial", "top secret",
                      "cat is cute.", "echo chamber", "ping me later", "kill bill", "service unavailable",
                      "port 8080 is busy", "zip code 10001", "diff between A and B", "which one",
                      "man of steel", "sudo is a tool", "DEBUG=true", "set the table", "poetry is art",
                      "git status " + String(repeating: "x", count: 16384)] {
            #expect(ContentAnalyzer.analyze(sample(value)).command == nil, "\(value)")
        }
    }

    @Test func filterUsesOriginalRecordsAndIntersectsSearch() async throws {
        let index = HistorySearchIndex()
        let command = sample("cargo build --release")
        let entries = [sample("please build"), command, sample("git status")]
        _ = try await index.analyze(entries)
        let matches = try await index.filter(entries, order: nil, query: "build", favoritesOnly: false, kind: "all", commandsOnly: true)
        #expect(matches == [command])
        let favorites = try await index.filter(entries, order: nil, query: "", favoritesOnly: true, kind: "all", commandsOnly: true)
        #expect(favorites.isEmpty)
    }

    @Test func independentRetentionAndLegacyPolicy() throws {
        let now = Date()
        var command = sample("git status"), note = sample("ordinary note"), favorite = sample("cargo run")
        command.capturedAt = now.addingTimeInterval(-60 * 86400)
        note.capturedAt = command.capturedAt
        favorite.capturedAt = now.addingTimeInterval(-400 * 86400)
        favorite.isFavorite = true
        let entries = [note, command, favorite]
        func kept(_ policy: HistoryPolicy) -> [ClipboardEntry] {
            HistoryRetention.retained(entries, policy: policy, now: now)
        }
        let json = #"{"retentionDays":30,"maximumItems":1000,"maximumBytes":524288000}"#
        let old = try JSONDecoder().decode(HistoryPolicy.self, from: Data(json.utf8))
        #expect(old == HistoryPolicy())
        #expect(kept(old) == [command, favorite])
        #expect(kept(HistoryPolicy(retentionDays: 0, commandRetentionDays: 7)) == [note, favorite])
        #expect(kept(HistoryPolicy(commandRetentionDays: 0)) == [command, favorite])
        #expect(kept(HistoryPolicy(maximumItems: 1)) == [favorite])
        var draft = StorageSettingsDraft(policy: HistoryPolicy(commandRetentionDays: 90))
        #expect(try draft.validated().commandRetentionDays == 90)
        draft.commandRetentionDays = "3651"
        #expect(throws: HistoryFailure.self) { try draft.validated() }
    }
}

extension CommandTests {
    @Test func oldHistorySurvivesReloadAndUsesStoredCommandDeadline() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = HistoryRepository(directory: directory)
        let now = Date(), past = now.addingTimeInterval(-60 * 86400)
        _ = try await repo.load(policy: HistoryPolicy(), now: past)
        let capture = ClipboardCapture(content: .text("go mod tidy"), source: CaptureSource(name: "Browser", bundleID: nil), date: past)
        let original = try await repo.insert(capture, now: past)
        let restored = HistoryRepository(directory: directory)
        let snapshot = try await restored.load(policy: HistoryPolicy(), now: now)
        #expect(snapshot.entries == original.entries)
        let result = try await restored.updatePolicy(HistoryPolicy(commandRetentionDays: 45), now: now)
        #expect(result.entries.isEmpty)
        let reopened = try await HistoryRepository(directory: directory).load(policy: HistoryPolicy())
        #expect(reopened.policy.commandRetentionDays == 45)
    }

    @Test func migrationNeverShortensLongerOrUnlimitedRetention() throws {
        for days in [0, 720] {
            let json = #"{"retentionDays":\#(days),"maximumItems":1000,"maximumBytes":524288000}"#
            let policy = try JSONDecoder().decode(HistoryPolicy.self, from: Data(json.utf8))
            #expect(policy.commandRetentionDays == days)
        }
    }
}
