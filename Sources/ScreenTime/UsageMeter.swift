#if SCREENTIME && MONITOR
import DeviceActivity
import FamilyControls
import SwiftUI

extension DeviceActivityReport.Context {
    static let usoHoy = Self("usoHoy")
}

/// Muestra cuanto llevas usado hoy. El numero lo dibuja la extension de reporte.
struct UsageMeter: View {
    @EnvironmentObject private var blocker: Blocker

    var body: some View {
        let intervals = todayIntervals(now: Date())
        VStack(spacing: 6) {
            Text("Usado hoy")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            if intervals.isEmpty {
                Text("0 min")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
            } else {
                HStack(spacing: 4) {
                    ForEach(Array(intervals.enumerated()), id: \.offset) { index, interval in
                        if index > 0 {
                            Text("+").font(.title2.bold()).foregroundStyle(.secondary)
                        }
                        DeviceActivityReport(.usoHoy, filter: filter(interval))
                            .frame(height: 56)
                    }
                }
            }
            Text("de \(duration(blocker.state.limitMinutes))")
                .font(.headline)
                .foregroundStyle(.secondary)
            if blocker.window.isUsable {
                Text("No cuenta el tiempo de tu horario libre.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    private func filter(_ interval: DateInterval) -> DeviceActivityFilter {
        let selection = blocker.selection
        return DeviceActivityFilter(
            segment: .daily(during: interval),
            users: .all,
            devices: .init([.iPhone]),
            applications: selection.applicationTokens,
            categories: selection.categoryTokens,
            webDomains: selection.webDomainTokens
        )
    }

    /// Los tramos de hoy que cuentan para el limite, hasta ahora.
    private func todayIntervals(now: Date) -> [DateInterval] {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: now)
        let day = calendar.startOfDay(for: now)
        return blocker.window.countingSegments(weekday: weekday).compactMap { segment in
            guard let start = calendar.date(byAdding: .minute, value: segment.lowerBound, to: day),
                  let end = calendar.date(byAdding: .minute, value: segment.upperBound, to: day),
                  start < now else { return nil }
            return DateInterval(start: start, end: min(end, now))
        }
    }

    private func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
#endif
