import SwiftUI

/// Stats window: today's and last 7 days' tokens with an estimated (list price) cost.
struct TokenUsageBox: View {
    @ObservedObject var stats: StatsStore

    var body: some View {
        let today = stats.today
        let week = TokenUsageBox.sum(stats.lastDays(7).map(\.stats))
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 18) {
                    column(L("Bugün", "Today"), today)
                    Divider().frame(height: 52)
                    column(L("Son 7 gün", "Last 7 days"), week)
                    Spacer(minLength: 0)
                }
                Text(L("Tahmini maliyet API liste fiyatlarıyla hesaplanır (önbellek yazma 1,25×, okuma 0,1× girdi). Pro/Max aboneliğinde token başına ödeme yapılmaz.", "Estimated cost uses API list prices (cache write 1.25×, read 0.1× input). Pro/Max subscriptions don't pay per token."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        } label: {
            Label(L("Token kullanımı · tahmini", "Token usage · estimated"), systemImage: "number.circle.fill")
        }
    }

    static func sum(_ days: [DayStats]) -> DayStats {
        days.reduce(into: DayStats()) { a, d in
            a.tokensIn += d.tokensIn; a.tokensOut += d.tokensOut
            a.tokensCacheWrite += d.tokensCacheWrite; a.tokensCacheRead += d.tokensCacheRead
            a.costUSD += d.costUSD
        }
    }

    private func column(_ title: String, _ d: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("~" + TokenPricing.usd(d.costUSD))
                    .font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.orange)
                    .help(L("Tahmini API maliyeti", "Estimated API cost"))
            }
            Text(L("\(TokenPricing.compact(d.tokensTotal)) token", "\(TokenPricing.compact(d.tokensTotal)) tokens"))
                .font(.title3.weight(.semibold)).monospacedDigit()
            Text(L("girdi \(TokenPricing.compact(d.tokensIn)) · çıktı \(TokenPricing.compact(d.tokensOut)) · önbellek \(TokenPricing.compact(d.tokensCacheWrite))↑ \(TokenPricing.compact(d.tokensCacheRead))↓", "input \(TokenPricing.compact(d.tokensIn)) · output \(TokenPricing.compact(d.tokensOut)) · cache \(TokenPricing.compact(d.tokensCacheWrite))↑ \(TokenPricing.compact(d.tokensCacheRead))↓"))
                .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}
