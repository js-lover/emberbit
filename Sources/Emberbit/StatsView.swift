import Charts
import SwiftUI

struct StatsView: View {
    @ObservedObject var stats: StatsStore
    @State private var range = 7
    @State private var confirmReset = false
    @AppStorage(L10n.defaultsKey) private var appLanguage = "system"

    var body: some View {
        let days = stats.lastDays(range)
        let totals = days.reduce(into: DayStats()) { acc, d in
            acc.tasks += d.stats.tasks; acc.seconds += d.stats.seconds; acc.interrupted += d.stats.interrupted
            acc.approved += d.stats.approved; acc.denied += d.stats.denied; acc.questions += d.stats.questions
            for (k, v) in d.stats.projects { acc.projects[k, default: 0] += v }
        }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                MascotView(mood: .happy, pixel: 2.5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Emberbit istatistikleri", "Emberbit statistics")).font(.title3.bold())
                    Text(L("Bugün \(stats.today.tasks) görev · \(StatsStore.duration(stats.today.seconds))", "Today \(L10n.count(stats.today.tasks, "task")) · \(StatsStore.duration(stats.today.seconds))"))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $range) {
                    Text(L("7 gün", "7 days")).tag(7)
                    Text(L("30 gün", "30 days")).tag(30)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }

            HStack(spacing: 10) {
                tile(L("Görev", "Tasks"), "\(totals.tasks)", "checkmark.circle.fill", .green)
                tile(L("Çalışma süresi", "Working time"), StatsStore.duration(totals.seconds), "clock.fill", .orange)
                tile(L("Onay / ret", "Approved / denied"), "\(totals.approved) / \(totals.denied)", "hand.raised.fill", .yellow)
                tile(L("Kesilen", "Interrupted"), "\(totals.interrupted)", "stop.circle.fill", .red)
            }

            TokenUsageBox(stats: stats)

            GroupBox(L("Günlük görevler", "Daily tasks")) {
                Chart(days, id: \.date) { d in
                    BarMark(x: .value(L("Gün", "Day"), d.date, unit: .day), y: .value(L("Görev", "Tasks"), d.stats.tasks))
                        .foregroundStyle(Palette.orange.gradient)
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: range == 7 ? 1 : 5)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(L10n.locale), centered: true)
                    }
                }
                .frame(height: 150)
                .padding(.top, 4)
            }

            HStack(alignment: .top, spacing: 12) {
                GroupBox(L("En çok kullanılan araçlar", "Most used tools")) {
                    let tools = stats.topTools(days: range)
                    if tools.isEmpty {
                        Text(L("Henüz veri yok", "No data yet")).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
                    } else {
                        Chart(tools, id: \.0) { t in
                            BarMark(x: .value(L("Kullanım", "Uses"), t.1), y: .value(L("Araç", "Tool"), t.0))
                                .foregroundStyle(Palette.orangeLight.gradient)
                                .annotation(position: .trailing) { Text("\(t.1)").font(.caption2).foregroundStyle(.secondary) }
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { AxisMarks(position: .leading) { _ in AxisValueLabel() } }
                        .frame(height: CGFloat(tools.count) * 24 + 10)
                    }
                }
                GroupBox(L("Projeler", "Projects")) {
                    let projects = totals.projects.sorted { $0.value > $1.value }.prefix(6)
                    VStack(alignment: .leading, spacing: 6) {
                        if projects.isEmpty { Text(L("Henüz veri yok", "No data yet")).foregroundStyle(.secondary) }
                        ForEach(Array(projects), id: \.key) { p in
                            HStack {
                                Text(p.key).lineLimit(1)
                                Spacer()
                                Text("\(p.value)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                    .padding(.top, 2)
                }
            }

            HStack {
                Text(L("Veriler yalnızca bu Mac'te tutulur.", "Data is stored only on this Mac.")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if confirmReset {
                    Text(L("Tüm istatistikler silinsin mi?", "Delete all statistics?")).font(.caption)
                    Button(L("Vazgeç", "Cancel")) { confirmReset = false }
                    Button(L("Sil", "Delete"), role: .destructive) { stats.reset(); confirmReset = false }
                } else {
                    Button(L("Sıfırla…", "Reset…")) { confirmReset = true }
                }
            }
        }
        .padding(20)
        .frame(width: 600)
        .environment(\.locale, L10n.locale)
        .id(appLanguage)
    }

    private func tile(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(color)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }
}
