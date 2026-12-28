import Foundation

/// Horario en el que el bloqueo no cuenta, por ejemplo durante el trabajo.
/// Los minutos van de 0 a 1439; si `end <= start`, el horario cruza la medianoche.
struct FreeWindow: Codable, Equatable {
    var enabled = false
    var start = 15 * 60
    var end = 0
    /// Dias de la semana como en Calendar: 1 = domingo ... 7 = sabado.
    var days: Set<Int> = [2, 3, 4, 5, 6]

    var wraps: Bool { end <= start }
    var isUsable: Bool { enabled && start != end && !days.isEmpty }

    private func minuteOfDay(_ date: Date, _ calendar: Calendar) -> (weekday: Int, minute: Int) {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        return (parts.weekday ?? 1, (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    func contains(_ date: Date, calendar: Calendar) -> Bool {
        guard isUsable else { return false }
        let (weekday, minute) = minuteOfDay(date, calendar)
        if !wraps {
            return days.contains(weekday) && minute >= start && minute < end
        }
        let previous = weekday == 1 ? 7 : weekday - 1
        return (days.contains(weekday) && minute >= start) || (days.contains(previous) && minute < end)
    }

    /// Cuando termina el horario libre en curso, o nil si no esta en curso.
    func endDate(after date: Date, calendar: Calendar) -> Date? {
        guard contains(date, calendar: calendar) else { return nil }
        let (_, minute) = minuteOfDay(date, calendar)
        var day = calendar.startOfDay(for: date)
        if wraps && minute >= start, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            day = next
        }
        return calendar.date(byAdding: .minute, value: end, to: day)
    }

    /// Texto compacto para pasarle el horario a la extension.
    var code: String {
        "cfg|\(enabled ? 1 : 0)|\(start)|\(end)|" + days.sorted().map(String.init).joined()
    }

    init() {}

    init?(code: String) {
        let parts = code.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, parts[0] == "cfg",
              let start = Int(parts[2]), let end = Int(parts[3]) else { return nil }
        enabled = parts[1] == "1"
        self.start = start
        self.end = end
        days = Set(parts[4].compactMap { Int(String($0)) })
    }
}
