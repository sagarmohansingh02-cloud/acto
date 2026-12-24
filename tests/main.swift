import Foundation
func check(_ ok: Bool, _ what: String) { print(ok ? "pass" : "FAIL", what); if !ok { exit(1) } }
let lo = 2317.0, hi = 7826.0
var g = Governor(low: lo, high: hi)
check(g.target(.auto, temperature: 35) == lo, "cool Mac runs at minimum, not 0")
for _ in 0..<200 { check1(g.target(.auto, temperature: .random(in: 10...125))) }
func check1(_ v: Double) { if v < lo || v > hi { print("FAIL out of range", v); exit(1) } }
print("pass random heat stays within the fan's range")
g = Governor(low: lo, high: hi)
_ = g.target(.auto, temperature: 45)
check(g.target(.auto, temperature: 80) < 3000, "one short spike barely moves the fans")
check(g.target(.auto, temperature: 95) == hi, "95 °C goes to full speed at once")
check(g.target(.auto, temperature: 40) > 7000, "slows down gently")
var n = 0; while g.target(.auto, temperature: 40) > lo { n += 1; if n > 100 { break } }
check(n < 60, "back to minimum after \(n * 2) s")
var a = Governor(low: lo, high: hi), v = 0.0
for _ in 0..<30 { v = a.target(.auto, temperature: 72.5) }
check(abs(v - (lo + hi) / 2) < 30, "72.5 °C settles at half range: \(Int(v)) RPM")
check(a.target(.frost, temperature: 30) == hi, "full frost runs at maximum")
var m = Governor(low: lo, high: hi)
check(m.target(.speed(4000), temperature: 40) == 4000, "manual sets the exact speed")
check(m.target(.speed(0), temperature: 40) == lo, "manual can never go to 0")
check(m.target(.speed(20000), temperature: 40) == hi, "manual is capped at the fan's maximum")
check(m.target(.speed(3000), temperature: 99) == hi, "manual at 99 °C goes to full speed")
for _ in 0..<20 { v = m.target(.speed(3000), temperature: 60) }
check(v == 3000, "and returns to the chosen speed once cool")
check(FanChoices.parse("auto 4000\nold text") == [.auto, .speed(4000)], "each fan has its own choice")
check(FanChoices.parse("frost frost\n") == [.frost, .frost], "full frost is remembered")
for t in ["hold", "-5", "99999", "4000;rm", ""] { check(FanChoice(t) == .auto, "'\(t)' falls back to automatic") }
