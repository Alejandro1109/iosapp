import Foundation

struct BlockSpan: Codable, Equatable {
    var start: Date
    var end: Date
}

enum StrictPhase: Equatable {
    case free
    case blocked
    case waiting(until: Date)
    case ready(until: Date)
    case onBreak(until: Date)
}

/// Bloqueo estricto: para descansar o apagarlo hay que esperar 67 minutos.
struct StrictState: Codable, Equatable {
    static let waitSeconds: TimeInterval = 67 * 60
    static let readySeconds: TimeInterval = 10 * 60
    static let breakOptions = [5, 10, 15, 30]

    var blocking = false
    var requestedAt: Date?
    var breakEndsAt: Date?
    var breakMinutes = 10
    var blockedSince: Date?
    var spans: [BlockSpan] = []
    var breaks: [Date] = []

    var readyAt: Date? { requestedAt.map { $0.addingTimeInterval(Self.waitSeconds) } }

    func phase(at now: Date) -> StrictPhase {
        guard blocking else { return .free }
        if let end = breakEndsAt, now < end { return .onBreak(until: end) }
        if let ready = readyAt {
            if now < ready { return .waiting(until: ready) }
            let expires = ready.addingTimeInterval(Self.readySeconds)
            if now < expires { return .ready(until: expires) }
        }
        return .blocked
    }

    func shieldsOn(at now: Date) -> Bool {
        switch phase(at: now) {
        case .free, .onBreak: return false
        default: return true
        }
    }

    @discardableResult
    mutating func turnOn(now: Date) -> Bool {
        guard !blocking else { return false }
        blocking = true
        requestedAt = nil
        breakEndsAt = nil
        blockedSince = now
        return true
    }

    @discardableResult
    mutating func requestBreak(now: Date) -> Bool {
        guard phase(at: now) == .blocked else { return false }
        requestedAt = now
        return true
    }

    mutating func cancelRequest() {
        requestedAt = nil
    }

    @discardableResult
    mutating func startBreak(now: Date) -> Bool {
        guard case .ready = phase(at: now) else { return false }
        requestedAt = nil
        breakEndsAt = now.addingTimeInterval(Double(breakMinutes) * 60)
        closeSpan(at: now)
        breaks.append(now)
        return true
    }

    @discardableResult
    mutating func endBreakNow(now: Date) -> Bool {
        guard case .onBreak = phase(at: now) else { return false }
        breakEndsAt = nil
        blockedSince = now
        return true
    }

    @discardableResult
    mutating func turnOff(now: Date) -> Bool {
        guard case .ready = phase(at: now) else { return false }
        closeSpan(at: now)
        blocking = false
        requestedAt = nil
        return true
    }

    /// Aplica lo que vencio mientras la app estaba cerrada.
    @discardableResult
    mutating func normalize(now: Date) -> Bool {
        var changed = false
        if let end = breakEndsAt, now >= end {
            breakEndsAt = nil
            blockedSince = end
            changed = true
        }
        if let ready = readyAt, now >= ready.addingTimeInterval(Self.readySeconds) {
            requestedAt = nil
            changed = true
        }
        return changed
    }

    private mutating func closeSpan(at now: Date) {
        if let start = blockedSince, now > start {
            spans.append(BlockSpan(start: start, end: now))
        }
        blockedSince = nil
    }

    func blockedSeconds(on day: Date, now: Date, calendar: Calendar) -> TimeInterval {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return 0 }
        var all = spans
        if let start = blockedSince { all.append(BlockSpan(start: start, end: now)) }
        return all.reduce(0) { total, span in
            let start = max(span.start, interval.start)
            let end = min(span.end, interval.end, now)
            return total + max(0, end.timeIntervalSince(start))
        }
    }

    func breakCount(on day: Date, calendar: Calendar) -> Int {
        breaks.filter { calendar.isDate($0, inSameDayAs: day) }.count
    }
}
