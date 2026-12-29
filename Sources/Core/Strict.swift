import Foundation

struct BlockSpan: Codable, Equatable {
    var start: Date
    var end: Date
}

enum StrictPhase: Equatable {
    case free
    /// Modo limite: las apps estan libres y se cuenta el tiempo de uso.
    case counting
    case blocked
    case waiting(until: Date)
    case ready(until: Date)
    case onBreak(until: Date)
}

/// Bloqueo estricto: para desbloquear o apagarlo hay que esperar 67 minutos.
struct StrictState: Codable, Equatable {
    static let waitSeconds: TimeInterval = 67 * 60
    static let readySeconds: TimeInterval = 10 * 60
    static let breakRange = 1...15

    var blocking = false
    var requestedAt: Date?
    var breakEndsAt: Date?
    var breakMinutes = 10
    var blockedSince: Date?
    var spans: [BlockSpan] = []
    var breaks: [Date] = []
    /// Si es true, las apps se bloquean al llegar al limite diario sumado.
    var limitMode = true
    var limitMinutes = 60
    var limitHitDay: Date?
    /// Desbloqueo de emergencia: sin espera, una vez por dia.
    var emergencyDay: Date?
    var emergencyEndsAt: Date?
    var emergencyMinutes = 10
    static let emergencyRange = 1...20

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blocking = try c.decodeIfPresent(Bool.self, forKey: .blocking) ?? false
        requestedAt = try c.decodeIfPresent(Date.self, forKey: .requestedAt)
        breakEndsAt = try c.decodeIfPresent(Date.self, forKey: .breakEndsAt)
        breakMinutes = try c.decodeIfPresent(Int.self, forKey: .breakMinutes) ?? 10
        blockedSince = try c.decodeIfPresent(Date.self, forKey: .blockedSince)
        spans = try c.decodeIfPresent([BlockSpan].self, forKey: .spans) ?? []
        breaks = try c.decodeIfPresent([Date].self, forKey: .breaks) ?? []
        // Quien ya usaba la version anterior seguia en modo "bloquear siempre".
        limitMode = try c.decodeIfPresent(Bool.self, forKey: .limitMode) ?? false
        limitMinutes = try c.decodeIfPresent(Int.self, forKey: .limitMinutes) ?? 60
        limitHitDay = try c.decodeIfPresent(Date.self, forKey: .limitHitDay)
        emergencyDay = try c.decodeIfPresent(Date.self, forKey: .emergencyDay)
        emergencyEndsAt = try c.decodeIfPresent(Date.self, forKey: .emergencyEndsAt)
        emergencyMinutes = try c.decodeIfPresent(Int.self, forKey: .emergencyMinutes) ?? 10
    }

    var clampedEmergencyMinutes: Int {
        min(max(emergencyMinutes, Self.emergencyRange.lowerBound), Self.emergencyRange.upperBound)
    }

    func emergencyActive(at now: Date) -> Bool {
        emergencyEndsAt.map { now < $0 } ?? false
    }

    func emergencyAvailable(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let day = emergencyDay else { return true }
        return !calendar.isDate(day, inSameDayAs: now)
    }

    @discardableResult
    mutating func startEmergency(now: Date, calendar: Calendar = .current) -> Bool {
        guard emergencyAvailable(at: now, calendar: calendar), !emergencyActive(at: now) else { return false }
        emergencyDay = now
        emergencyEndsAt = now.addingTimeInterval(Double(clampedEmergencyMinutes) * 60)
        return true
    }

    var readyAt: Date? { requestedAt.map { $0.addingTimeInterval(Self.waitSeconds) } }

    var clampedBreakMinutes: Int {
        min(max(breakMinutes, Self.breakRange.lowerBound), Self.breakRange.upperBound)
    }

    func limitHit(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let day = limitHitDay else { return false }
        return calendar.isDate(day, inSameDayAs: now)
    }

    /// Hay algo que desbloquear: en modo limite, solo si ya se llego al limite hoy.
    func canUnlock(at now: Date, calendar: Calendar = .current) -> Bool {
        !limitMode || limitHit(at: now, calendar: calendar)
    }

    func phase(at now: Date, calendar: Calendar = .current) -> StrictPhase {
        guard blocking else { return .free }
        if let end = breakEndsAt, now < end { return .onBreak(until: end) }
        if let ready = readyAt {
            if now < ready { return .waiting(until: ready) }
            let expires = ready.addingTimeInterval(Self.readySeconds)
            if now < expires { return .ready(until: expires) }
        }
        if !canUnlock(at: now, calendar: calendar) { return .counting }
        return .blocked
    }

    func shieldsOn(at now: Date, calendar: Calendar = .current) -> Bool {
        switch phase(at: now, calendar: calendar) {
        case .free, .onBreak, .counting: return false
        case .blocked: return true
        case .waiting, .ready: return canUnlock(at: now, calendar: calendar)
        }
    }

    @discardableResult
    mutating func turnOn(now: Date) -> Bool {
        guard !blocking else { return false }
        blocking = true
        requestedAt = nil
        breakEndsAt = nil
        limitHitDay = nil
        blockedSince = limitMode ? nil : now
        return true
    }

    /// La extension bloqueo las apps al llegar al limite.
    @discardableResult
    mutating func markLimitHit(now: Date, calendar: Calendar = .current) -> Bool {
        guard blocking, limitMode, !limitHit(at: now, calendar: calendar) else { return false }
        limitHitDay = now
        if breakEndsAt == nil, blockedSince == nil { blockedSince = now }
        return true
    }

    @discardableResult
    mutating func requestBreak(now: Date, calendar: Calendar = .current) -> Bool {
        let current = phase(at: now, calendar: calendar)
        guard current == .blocked || current == .counting else { return false }
        requestedAt = now
        return true
    }

    mutating func cancelRequest() {
        requestedAt = nil
    }

    @discardableResult
    mutating func startBreak(now: Date, calendar: Calendar = .current) -> Bool {
        guard case .ready = phase(at: now, calendar: calendar), canUnlock(at: now, calendar: calendar) else {
            return false
        }
        requestedAt = nil
        breakEndsAt = now.addingTimeInterval(Double(clampedBreakMinutes) * 60)
        closeSpan(at: now)
        breaks.append(now)
        return true
    }

    @discardableResult
    mutating func endBreakNow(now: Date, calendar: Calendar = .current) -> Bool {
        guard case .onBreak = phase(at: now, calendar: calendar) else { return false }
        breakEndsAt = nil
        if canUnlock(at: now, calendar: calendar) { blockedSince = now }
        return true
    }

    @discardableResult
    mutating func turnOff(now: Date, calendar: Calendar = .current) -> Bool {
        guard case .ready = phase(at: now, calendar: calendar) else { return false }
        closeSpan(at: now)
        blocking = false
        requestedAt = nil
        return true
    }

    /// Aplica lo que vencio mientras la app estaba cerrada.
    @discardableResult
    mutating func normalize(now: Date, calendar: Calendar = .current) -> Bool {
        var changed = false
        if let end = breakEndsAt, now >= end {
            breakEndsAt = nil
            if canUnlock(at: end, calendar: calendar) { blockedSince = end }
            changed = true
        }
        if let ready = readyAt, now >= ready.addingTimeInterval(Self.readySeconds) {
            requestedAt = nil
            changed = true
        }
        // Con un dia nuevo se reinicia el limite y deja de contar como bloqueado.
        if limitMode, limitHitDay != nil, !limitHit(at: now, calendar: calendar) {
            limitHitDay = nil
            if let start = blockedSince {
                let midnight = calendar.startOfDay(for: now)
                if midnight > start { spans.append(BlockSpan(start: start, end: midnight)) }
                blockedSince = nil
            }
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
