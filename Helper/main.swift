// Fan Hold helper. Runs as root from launchd, starts at boot, needs no app open.
// If it stops, the Mac sleeps, or the sensors cannot be read, the fans go back to macOS.
import Foundation
import IOKit.pwr_mgt

setvbuf(stdout, nil, _IOLBF, 0)
let sensors = Sensors()
let smc = sensors.smc

func say(_ text: String) { print("\(ISO8601DateFormatter().string(from: Date())) \(text)") }

guard sensors.fans > 0, !sensors.keys.isEmpty else {
    say("no fans or no temperature sensors found")
    exit(1)
}

if CommandLine.arguments.contains("--status") {
    print("hottest \(sensors.hottest.map { String(format: "%.1f", $0) } ?? "?") °C, \(sensors.keys.count) sensors")
    for i in 0..<sensors.fans {
        print("fan \(i): \(Int(sensors.speed(i))) RPM, range \(Int(smc.getValue("F\(i)Mn") ?? 0))-\(Int(smc.getValue("F\(i)Mx") ?? 0)), \(sensors.forced(i) ? "held" : "macOS"), set to \(FanChoices.get(i).word)")
    }
    exit(0)
}
guard getuid() == 0 else { say("must run as root (or use --status)"); exit(1) }

var governors: [Governor] = []
for i in 0..<sensors.fans {
    guard let low = smc.getValue("F\(i)Mn"), let high = smc.getValue("F\(i)Mx"), low > 0, high > low else {
        say("fan \(i) reports no usable speed range")
        exit(1)
    }
    governors.append(Governor(low: low, high: high))
}

var holding = false
var asleep = false
var blind = 0                                              // ticks without a temperature
var stuck = Array(repeating: 0, count: sensors.fans)       // ticks a held fan has stood still
var last: [FanChoice] = []

func release(_ why: String) {
    guard holding else { return }
    for i in 0..<sensors.fans { smc.setFanMode(i, mode: .automatic) }
    holding = false
    say("fans given back to macOS: \(why)")
}

func tick() {
    guard !asleep else { return }
    let choices = (0..<sensors.fans).map { FanChoices.get($0) }
    if choices != last { say("set to " + choices.map { $0.word }.joined(separator: " ")); last = choices }

    guard let heat = sensors.hottest else {
        blind += 1
        if blind >= 3 { release("no temperature reading") }
        return
    }
    blind = 0

    for i in 0..<sensors.fans {
        let want = governors[i].target(choices[i], temperature: heat).rounded()
        if holding && !sensors.forced(i) { say("fan \(i) was released by something else, holding it again") }
        if holding && sensors.speed(i) < 200 { stuck[i] += 1 } else { stuck[i] = 0 }
        if stuck[i] >= 8 {
            say("fan \(i) is standing still, restarting it")
            smc.setFanMode(i, mode: .automatic)
            stuck[i] = 0
        }
        let set = smc.getValue("F\(i)Tg") ?? 0
        // Leave the hardware alone unless the change is worth hearing.
        let exact = choices[i] != .auto || want == governors[i].low
        if !sensors.forced(i) || abs(set - want) >= (exact ? 1 : 50) {
            smc.setFanSpeed(i, speed: Int(want))
        }
    }
    if !holding { holding = true; say("holding \(sensors.fans) fans") }
}

// launchd sends SIGTERM on shutdown and uninstall.
var signals: [DispatchSourceSignal] = []
for number in [SIGTERM, SIGINT] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { release("helper stopping"); exit(0) }
    source.resume()
    signals.append(source)
}

// iokit_common_msg(x) macros are not visible to Swift.
let canSleep: UInt32 = 0xe0000270, willSleep: UInt32 = 0xe0000280, hasWoken: UInt32 = 0xe0000300
var powerPort: io_connect_t = 0
var notifyPort: IONotificationPortRef?
var notifier: io_object_t = 0
powerPort = IORegisterForSystemPower(nil, &notifyPort, { _, _, message, argument in
    switch message {
    case canSleep:
        IOAllowPowerChange(powerPort, Int(bitPattern: argument))
    case willSleep:
        asleep = true
        release("going to sleep")
        IOAllowPowerChange(powerPort, Int(bitPattern: argument))
    case hasWoken:
        asleep = false
        say("awake")
    default: break
    }
}, &notifier)
if let notifyPort { IONotificationPortSetDispatchQueue(notifyPort, .main) }

let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(300))
timer.setEventHandler { autoreleasepool { tick() } }
timer.resume()

// A change made in the app is applied at once instead of on the next tick.
let modeFile = open(FanChoices.path, O_EVTONLY)
let watcher = modeFile < 0 ? nil : DispatchSource.makeFileSystemObjectSource(
    fileDescriptor: modeFile, eventMask: .write, queue: .main)
watcher?.setEventHandler { if (0..<sensors.fans).map({ FanChoices.get($0) }) != last { tick() } }
watcher?.resume()
say("started")
dispatchMain()
