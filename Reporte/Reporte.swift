import DeviceActivity
import SwiftUI

extension DeviceActivityReport.Context {
    static let usoHoy = Self("usoHoy")
}

/// Unica parte que puede leer el tiempo de uso. Lo dibuja, pero la app nunca lo ve.
@main
struct ReporteExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        UsageReport { minutes in UsageText(minutes: minutes) }
    }
}

struct UsageReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .usoHoy
    let content: (Int) -> UsageText

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> Int {
        var total: TimeInterval = 0
        for await device in data {
            for await segment in device.activitySegments {
                for await category in segment.categories {
                    for await app in category.applications {
                        total += app.totalActivityDuration
                    }
                    for await web in category.webDomains {
                        total += web.totalActivityDuration
                    }
                }
            }
        }
        return Int(total / 60)
    }
}

struct UsageText: View {
    let minutes: Int

    var body: some View {
        Text(label)
            .font(.system(size: 44, weight: .bold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }

    private var label: String {
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
