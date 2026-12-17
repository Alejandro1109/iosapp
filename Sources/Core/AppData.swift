import Foundation

struct FocusSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var seconds: Int
}

struct UsageEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var name: String
    var minutes: Int
}

struct ActiveSession: Codable, Equatable {
    var start: Date
    var end: Date

    func remaining(at now: Date) -> TimeInterval {
        max(0, end.timeIntervalSince(now))
    }

    func progress(at now: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }
}

struct DayTotal: Identifiable, Equatable {
    var day: Date
    var focusMinutes: Int
    var usageMinutes: Int
    var id: Date { day }
}

/// Todo el estado que se guarda, con su logica. No depende de la interfaz.
struct AppData: Codable, Equatable {
    var sessions: [FocusSession] = []
    var usage: [UsageEntry] = []
    var active: ActiveSession?
    var focusGoalMinutes = 60
    var usageLimitMinutes = 120

    mutating func start(minutes: Int, now: Date) {
        active = ActiveSession(start: now, end: now.addingTimeInterval(Double(minutes) * 60))
    }

    /// Cierra la sesion si ya llego a su hora, aunque la app estuviera cerrada.
    mutating func finishIfDue(now: Date) -> Bool {
        guard let current = active, now >= current.end else { return false }
        record(current, until: current.end)
        return true
    }

    /// Termina antes de tiempo. Cuenta lo avanzado si fue al menos un minuto.
    mutating func stop(now: Date) {
        guard let current = active else { return }
        record(current, until: min(now, current.end))
    }

    private mutating func record(_ session: ActiveSession, until end: Date) {
        let seconds = Int(end.timeIntervalSince(session.start))
        if seconds >= 60 {
            sessions.append(FocusSession(start: session.start, seconds: seconds))
        }
        active = nil
    }

    func focusMinutes(on day: Date, calendar: Calendar) -> Int {
        sessions
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
            .reduce(0) { $0 + $1.seconds } / 60
    }

    func usageMinutes(on day: Date, calendar: Calendar) -> Int {
        usage
            .filter { calendar.isDate($0.date, inSameDayAs: day) }
            .reduce(0) { $0 + $1.minutes }
    }

    /// Dias seguidos cumpliendo la meta. Si hoy aun no se cumple, la racha no se pierde.
    func streak(today: Date, calendar: Calendar) -> Int {
        var day = calendar.startOfDay(for: today)
        var count = 0
        if focusMinutes(on: day, calendar: calendar) >= focusGoalMinutes {
            count = 1
        }
        while let previous = calendar.date(byAdding: .day, value: -1, to: day),
              focusMinutes(on: previous, calendar: calendar) >= focusGoalMinutes {
            count += 1
            day = previous
        }
        return count
    }

    func lastDays(_ count: Int, today: Date, calendar: Calendar) -> [DayTotal] {
        let start = calendar.startOfDay(for: today)
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            return DayTotal(
                day: day,
                focusMinutes: focusMinutes(on: day, calendar: calendar),
                usageMinutes: usageMinutes(on: day, calendar: calendar)
            )
        }
    }
}
