import XCTest

/// Fails when the code uses a localization key that `Localizable.xcstrings`
/// doesn't have, or has without a translation for one of the shipped
/// languages (UX audit 2026-12, U-1: `purgeConfirm.title` was missing, so the
/// destructive confirmation read "Purge colorvivo.com?" in all 21 languages).
///
/// It reads the Swift sources and the catalog from the repository checkout
/// (located from this file's path), so it needs no app resources at runtime.
final class LocalizationCatalogTests: XCTestCase {
    private static let languages = [
        "ar", "ca", "de", "el", "en", "es", "es-MX", "fr", "he", "hu", "it",
        "ja", "ko", "nb", "nl", "pl", "pt-PT", "ro", "sv", "th", "zh-Hans"
    ]

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // FlarePurgeTests
            .deletingLastPathComponent()   // repo root
    }

    func testEveryKeyUsedInCodeIsInTheCatalogAndTranslated() throws {
        let catalogURL = repoRoot.appendingPathComponent("FlarePurge/Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let catalog = try XCTUnwrap(
            (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: Any]
        )

        let used = try Self.usedKeys(
            in: repoRoot.appendingPathComponent("FlarePurge"),
            knownPrefixes: Self.prefixes(of: catalog.keys)
        )
        XCTAssertGreaterThan(used.count, 200, "The source scan found suspiciously few keys")

        var problems: [String] = []
        for (key, locations) in used.sorted(by: { $0.key < $1.key }) {
            guard let entry = catalog[key] as? [String: Any] else {
                problems.append("missing key \(key) (\(locations.first ?? ""))")
                continue
            }
            if entry["shouldTranslate"] as? Bool == false { continue }
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let untranslated = Self.languages.filter { language in
                let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
                let value = unit?["value"] as? String ?? ""
                return value.isEmpty
            }
            if !untranslated.isEmpty {
                problems.append("\(key) has no translation for \(untranslated.joined(separator: ", "))")
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))
    }

    func testScannerRecognisesKeysAndSkipsSymbolsAndLogTags() throws {
        let source = """
        Text("zoneList.title", bundle: .main)
        String(localized: "brandNew.key", defaultValue: "x")
        Image(systemName: "zoneList.fill")
        Label("x", systemImage: "zone.fill")
        ErrorDisplay.log(error, operation: "zoneList.load")
        let title: LocalizedStringResource = "zoneList.subtitle"
        """
        let keys = Self.keys(inSource: source, knownPrefixes: ["zoneList"])
        XCTAssertEqual(keys, ["zoneList.title", "brandNew.key", "zoneList.subtitle"])
    }

    // MARK: - Scanner

    /// First segment of every dotted key in the catalog ("zoneList", "a11y"…).
    private static func prefixes<S: Sequence>(of keys: S) -> Set<String> where S.Element == String {
        Set(keys.compactMap { key in
            guard key.contains("."), !key.contains(" ") else { return nil }
            return key.split(separator: ".").first.map(String.init)
        })
    }

    private static func usedKeys(in directory: URL, knownPrefixes: Set<String>) throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let source = try String(contentsOf: url, encoding: .utf8)
            for key in keys(inSource: source, knownPrefixes: knownPrefixes) {
                result[key, default: []].append(url.lastPathComponent)
            }
        }
        return result
    }

    private static let literal = try! NSRegularExpression(
        pattern: #""([a-z][A-Za-z0-9]*(?:\.[A-Za-z0-9]+)+)""#
    )
    /// Contexts where a dotted literal is an SF Symbol, a log tag or a
    /// defaults key, never a localization key.
    private static let skipContext = try! NSRegularExpression(
        pattern: #"(systemImage|systemName|system|icon|operation|forKey|suiteName|identifier|id)\s*:\s*$|AppStorage\(\s*$|Image\(\s*$"#
    )
    /// Contexts that make any dotted literal a localization key.
    private static let localizationContext = try! NSRegularExpression(
        pattern: #"(localized:\s*|LocalizedStringResource\(\s*|NSLocalizedString\(\s*|Text\(\s*)$"#
    )

    static func keys(inSource source: String, knownPrefixes: Set<String>) -> [String] {
        var keys: [String] = []
        for line in source.components(separatedBy: .newlines) {
            let nsLine = line as NSString
            for match in literal.matches(in: line, range: NSRange(location: 0, length: nsLine.length)) {
                let key = nsLine.substring(with: match.range(at: 1))
                let before = nsLine.substring(to: match.range.location)
                let beforeRange = NSRange(location: 0, length: (before as NSString).length)
                if skipContext.firstMatch(in: before, range: beforeRange) != nil { continue }
                let prefix = key.split(separator: ".").first.map(String.init) ?? ""
                if knownPrefixes.contains(prefix)
                    || localizationContext.firstMatch(in: before, range: beforeRange) != nil {
                    keys.append(key)
                }
            }
        }
        return keys
    }
}
