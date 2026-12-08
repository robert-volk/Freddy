import Foundation

/// Spoken questions about the Stock alerts list ("how is my stock list doing?"). Answered on the phone: the list is
/// never sent to the dashboard or to Claude, only the ticker symbols go to Yahoo Finance for prices.
enum StockQuestion: Equatable {
    case summary, names, up, down, triggers, change

    private static let about = #"\b(?:stocks? (?:watch ?)?list|stock watch|watch ?list|my (?:stocks?|shares|stock portfolio|portfolio)|stock (?:alerts?|portfolio|triggers?)|stocks (?:i'?m|i am|am i|i) (?:watching|following))\b"#

    static func parse(_ text: String) -> StockQuestion? {
        let t = text.lowercased().replacingOccurrences(of: "’", with: "'")
        func has(_ pattern: String) -> Bool { t.range(of: pattern, options: .regularExpression) != nil }
        guard has(about), !has(#"\b(?:remind|reminder|e-?mail|document)\b"#) else { return nil }
        if has(#"^(?:(?:ok|okay|hey|please|can you|could you),? )*(?:add|put|remove|delete|take|stop watching)\b"#) { return .change }
        if has(#"\b(?:alerts?|triggers?)\b"#) { return .triggers }
        if has(#"\b(?:down|losing|losers?|lost|dropp(?:ed|ing)|fell|falling|red|worst)\b"#) { return .down }
        if has(#"\b(?:up(?! with)|gaining|gainers?|gained|rose|rising|green|best|winners?)\b"#) { return .up }
        if has(#"\b(?:what(?:'s| is| are)?|which(?: stocks?| companies)?(?: are| is)?)\b.{0,12}\b(?:on|in|watching|following)\b"#)
            || has(#"^(?:read|list|name|tell me)\b.{0,20}\b(?:list|stocks)\b"#) && !has(#"\b(?:doing|perform\w*|price\w*)\b"#) {
            return .names
        }
        return .summary
    }
}

extension StockWatcher {
    /// The answer to a spoken stock list question, with prices fetched now.
    func spokenAnswer(_ question: StockQuestion) async -> String {
        if question == .change {
            return "To change your stock list, open Stock alerts from the menu."
        }
        let list = watches
        guard !list.isEmpty else { return "Your stock list is empty. Add stocks from Stock alerts in the menu." }

        if question == .names {
            return "You're watching \(ListStore.joined(list.map { Self.spokenName($0.name) }))."
        }
        if question == .triggers {
            let lines = list.map { "\(Self.spokenName($0.name)), \($0.rising ? "up" : "down") \(Self.number($0.percent)) percent" }
            return "Your stock alerts: " + lines.joined(separator: "; ") + "."
        }

        var found: [(name: String, quote: StockQuote)] = []
        var missing: [String] = []
        for w in list {
            if let q = await StockService.quote(w.symbol) { found.append((Self.spokenName(w.name), q)) }
            else { missing.append(Self.spokenName(w.name)) }
        }
        guard !found.isEmpty else { return "I couldn't get stock prices just now. Try again in a minute." }
        let note = missing.isEmpty ? "" : " I couldn't get a price for \(ListStore.joined(missing))."
        let mixed = Set(found.map { $0.quote.currency }).count > 1
        found.sort { $0.quote.changePercent > $1.quote.changePercent }

        func line(_ item: (name: String, quote: StockQuote)) -> String {
            let change = item.quote.changePercent
            let move = abs(change) < 0.05 ? "unchanged" : "\(change > 0 ? "up" : "down") \(String(format: "%.1f", abs(change))) percent"
            let unit = mixed ? " " + (["USD": "US", "CAD": "Canadian"][item.quote.currency] ?? item.quote.currency) : ""
            return "\(item.name) is \(move), at \(String(format: "%.2f", item.quote.price))\(unit)"
        }
        func say(_ items: [(name: String, quote: StockQuote)]) -> String {
            items.map { line($0) }.joined(separator: ". ") + "."
        }

        let gainers = found.filter { $0.quote.changePercent >= 0.05 }
        let losers = Array(found.filter { $0.quote.changePercent <= -0.05 }.reversed())   // biggest drop first
        if question == .up {
            return (gainers.isEmpty ? "None of your stocks are up from the previous close." : say(Array(gainers.prefix(8)))) + note
        }
        if question == .down {
            return (losers.isEmpty ? "None of your stocks are down from the previous close." : say(Array(losers.prefix(8)))) + note
        }

        let flat = found.count - gainers.count - losers.count
        var counts: [String] = []
        if !gainers.isEmpty { counts.append("\(gainers.count) up") }
        if !losers.isEmpty { counts.append("\(losers.count) down") }
        if flat > 0 { counts.append("\(flat) unchanged") }
        let head = found.count == 1 ? "" : "Of your \(found.count) stocks, \(ListStore.joined(counts)) from the previous close. "

        if found.count <= 8 { return head + say(found) + note }
        var parts = head
        if !gainers.isEmpty { parts += "Biggest gains: " + say(Array(gainers.prefix(3))) + " " }
        if !losers.isEmpty { parts += "Biggest drops: " + say(Array(losers.prefix(3))) }
        return parts + note
    }

    /// "Apple Inc." reads better as "Apple".
    private static func spokenName(_ name: String) -> String {
        name.replacingOccurrences(of: #",?\s+(?:Inc|Incorporated|Corp|Corporation|Ltd|Limited|plc|PLC)\.?$"#,
                                  with: "", options: .regularExpression)
    }

    private static func number(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}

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
