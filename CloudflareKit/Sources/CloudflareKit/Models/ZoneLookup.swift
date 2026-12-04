import Foundation

/// Finds the zone a pasted URL belongs to, locally (no request): the zone
/// whose name is the URL's host or its closest parent domain.
///
/// `https://www.shop.example.com:8443/a?b` → host `www.shop.example.com` →
/// zone `shop.example.com` if it exists, else `example.com`. Hosts and zone
/// names are compared in their ASCII (punycode) form, lowercased and without
/// the trailing dot, so `https://Bücher.example.` finds `xn--bcher-kva.example`
/// and the other way round.
public enum ZoneLookup {
    /// The host in what the user typed or pasted, normalized for matching,
    /// or `nil` when it doesn't look like a URL or a domain (a plain search
    /// word, an IP address, an empty string).
    public static func host(in text: String) -> String? {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>"))
        guard !rest.isEmpty, !rest.contains(where: { $0.isWhitespace }) else { return nil }
        if let scheme = rest.range(of: "://") {
            rest = String(rest[scheme.upperBound...])
        } else if rest.hasPrefix("//") {
            rest = String(rest.dropFirst(2))
        }
        if let end = rest.firstIndex(where: { "/?#\\".contains($0) }) {
            rest = String(rest[..<end])
        }
        if let at = rest.lastIndex(of: "@") {
            rest = String(rest[rest.index(after: at)...])
        }
        // IPv6 literals have no zone.
        if rest.hasPrefix("[") { return nil }
        if let colon = rest.lastIndex(of: ":") {
            let port = rest[rest.index(after: colon)...]
            guard port.allSatisfy(\.isASCII), port.allSatisfy(\.isNumber) else { return nil }
            rest = String(rest[..<colon])
        }
        return normalizedDomain(rest)
    }

    /// A domain in the form used for matching: Unicode dots mapped to `.`,
    /// lowercased, NFC, without the trailing dot, each non-ASCII label in
    /// punycode (`xn--…`). `nil` when it isn't a domain with at least two
    /// labels, or is an IPv4 address.
    public static func normalizedDomain(_ raw: String) -> String? {
        var text = raw
        for dot in ["\u{3002}", "\u{FF0E}", "\u{FF61}"] {
            text = text.replacingOccurrences(of: dot, with: ".")
        }
        text = text.lowercased().precomposedStringWithCanonicalMapping
        while text.hasSuffix(".") { text.removeLast() }
        let labels = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 }) else { return nil }
        if labels.allSatisfy({ $0.allSatisfy(\.isNumber) }) { return nil }
        var ascii: [String] = []
        for label in labels {
            if label.unicodeScalars.allSatisfy(\.isASCII) {
                guard label.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }) else {
                    return nil
                }
                ascii.append(label)
            } else {
                guard let encoded = Punycode.encode(label) else { return nil }
                ascii.append("xn--" + encoded)
            }
        }
        return ascii.joined(separator: ".")
    }

    /// The candidate whose zone name is `host` or its longest parent domain.
    /// When several share that name (the same domain in two accounts), the
    /// first one wins.
    public static func bestMatch<Candidate>(
        forHost host: String,
        in candidates: [Candidate],
        name: (Candidate) -> String
    ) -> Candidate? {
        var best: (candidate: Candidate, length: Int)?
        for candidate in candidates {
            guard let zone = normalizedDomain(name(candidate)) else { continue }
            guard host == zone || host.hasSuffix("." + zone) else { continue }
            if best == nil || zone.count > best!.length {
                best = (candidate, zone.count)
            }
        }
        return best?.candidate
    }

    /// The zone of `text` among `zones`, if `text` holds a URL or a domain.
    public static func zone(for text: String, in zones: [Zone]) -> Zone? {
        guard let host = host(in: text) else { return nil }
        return bestMatch(forHost: host, in: zones, name: \.name)
    }
}

/// Punycode (RFC 3492) encoding of one label, as used by IDNA.
enum Punycode {
    private static let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700
    private static let initialBias = 72, initialN = 128

    static func encode(_ label: String) -> String? {
        let input = Array(label.unicodeScalars).map { Int($0.value) }
        var output = input.filter { $0 < 0x80 }.map { Character(UnicodeScalar(UInt8($0))) }
        let basicCount = output.count
        var handled = basicCount
        if basicCount > 0 { output.append("-") }
        var n = initialN, delta = 0, bias = initialBias
        while handled < input.count {
            guard let m = input.filter({ $0 >= n }).min() else { return nil }
            let (product, overflow) = (m - n).multipliedReportingOverflow(by: handled + 1)
            guard !overflow else { return nil }
            delta += product
            n = m
            for c in input {
                if c < n { delta += 1 }
                if c == n {
                    var q = delta
                    var k = base
                    while true {
                        let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                        if q < t { break }
                        output.append(digit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(digit(q))
                    bias = adapt(delta: delta, points: handled + 1, first: handled == basicCount)
                    delta = 0
                    handled += 1
                }
            }
            delta += 1
            n += 1
        }
        return String(output)
    }

    private static func digit(_ value: Int) -> Character {
        Character(UnicodeScalar(UInt8(value < 26 ? value + 97 : value + 22)))
    }

    private static func adapt(delta: Int, points: Int, first: Bool) -> Int {
        var delta = first ? delta / damp : delta / 2
        delta += delta / points
        var k = 0
        while delta > ((base - tMin) * tMax) / 2 {
            delta /= base - tMin
            k += base
        }
        return k + (base - tMin + 1) * delta / (delta + skew)
    }
}
