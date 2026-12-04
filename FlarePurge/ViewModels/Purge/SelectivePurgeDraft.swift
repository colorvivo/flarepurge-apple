import Foundation
import CloudflareKit

/// What a selective purge sends: URLs (`files`) or hostnames (`hosts`).
enum SelectivePurgeTarget: String, Equatable, CaseIterable {
    case urls
    case hosts
}

/// The lists of a selective purge and the rules for adding to them
/// (UX audit 2026-12, U-6 / U-7 / U-8). Pure value type, so it is tested
/// without a view.
struct SelectivePurgeDraft: Equatable {
    let zoneName: String
    var target: SelectivePurgeTarget = .urls
    /// One list per type: switching between URLs and hostnames keeps both,
    /// on Mac and iOS alike (it used to wipe the list on Mac and silently
    /// send it as the other type on iOS).
    private(set) var urls: [String] = []
    private(set) var hosts: [String] = []

    init(zoneName: String) {
        self.zoneName = zoneName.lowercased()
    }

    var entries: [String] {
        target == .urls ? urls : hosts
    }

    /// Why an entry was not added.
    enum Rejection: Error, Equatable {
        case notInZone(String)
        case invalid(String)

        var entry: String {
            switch self {
            case .notInZone(let entry), .invalid(let entry): return entry
            }
        }
    }

    /// Adds every entry found in `text` (one per line, or separated by
    /// spaces or commas, as a paste from a spreadsheet or a log gives them).
    /// URLs without a scheme get `https://`. Entries outside the zone, or
    /// malformed, are returned instead of added. Duplicates are skipped.
    @discardableResult
    mutating func add(_ text: String) -> [Rejection] {
        var rejections: [Rejection] = []
        for raw in Self.split(text) {
            switch validate(raw) {
            case .success(let entry):
                if target == .urls {
                    if !urls.contains(entry) { urls.append(entry) }
                } else {
                    if !hosts.contains(entry) { hosts.append(entry) }
                }
            case .failure(let rejection):
                rejections.append(rejection)
            }
        }
        return rejections
    }

    mutating func remove(_ entry: String) {
        if target == .urls {
            urls.removeAll { $0 == entry }
        } else {
            hosts.removeAll { $0 == entry }
        }
    }

    mutating func removeAll() {
        if target == .urls { urls.removeAll() } else { hosts.removeAll() }
    }

    /// After a partial URL purge, keeps only the URLs of the batches that
    /// failed, so purging again retries exactly those (U-8). Batches are
    /// consecutive groups of `CacheService.maxURLsPerRequest`.
    mutating func keepOnlyFailures(of batch: CachePurgeBatchResult, sent: [String]) {
        let size = CacheService.maxURLsPerRequest
        var failed: [String] = []
        for chunk in batch.chunks where !chunk.isSuccess {
            let start = chunk.chunkIndex * size
            let end = min(start + chunk.urlCount, sent.count)
            if start < end { failed.append(contentsOf: sent[start..<end]) }
        }
        urls = failed
    }

    /// Room left in the request being filled: Cloudflare takes
    /// `CacheService.maxURLsPerRequest` items per request and longer lists
    /// are split. 100 for an empty list, 0 for a full request.
    static func remainingInBatch(count: Int, size: Int = CacheService.maxURLsPerRequest) -> Int {
        guard count > 0 else { return size }
        let inLast = count % size
        return inLast == 0 ? 0 : size - inLast
    }

    // MARK: - Rules

    static func split(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline || $0 == "," })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>")) }
            .filter { !$0.isEmpty }
    }

    func validate(_ raw: String) -> Result<String, Rejection> {
        switch target {
        case .hosts:
            let host = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !host.contains("/"), !host.contains(":"), !host.isEmpty else {
                return .failure(.invalid(raw))
            }
            return belongsToZone(host) ? .success(host) : .failure(.notInZone(raw))
        case .urls:
            var candidate = raw
            if !candidate.lowercased().hasPrefix("http://") && !candidate.lowercased().hasPrefix("https://") {
                candidate = "https://" + candidate
            }
            guard let components = URLComponents(string: candidate),
                  let host = components.host?.lowercased(), !host.isEmpty else {
                return .failure(.invalid(raw))
            }
            return belongsToZone(host) ? .success(candidate) : .failure(.notInZone(raw))
        }
    }

    /// The zone itself or any subdomain of it.
    private func belongsToZone(_ host: String) -> Bool {
        host == zoneName || host.hasSuffix("." + zoneName)
    }
}
