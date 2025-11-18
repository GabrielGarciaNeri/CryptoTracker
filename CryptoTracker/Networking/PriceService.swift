
import Foundation

// MARK: Public types

public struct PriceQuote: Sendable {
    public let symbol: String
    public let price: Double
    public let at: Date
}

public protocol PriceServing {
    func fetchPrices(for symbols: [String]) async throws -> [String: PriceQuote]
}

// MARK: Service

public struct PriceService: PriceServing {
    public var apiKey: String?
    public var freeBase = URL(string: "https://api.freecryptoapi.com/v1")!
    public var quoteCurrency = "USD"

    public init(apiKey: String?) { self.apiKey = apiKey }

    public func fetchPrices(for symbols: [String]) async throws -> [String: PriceQuote] {
        let syms = Array(symbols.map { $0.uppercased() }.prefix(4))
        guard !syms.isEmpty else { return [:] }

        // 1) Try FreeCryptoAPI
        if let byFree = try? await fetchWithFreeCryptoAPI(syms), !byFree.isEmpty {
            return byFree
        }

        // 2) Fallback: CoinGecko simple price (reliable, no key)
        return try await fetchWithCoinGecko(syms)
    }

    // MARK: FreeCryptoAPI attempt
    private func fetchWithFreeCryptoAPI(_ symbols: [String]) async throws -> [String: PriceQuote] {
        // Try the shapes that returned 200. if empty, give up quickly
        let attempts: [(String, String?)] = [
            ("symbol", "USD"),
            ("symbol", nil),
            ("symbols", "USD"),
            ("symbols", nil)
        ]
        for (paramKey, currencyKey) in attempts {
            var comps = URLComponents(url: freeBase.appendingPathComponent("getData"), resolvingAgainstBaseURL: false)!
            var items: [URLQueryItem] = [URLQueryItem(name: paramKey, value: symbols.map { $0.lowercased() }.joined(separator: ","))]
            if let currencyKey { items.append(URLQueryItem(name: "convert", value: currencyKey)) }
            if let apiKey, !apiKey.isEmpty { items.append(URLQueryItem(name: "apikey", value: apiKey)) }
            comps.queryItems = items

            var req = URLRequest(url: comps.url!)
            if let apiKey, !apiKey.isEmpty {
                req.addValue(apiKey, forHTTPHeaderField: "X-API-Key")
                req.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { continue }

           
            struct Wrap: Decodable { let status: String?; let symbols: [Item]? }
            struct Item: Decodable { let symbol: String?; let price: Double?; let timestamp: String? }
            if let w = try? JSONDecoder().decode(Wrap.self, from: data), let arr = w.symbols, !arr.isEmpty {
                let iso = ISO8601DateFormatter()
                var out: [String: PriceQuote] = [:]
                for it in arr {
                    guard let s = it.symbol?.uppercased(), let p = it.price else { continue }
                    let d = it.timestamp.flatMap(iso.date(from:)) ?? Date()
                    out[s] = .init(symbol: s, price: p, at: d)
                }
                if !out.isEmpty { return out }
            }
        }
        return [:] // nothing usable from FreeCryptoAPI
    }

    // MARK: CoinGecko fallback

    private func fetchWithCoinGecko(_ symbols: [String]) async throws -> [String: PriceQuote] {
        // Map common tickers to CoinGecko ids
        let idMap: [String: String] = [
            "BTC": "bitcoin", "ETH": "ethereum", "SOL": "solana",
            "ADA": "cardano", "DOGE": "dogecoin", "XRP": "ripple",
            "BNB": "binancecoin", "AVAX": "avalanche-2", "DOT": "polkadot",
            "MATIC": "matic-network", "LTC": "litecoin", "LINK": "chainlink"
        ]
        let ids = symbols.compactMap { idMap[$0] }
        guard !ids.isEmpty else { return [:] }

        var comps = URLComponents(string: "https://api.coingecko.com/api/v3/simple/price")!
        comps.queryItems = [
            URLQueryItem(name: "ids", value: ids.joined(separator: ",")),
            URLQueryItem(name: "vs_currencies", value: "usd")
        ]
        let url = comps.url!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        var out: [String: PriceQuote] = [:]
        for sym in symbols {
            if let id = idMap[sym],
               let o = root[id] as? [String: Any],
               let p = o["usd"] as? Double {
                out[sym] = .init(symbol: sym, price: p, at: Date())
            }
        }
        return out
    }
}

