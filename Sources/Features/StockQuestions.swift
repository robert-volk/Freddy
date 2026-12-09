import Foundation

/// A spoken question about one company's share price ("what is Apple stock at?", "price of Tesla stock").
/// Answered on the phone: only the company name goes to Yahoo Finance, nothing from Freddy's memory.
enum StockLookup {
    private static let lead = #"^(?:(?:ok|okay|hey|please|so|and),? )*(?:(?:what(?:'s| is| was)|how(?:'s| is| are)|tell me|give me|show me|check|get|look up|find|read)\s+)?(?:me\s+)?(?:the\s+)?(?:current\s+|latest\s+|today'?s\s+)?"#
    private static let tail = #"(?:\s+(?:at|doing|trading|trading at|priced at|right now|now|today|currently|this morning|so far))*\s*\??$"#
    private static let notNames: Set<String> = ["the", "a", "my", "your", "our", "this", "that", "any", "which", "what", "how", "it", "stock", "share",
                                                "stocks", "shares", "market", "price", "list", "watch", "alerts"]

    static func parse(_ text: String) -> String? {
        let t = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        func capture(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), m.numberOfRanges > 1,
                  let r = Range(m.range(at: 1), in: t) else { return nil }
            return String(t[r])
        }
        let name = capture(lead + #"(?:stock |share )?price (?:of|for) (.+?)(?:'s)?(?: stock| shares?)?"# + tail)
            ?? capture(lead + #"(.+?)(?:'s)? (?:stock|shares?)(?: price)?"# + tail)
        guard var n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return nil }
        n = n.replacingOccurrences(of: #"^(?:the|a|an)\s+"#, with: "", options: .regularExpression)
        let words = n.split(separator: " ").map(String.init)
        guard (1...4).contains(words.count), !words.contains(where: { notNames.contains($0) }) else { return nil }
        return n
    }

    static func answer(_ name: String) async -> String {
        guard let match = await StockService.search(name).first else {
            return "I couldn't find a stock called \(name)."
        }
        guard let q = await StockService.quote(match.symbol) else {
            return "I couldn't get a price for \(name) just now. Try again in a minute."
        }
        let spoken = q.name.replacingOccurrences(of: #",?\s+(?:Inc|Incorporated|Corp|Corporation|Ltd|Limited|plc|PLC)\.?$"#,
                                                 with: "", options: .regularExpression)
        let units = ["USD": "US dollars", "CAD": "Canadian dollars"][q.currency] ?? q.currency
        let change = q.changePercent
        let move = abs(change) < 0.05 ? "unchanged from the previous close"
            : "\(change > 0 ? "up" : "down") \(String(format: "%.1f", abs(change))) percent from the previous close"
        return "\(spoken) is at \(String(format: "%.2f", q.price)) \(units), \(move)."
    }
}
