import CatalogCore
import Foundation
import PrivacyLabels
import RankingEngine
import SearchEngine

// catalogctl — a thin shell over the engines, for relevance debugging and
// submission pre-flight checks outside a running service.
//
//   catalogctl validate <catalog.json>
//   catalogctl search <catalog.json> "<query>" [--locale ar-EG] [--free] [--limit 10]
//   catalogctl chart <signals.json> [--limit 10]
//   catalogctl privacy <declaration.json>
//
// Exit codes: 0 ok · 1 validation errors found · 2 usage / IO error.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("catalogctl: \(message)\n".utf8))
    exit(2)
}

func loadJSON<T: Decodable>(_ type: T.Type, from path: String) -> T {
    guard let data = FileManager.default.contents(atPath: path) else {
        fail("cannot read \(path)")
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    do {
        return try decoder.decode(type, from: data)
    } catch {
        fail("invalid JSON in \(path): \(error)")
    }
}

func option(_ name: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else {
    fail("usage: catalogctl <validate|search|chart|privacy> ...")
}

switch command {
case "validate":
    guard args.count >= 2 else { fail("usage: catalogctl validate <catalog.json>") }
    let listings = loadJSON([AppListing].self, from: args[1])
    var errorCount = 0
    for listing in listings {
        let issues = ListingValidator.validate(listing)
        errorCount += issues.filter { $0.severity == .error }.count
        if issues.isEmpty {
            print("✓ \(listing.id) publishable")
        } else {
            print("✗ \(listing.id)")
            for issue in issues { print("    \(issue)") }
        }
    }
    exit(errorCount > 0 ? 1 : 0)

case "search":
    guard args.count >= 3 else {
        fail("usage: catalogctl search <catalog.json> \"<query>\" [--locale xx-YY] [--free] [--limit N]")
    }
    let listings = loadJSON([AppListing].self, from: args[1])
    let locale = option("--locale", in: args) ?? "en-US"
    let limit = option("--limit", in: args).flatMap(Int.init) ?? 10
    let index = SearchIndex(listings: listings, locale: locale)
    let hits = index.search(
        args[2],
        filters: SearchFilters(freeOnly: args.contains("--free")),
        limit: limit
    )
    if hits.isEmpty {
        print("No results for \"\(args[2])\" (\(index.documentCount) documents indexed)")
    }
    for (offset, hit) in hits.enumerated() {
        let name = MetadataResolver.resolve(for: hit.listing, requestedLocale: locale)?.name
            ?? hit.listing.id.rawValue
        print("\(offset + 1). \(name)  [\(hit.listing.id)]  score \(String(format: "%.3f", hit.score))")
        for match in hit.explanation.matches.prefix(4) {
            let kind = match.isPrefixMatch ? "prefix"
                : match.typoDistance > 0 ? "typo×\(match.typoDistance)" : "exact"
            print("     \(match.queryTerm) → \(match.matchedTerm) in \(match.field.rawValue)"
                + " (\(kind), +\(String(format: "%.3f", match.contribution)))")
        }
    }

case "chart":
    guard args.count >= 2 else { fail("usage: catalogctl chart <signals.json> [--limit N]") }
    struct SignalRow: Decodable {
        var appID: String
        var dailyInstalls: [Int]
        var ratingSum: Int
        var ratingCount: Int
        var day7Retention: Double
        var daysSinceRelease: Int
        var daysSinceLastUpdate: Int
    }
    let rows = loadJSON([SignalRow].self, from: args[1])
    let limit = option("--limit", in: args).flatMap(Int.init) ?? 10
    let signals = rows.map {
        AppSignals(
            appID: AppID($0.appID),
            dailyInstalls: $0.dailyInstalls,
            ratingSum: $0.ratingSum,
            ratingCount: $0.ratingCount,
            day7Retention: $0.day7Retention,
            daysSinceRelease: $0.daysSinceRelease,
            daysSinceLastUpdate: $0.daysSinceLastUpdate
        )
    }
    for entry in ChartRanker().rank(signals, limit: limit) {
        let parts = entry.components
            .sorted { $0.key < $1.key }
            .map { "\($0.key) \(String(format: "%.3f", $0.value))" }
            .joined(separator: " · ")
        print("#\(entry.rank) \(entry.appID)  \(String(format: "%.3f", entry.score))  (\(parts))")
    }
    for signal in signals {
        let verdict = BurstDetector.evaluate(dailyInstalls: signal.dailyInstalls)
        if verdict.isSuspicious {
            print("⚠ \(signal.appID): \(verdict.reason) — queue for human review")
        }
    }

case "privacy":
    guard args.count >= 2 else { fail("usage: catalogctl privacy <declaration.json>") }
    let declaration = loadJSON(PrivacyDeclaration.self, from: args[1])
    let issues = PrivacyValidator.validate(declaration)
    for issue in issues { print(issue) }
    let label = PrivacyLabel.derive(from: declaration)
    if label.dataNotCollected {
        print("Label: Data Not Collected")
    } else {
        print("Label:")
        print("  Used to Track You: \(label.usedToTrackYou.map(\.rawValue).joined(separator: ", "))")
        print("  Linked to You:     \(label.linkedToYou.map(\.rawValue).joined(separator: ", "))")
        print("  Not Linked to You: \(label.notLinkedToYou.map(\.rawValue).joined(separator: ", "))")
    }
    exit(issues.contains { $0.severity == .error } ? 1 : 0)

default:
    fail("unknown command '\(command)'")
}
