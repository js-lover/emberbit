import Foundation

/// Estimated API list prices (USD per million tokens). Only an estimate: subscription
/// (Pro / Max) users don't pay per token. Cache write = 1.25x input, cache read = 0.1x input.
enum TokenPricing {
    struct Price: Equatable { let input: Double; let output: Double }

    /// Checked in order; first substring match wins (more specific versions first).
    static let table: [(match: String, price: Price)] = [
        ("fable-5-2", Price(input: 8, output: 40)), ("mythos-5-2", Price(input: 8, output: 40)),
        ("fable", Price(input: 10, output: 50)), ("mythos", Price(input: 10, output: 50)),
        ("opus-5-5", Price(input: 4, output: 20)),
        ("opus-5", Price(input: 5, output: 25)),
        ("opus-4-8", Price(input: 5, output: 25)), ("opus-4-7", Price(input: 5, output: 25)),
        ("opus-4-6", Price(input: 5, output: 25)), ("opus-4-5", Price(input: 5, output: 25)),
        ("opus", Price(input: 15, output: 75)), // Opus 4 / 4.1 / 3
        ("sonnet-5", Price(input: 2, output: 10)), // Sonnet 5 / 5.5
        ("sonnet", Price(input: 3, output: 15)),
        ("haiku-5", Price(input: 0.10, output: 0.50)),
        ("haiku-4", Price(input: 1, output: 5)),
        ("3-5-haiku", Price(input: 0.80, output: 4)), ("haiku-3-5", Price(input: 0.80, output: 4)),
        ("haiku", Price(input: 0.25, output: 1.25)),
    ]
    static let fallback = Price(input: 3, output: 15) // unknown -> Sonnet

    static func price(for model: String) -> Price {
        let m = model.lowercased()
        return table.first { m.contains($0.match) }?.price ?? fallback
    }

    static func cost(model: String, input: Int, output: Int, cacheWrite: Int, cacheRead: Int) -> Double {
        let p = price(for: model)
        let tokens = Double(input) * p.input + Double(output) * p.output
            + Double(cacheWrite) * p.input * 1.25 + Double(cacheRead) * p.input * 0.1
        return tokens / 1_000_000
    }

    static func cost(_ u: UsageEntry) -> Double {
        cost(model: u.model, input: u.input, output: u.output, cacheWrite: u.cacheWrite, cacheRead: u.cacheRead)
    }

    /// "1,2M", "34,5K", "812"
    static func compact(_ n: Int) -> String {
        let d = Double(n)
        if d >= 1_000_000 { return String(format: "%.1fM", d / 1_000_000).replacingOccurrences(of: ".", with: ",") }
        if d >= 1_000 { return String(format: "%.1fK", d / 1_000).replacingOccurrences(of: ".", with: ",") }
        return "\(n)"
    }

    static func usd(_ v: Double) -> String {
        String(format: v < 10 ? "$%.2f" : "$%.0f", v)
    }
}

extension StatsStore {
    /// Adds one deduped assistant message's usage to its day.
    func recordUsage(_ u: UsageEntry) {
        recordTokens(on: u.date, input: u.input, output: u.output, cacheWrite: u.cacheWrite, cacheRead: u.cacheRead,
                     cost: TokenPricing.cost(u))
    }
}
