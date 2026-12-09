import Foundation

struct StockQuote: Equatable {
    var symbol: String
    var name: String
    var price: Double
    var previousClose: Double
    var currency: String
    var dayHigh: Double? = nil
    var dayLow: Double? = nil
    var volume: Double? = nil
    var yearHigh: Double? = nil
    var yearLow: Double? = nil

    var changePercent: Double { previousClose > 0 ? (price - previousClose) / previousClose * 100 : 0 }
}

struct StockMatch: Identifiable, Equatable {
    var symbol: String
    var name: String
    var exchange: String
    var id: String { symbol }
}

/// Free quotes from Yahoo Finance's public chart/search endpoints (no key; may be delayed up to ~15 minutes).
enum StockService {
    private static func get(_ url: URL) async -> Any? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    static func search(_ text: String) async -> [StockMatch] {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty,
              var comps = URLComponents(string: "https://query1.finance.yahoo.com/v1/finance/search") else { return [] }
        comps.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "quotesCount", value: "8"),
                            URLQueryItem(name: "newsCount", value: "0")]
        guard let url = comps.url,
              let json = await get(url) as? [String: Any],
              let quotes = json["quotes"] as? [[String: Any]] else { return [] }
        return quotes.compactMap { item in
            guard let symbol = item["symbol"] as? String,
                  let type = item["quoteType"] as? String, ["EQUITY", "ETF"].contains(type) else { return nil }
            let name = (item["longname"] as? String) ?? (item["shortname"] as? String) ?? symbol
            return StockMatch(symbol: symbol, name: name, exchange: (item["exchDisp"] as? String) ?? "")
        }
    }

    static func quote(_ symbol: String) async -> StockQuote? {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=1d&interval=1d"),
              let json = await get(url) as? [String: Any],
              let chart = json["chart"] as? [String: Any],
              let result = (chart["result"] as? [[String: Any]])?.first,
              let meta = result["meta"] as? [String: Any],
              let price = meta["regularMarketPrice"] as? Double else { return nil }
        let previous = (meta["previousClose"] as? Double) ?? (meta["chartPreviousClose"] as? Double) ?? 0
        guard previous > 0 else { return nil }
        let name = (meta["longName"] as? String) ?? (meta["shortName"] as? String) ?? symbol
        return StockQuote(symbol: symbol, name: name, price: price, previousClose: previous,
                          currency: (meta["currency"] as? String) ?? "USD",
                          dayHigh: meta["regularMarketDayHigh"] as? Double, dayLow: meta["regularMarketDayLow"] as? Double,
                          volume: meta["regularMarketVolume"] as? Double,
                          yearHigh: meta["fiftyTwoWeekHigh"] as? Double, yearLow: meta["fiftyTwoWeekLow"] as? Double)
    }

    /// The most recent news headline for a stock, if Yahoo has one.
    static func headline(_ symbol: String) async -> String? {
        guard var comps = URLComponents(string: "https://query1.finance.yahoo.com/v1/finance/search") else { return nil }
        comps.queryItems = [URLQueryItem(name: "q", value: symbol), URLQueryItem(name: "quotesCount", value: "0"),
                            URLQueryItem(name: "newsCount", value: "1")]
        guard let url = comps.url, let json = await get(url) as? [String: Any],
              let title = (json["news"] as? [[String: Any]])?.first?["title"] as? String else { return nil }
        return title
    }
}
