// The decisions of the helper. FanChoice and the SMC code are in Monitor/SMC/smc.swift, shared with the app.
import Foundation

/// Turns temperatures into a fan speed. No hardware access, so it can be tested on its own.
struct Governor {
    static let warm = 55.0   // at or below: minimum speed
    static let hot = 90.0    // at or above: maximum speed
    static let danger = 98.0 // manual mode gives way to full speed
    static let fall = 0.03   // slow down by at most 3% of the range per tick

    let low: Double
    let high: Double
    private var smooth: Double?
    private var last: Double
    private(set) var rescuing = false

    init(low: Double, high: Double) {
        self.low = low
        self.high = high
        last = low
    }

    mutating func target(_ choice: FanChoice, temperature: Double) -> Double {
        // Short spikes should not rev the fans, but real heat is acted on at once.
        let previous = smooth ?? temperature
        let now = temperature >= Governor.hot ? temperature : previous + (temperature - previous) * 0.3
        smooth = now
        switch choice {
        case .frost:
            last = high
        case .speed(let chosen):
            // The chosen speed is exact, except that a very hot Mac gets full speed until it cools.
            if now >= Governor.danger { rescuing = true } else if now < Governor.hot - 5 { rescuing = false }
            last = rescuing ? high : min(high, max(low, Double(chosen)))
        case .auto:
            let share = min(1, max(0, (now - Governor.warm) / (Governor.hot - Governor.warm)))
            last = max(low + (high - low) * share, last - (high - low) * Governor.fall)
        }
        return last
    }
}

struct Sensors {
    let smc = SMC.shared
    let fans: Int
    let keys: [String]

    init() {
        fans = Int(smc.getValue("FNum") ?? 0)
        // Tp = CPU cores, Tg = GPU.
        keys = smc.getAllKeys().filter { $0.hasPrefix("Tp") || $0.hasPrefix("Tg") }
    }

    var hottest: Double? {
        keys.compactMap { smc.getValue($0) }.filter { $0 > 5 && $0 < 130 }.max()
    }
    func speed(_ fan: Int) -> Double { smc.getValue("F\(fan)Ac") ?? 0 }
    func forced(_ fan: Int) -> Bool { smc.getValue(smc.fanModeKey(fan)) == 1 }
}
