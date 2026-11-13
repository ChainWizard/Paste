import Foundation
import Testing
@testable import PasteCore

struct LocalizationTests {
    @Test func preferredLanguagesResolveInOrder() {
        #expect(L10n.resolve(["ja-JP", "en-US"]) == "ja")
        #expect(L10n.resolve(["fr-FR", "ko-KR", "en"]) == "ko")
        #expect(L10n.resolve(["zh-CN"]) == "zh-Hans")
        #expect(L10n.resolve(["zh-Hans-HK"]) == "zh-Hans")
        #expect(L10n.resolve(["zh_TW", "ar-SA"]) == "ar")
        #expect(L10n.resolve(["zh-Hant", "ja"]) == "ja")
        #expect(L10n.resolve(["de-DE"]) == "en")
        #expect(L10n.resolve([]) == "en")
    }
    @Test func everyLanguageHasMatchingResources() throws {
        let englishURL = try #require(L10n.bundle(for: "en")?.url(forResource: "Localizable", withExtension: "strings"))
        let english = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: englishURL), format: nil) as? [String: String])
        #expect(english.count > 300)
        for language in L10n.supported {
            let url = try #require(L10n.bundle(for: language)?.url(forResource: "Localizable", withExtension: "strings"))
            let values = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
            #expect(Set(values.keys) == Set(english.keys))
            for (key, value) in values {
                #expect(!value.isEmpty)
                #expect(value.components(separatedBy: "%@").count == english[key]!.components(separatedBy: "%@").count)
            }
        }
        #expect(L10n.string("搜索", language: "en") == "Search")
        #expect(L10n.string("搜索", language: "ja") == "検索")
        #expect(L10n.string("搜索", language: "ko") == "검색")
        #expect(L10n.string("搜索", language: "ar") == "بحث")
        #expect(L10n.string("搜索", language: "fr") == "Search")
    }
    @Test func pluralFormsCoverArabicCategories() {
        for (value, category) in [(0, "zero"), (1, "one"), (2, "two"), (3, "few"), (10, "few"), (11, "many"), (99, "many"), (100, "other"), (102, "other"), (103, "few")] {
            #expect(L10n.pluralCategory(value, language: "ar") == category)
            for unit in L10n.CountUnit.allCases {
                let result = L10n.count(value, unit, language: "ar")
                #expect(!result.contains("{count}") && !result.contains("count."))
            }
        }
        #expect(L10n.count(1, .files, language: "en") == "1 file")
        #expect(L10n.count(2, .files, language: "en") == "2 files")
        #expect(L10n.count(2, .files, language: "ar") == "ملفان")
    }
    @Test func localizedDigitsValidateWithoutPermissiveParsing() throws {
        #expect(L10n.integer("١٢٣") == 123)
        #expect(L10n.integer("۱۲۳") == 123)
        #expect(L10n.integer("１２３") == 123)
        for value in ["", "1.5", "-2", "1e3", "12x", "Ⅻ", "²", "99999999999999999999999999"] { #expect(L10n.integer(value) == nil) }
        var draft = StorageSettingsDraft(policy: HistoryPolicy())
        draft.retentionDays = "٣٠"; draft.maximumItems = "١٠٠"; draft.maximumMegabytes = "٥٠"
        #expect(try draft.validated() == HistoryPolicy(retentionDays: 30, maximumItems: 100, maximumBytes: 50 * 1_048_576))
    }
    @Test func filtersUseStableIDsAndKeepUserContent() throws {
        let text = "未命名 · مرحبًا · https://example.com/%@ · 日本語 한국어"
        let entry = ClipboardEntry(kind: .text, text: text, capturedAt: .now, source: CaptureSource(name: "用户命名", bundleID: nil), customTitle: "文本", fingerprint: "fixture", byteCount: text.utf8.count)
        #expect(entry.title == "文本")
        #expect(ContentKind.matchesFilter("text", entryKind: .text))
        #expect(ContentKind.matchesFilter("文本", entryKind: .text))
        #expect(!ContentKind.matchesFilter("image", entryKind: .text))
        #expect(HistorySearch.filter([entry], order: nil, query: "مرحبًا", favoritesOnly: false, kind: "text").first?.text == text)
        let roundTrip = try JSONDecoder().decode(ClipboardEntry.self, from: JSONEncoder().encode(entry))
        #expect(roundTrip == entry)
        let board = Pinboard(name: "未命名")
        #expect(try JSONDecoder().decode(Pinboard.self, from: JSONEncoder().encode(board)).name == "未命名")
    }
    @Test func interpolatedValuesAreNeverReinterpretedAsFormats() {
        let value = "%@ %s \"quoted\" 日本語 مرحبًا"
        let message = L("选择\(value)，来自\(value)")
        #expect(message.components(separatedBy: value).count == 3)
    }
}
