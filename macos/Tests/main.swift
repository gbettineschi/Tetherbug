import Foundation

var failures = 0
var count = 0
var suites: [String] = []
let now = Date(timeIntervalSince1970: 1_800_000_000)

func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if !condition() { failures += 1; print("FAIL line \(line): \(message)") }
}

func test(_ name: String, _ body: () -> Void) {
    count += 1
    let before = failures
    body()
    print("\(failures == before ? "PASS" : "FAIL") \(name)")
}

func environment(automatic: Bool = true) -> (HotspotControl, UserDefaults) {
    let suite = "ie.xav.tetherbug.tests.\(UUID().uuidString)"
    suites.append(suite)
    let defaults = UserDefaults(suiteName: suite)!
    defaults.set(automatic, forKey: "onNoWifi")
    return (HotspotControl(defaults: defaults), defaults)
}

func phoneState(_ hotspot: PhoneStatus.Hotspot = .off, controllable: Bool = true) -> AgentState {
    let value: UInt8 = [.off: 0, .starting: 1, .on: 2, .failed: 3][hotspot]!
    var state = AgentState()
    state.connected = true
    state.bluetooth = "on"
    state.phone = "Test S23"
    state.wifiOffline = true
    state.status = PhoneStatus(Data([3, value, 83, 4, controllable ? 1 : 0, 0, 0] + Array("Test hotspot".utf8)))!
    return state
}

test("manual mode toggles On and Off without creating a pause") {
    let (control, _) = environment(automatic: false)
    expect(control.toggle(phoneState(.off), now: now) == true, "Off → On")
    control.writeCompleted(error: nil)
    control.refresh(phoneState(.on), now: now, receivedStatus: true)
    expect(control.toggle(phoneState(.on), now: now) == false, "On → Off")
    expect(control.pausedUntil == nil, "manual mode has no pause")
}

test("automatic Off pauses for 300 seconds and survives control recreation") {
    let (control, defaults) = environment()
    expect(control.toggle(phoneState(.on), now: now) == false, "request Off")
    expect(control.pausedUntil == now.addingTimeInterval(300), "5-minute expiry")
    let restarted = HotspotControl(defaults: defaults)
    expect(!restarted.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(299)), "no activation before expiry")
    expect(restarted.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(300)), "activation at expiry")
}

test("expired pause does not enable hotspot on working Wi-Fi") {
    let (control, defaults) = environment()
    _ = control.toggle(phoneState(.on), now: now)
    let restarted = HotspotControl(defaults: defaults)
    var connectedWiFi = phoneState(.off)
    connectedWiFi.wifiOffline = false
    expect(!restarted.shouldAutomaticallyEnable(connectedWiFi, phoneReady: true, now: now.addingTimeInterval(901)), "working Wi-Fi wins")
    restarted.refresh(connectedWiFi, now: now.addingTimeInterval(901))
    expect(restarted.pausedUntil == nil, "expired deadline cleaned up")
}

test("manual On during a pause cancels it") {
    let (control, _) = environment()
    _ = control.toggle(phoneState(.on), now: now)
    control.writeCompleted(error: nil)
    control.refresh(phoneState(.off), now: now, receivedStatus: true)
    expect(control.toggle(phoneState(.off), now: now.addingTimeInterval(10)) == true, "manual On bypasses pause")
    expect(control.pausedUntil == nil, "manual On resumes automatic mode")
}

test("changing automatic mode clears an old pause") {
    let (control, _) = environment()
    _ = control.toggle(phoneState(.on), now: now)
    control.automatic = false
    expect(control.pausedUntil == nil, "disabling clears pause")
    expect(!control.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(901)), "disabled stays disabled")
    control.automatic = true
    control.writeCompleted(error: nil)
    control.refresh(phoneState(.off), now: now, receivedStatus: true)
    expect(control.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now), "enabling resumes")
}

test("settings-window changes clear pause and are reflected by the policy") {
    let (control, defaults) = environment()
    _ = control.toggle(phoneState(.on), now: now)
    defaults.set(false, forKey: "onNoWifi")
    control.refresh(phoneState(.off), now: now, receivedStatus: true)
    expect(!control.automatic, "external Auto setting is read")
    expect(control.pausedUntil == nil, "external change clears pause")
}

test("unknown, disconnected, Shizuku-unavailable and starting states reject toggles") {
    let (control, _) = environment()
    var disconnected = phoneState(.off)
    disconnected.connected = false
    for state in [AgentState(), disconnected, phoneState(.off, controllable: false), phoneState(.starting)] {
        expect(control.toggle(state, now: now) == nil, "unavailable command rejected")
        expect(!control.shouldAutomaticallyEnable(state, phoneReady: true, now: now), "Auto also waits for readiness")
    }
    expect(control.pausedUntil == nil, "rejected action cannot create a pause")
}

test("pending request blocks repeated clicks and automatic requests until phone confirms") {
    let (control, _) = environment()
    expect(control.toggle(phoneState(.off), now: now) == true, "first command accepted")
    expect(control.isPending, "await actual state")
    expect(control.toggle(phoneState(.off), now: now.addingTimeInterval(1)) == nil, "double click ignored")
    expect(!control.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(1)), "no competing Auto request")
    control.writeCompleted(error: nil)
    control.refresh(phoneState(.starting), now: now.addingTimeInterval(2), receivedStatus: true)
    expect(control.isPending, "starting is not success")
    control.refresh(phoneState(.on), now: now.addingTimeInterval(3), receivedStatus: true)
    expect(!control.isPending && control.error == nil, "actual On confirms success")
}

test("a request times out after 15 seconds without claiming success") {
    let (control, _) = environment()
    _ = control.toggle(phoneState(.off), now: now)
    control.writeCompleted(error: nil)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(14))
    expect(control.isPending, "still awaiting confirmation")
    control.refresh(phoneState(.off), now: now.addingTimeInterval(15))
    expect(!control.isPending && control.error != nil, "timeout exposes failure")
}

test("BLE error releases pending state and preserves the automatic pause") {
    let (control, _) = environment()
    _ = control.toggle(phoneState(.on), now: now)
    control.writeCompleted(error: "Bluetooth write failed")
    expect(!control.isPending && control.error == "Bluetooth write failed", "write failure visible")
    expect(!control.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(20)), "failed Off still honors user's pause")
}

test("disconnect and Shizuku loss fail an in-flight request") {
    for loseShizuku in [false, true] {
        let (control, _) = environment()
        _ = control.toggle(phoneState(.off), now: now)
        control.writeCompleted(error: nil)
        var state = phoneState(.off, controllable: !loseShizuku)
        state.connected = loseShizuku
        control.refresh(state, now: now.addingTimeInterval(1), receivedStatus: true)
        expect(!control.isPending && control.error != nil, "unavailable request ends with failure")
    }
}

test("a reported failure ends the request and allows an explicit retry") {
    let (control, _) = environment()
    _ = control.toggle(phoneState(.off), now: now)
    control.writeCompleted(error: nil)
    control.refresh(phoneState(.failed), now: now.addingTimeInterval(1), receivedStatus: true)
    expect(!control.isPending && control.error != nil, "reported failure")
    expect(control.toggle(phoneState(.failed), now: now.addingTimeInterval(2)) == true, "explicit retry")
    control.refresh(phoneState(.failed), now: now.addingTimeInterval(3))
    expect(control.isPending, "old failed snapshot must not fail a retry")
}

test("explicit resume cancels a persisted pause") {
    let (control, defaults) = environment()
    _ = control.toggle(phoneState(.on), now: now)
    let restarted = HotspotControl(defaults: defaults)
    restarted.resume()
    expect(restarted.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now), "resume permits automatic activation")
}

test("idempotent CLI requests do not time out when the phone already reports the target state") {
    for on in [false, true] {
        let (control, _) = environment(automatic: false)
        let state = phoneState(on ? .on : .off)
        expect(control.beginRequest(on, state: state, now: now), "idempotent request accepted")
        expect(!control.writePending, "idempotent CLI request emits no transport write")
        control.refresh(state, now: now.addingTimeInterval(15))
        expect(!control.isPending && control.error == nil, "already-at-target is not a failed change")
    }
}

test("a phone report cannot allow a newer command before the prior Bluetooth write completes") {
    let (control, _) = environment(automatic: false)
    _ = control.toggle(phoneState(.off), now: now)
    control.refresh(phoneState(.on), now: now.addingTimeInterval(1), receivedStatus: true)
    expect(control.toggle(phoneState(.on), now: now.addingTimeInterval(2)) == nil,
           "no newer Off write while the earlier On callback is unresolved")
}

test("a delayed write error finishes only its own request before a newer one is accepted") {
    let (control, _) = environment(automatic: false)
    _ = control.toggle(phoneState(.off), now: now)
    control.refresh(phoneState(.on), now: now.addingTimeInterval(1), receivedStatus: true)
    control.writeCompleted(error: "Late On error")
    expect(control.error == "Late On error" && !control.isPending, "old callback ends the old operation")
    expect(control.toggle(phoneState(.on), now: now.addingTimeInterval(2)) == false, "new Off starts after callback")
    control.writeCompleted(error: nil)
    expect(control.isPending && control.error == nil, "new request still awaits its own phone report")
    control.refresh(phoneState(.off), now: now.addingTimeInterval(3), receivedStatus: true)
    expect(!control.isPending && control.error == nil, "new Off confirms normally")
}

test("an unresolved transport timeout requires reconnect before another write") {
    let (control, _) = environment(automatic: false)
    _ = control.toggle(phoneState(.off), now: now)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(15))
    expect(control.needsReconnect && control.error != nil, "missing write callback requests connection reset")
    expect(control.toggle(phoneState(.off), now: now.addingTimeInterval(16)) == nil, "no overlapping retry")
    var disconnected = phoneState(.off)
    disconnected.connected = false
    control.refresh(disconnected, now: now.addingTimeInterval(17))
    expect(!control.writePending && !control.needsReconnect, "disconnect resets transport ownership")
    expect(control.toggle(phoneState(.off), now: now.addingTimeInterval(18)) == true, "fresh connection permits a new request")
}

test("phone-side hotspot shutdown pauses automatic activation for 5 minutes") {
    let (control, defaults) = environment()
    control.refresh(phoneState(.on), now: now, receivedStatus: true)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(10), receivedStatus: true)
    expect(control.pausedUntil == now.addingTimeInterval(310), "phone Off starts a new 300-second cooldown")
    let restarted = HotspotControl(defaults: defaults)
    expect(!restarted.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(309)), "restart cannot bypass the cooldown")
    expect(restarted.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(310)), "automatic activation resumes at the deadline")
}

test("repeated Off reports do not continually postpone the cooldown") {
    let (control, _) = environment()
    control.refresh(phoneState(.on), now: now, receivedStatus: true)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(10), receivedStatus: true)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(100), receivedStatus: true)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(309))
    expect(control.pausedUntil == now.addingTimeInterval(310), "only the transition into Off starts the pause")
    expect(control.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(310)), "periodic snapshots cannot postpone reactivation")
}

test("a phone Off report after Bluetooth recovery does not create a cooldown") {
    let (control, _) = environment()
    control.refresh(phoneState(.on), now: now, receivedStatus: true)
    var disconnected = AgentState()
    disconnected.bluetooth = "on"
    control.refresh(disconnected, now: now.addingTimeInterval(5))
    expect(control.pausedUntil == nil, "Bluetooth loss by itself is not hotspot loss")
    control.refresh(phoneState(.off), now: now.addingTimeInterval(10), receivedStatus: true)
    expect(control.pausedUntil == nil, "a state first discovered after reconnection is not a nearby shutdown event")
    expect(control.shouldAutomaticallyEnable(phoneState(.off), phoneReady: true, now: now.addingTimeInterval(11)), "moving away and returning retains normal automatic activation")
}

test("first Off report and manual-mode shutdown do not create a cooldown") {
    let (control, _) = environment()
    control.refresh(phoneState(.off), now: now, receivedStatus: true)
    expect(control.pausedUntil == nil, "launching with the hotspot off retains normal Auto behavior")
    let (manual, _) = environment(automatic: false)
    manual.refresh(phoneState(.on), now: now, receivedStatus: true)
    manual.refresh(phoneState(.off), now: now.addingTimeInterval(1), receivedStatus: true)
    expect(manual.pausedUntil == nil, "manual mode is unchanged")
}

test("manual On cancels a phone-side shutdown cooldown") {
    let (control, _) = environment()
    control.refresh(phoneState(.on), now: now, receivedStatus: true)
    control.refresh(phoneState(.off), now: now.addingTimeInterval(1), receivedStatus: true)
    expect(control.toggle(phoneState(.off), now: now.addingTimeInterval(2)) == true, "explicit On is available during cooldown")
    expect(control.pausedUntil == nil, "explicit On clears the persisted pause")
}

test("menu Automatic Mode turns off without a deadline and stays off until explicitly resumed") {
    let (control, defaults) = environment()
    control.setAutomaticActive(false)
    expect(!control.automatic && control.pausedUntil == nil, "menu Off disables automatic mode without expiry")
    let restarted = HotspotControl(defaults: defaults)
    expect(!restarted.shouldAutomaticallyEnable(phoneState(), phoneReady: true, now: now.addingTimeInterval(86400 * 365)), "restart or elapsed time cannot resume disabled mode")
    expect(restarted.toggle(phoneState(.off), now: now) == true && !restarted.automatic, "manual hotspot On does not re-enable disabled automatic mode")
    restarted.writeCompleted(error: nil)
    restarted.refresh(phoneState(.on), now: now, receivedStatus: true)
    restarted.setAutomaticActive(true)
    expect(restarted.pausedUntil == nil && restarted.shouldAutomaticallyEnable(phoneState(), phoneReady: true, now: now), "clicking Auto resumes")
}

test("selected durations replace rather than accumulate deadlines") {
    let (control, _) = environment()
    for (duration, seconds): (AutomaticPauseDuration, TimeInterval) in [(.minutes15, 900), (.minutes30, 1800), (.hour1, 3600), (.hours2, 7200), (.hours3, 10800)] {
        control.pauseAutomatic(for: duration, now: now)
        expect(control.pausedUntil == now.addingTimeInterval(seconds), "exact selected duration")
    }
    control.pauseAutomatic(for: .minutes15, now: now)
    control.pauseAutomatic(for: .hour1, now: now.addingTimeInterval(10))
    expect(control.pausedUntil == now.addingTimeInterval(3610), "one hour replaces the remaining fifteen minutes")
}

test("Indefinitely replaces a timed suspension with disabled automatic mode") {
    guard let indefinite = AutomaticPauseDuration(rawValue: "indefinitely") else {
        expect(false, "Indefinitely is an available duration"); return
    }
    let (control, defaults) = environment()
    control.pauseAutomatic(for: .hour1, now: now)
    control.pauseAutomatic(for: indefinite, now: now.addingTimeInterval(10))
    expect(!control.automatic && control.pausedUntil == nil, "Indefinitely disables without an until label")
    let restarted = HotspotControl(defaults: defaults)
    expect(!restarted.shouldAutomaticallyEnable(phoneState(), phoneReady: true, now: now.addingTimeInterval(86400 * 365)), "Indefinitely persists across restart and never expires")
    restarted.pauseAutomatic(for: .minutes15, now: now)
    expect(restarted.automatic && restarted.pausedUntil == now.addingTimeInterval(900), "a timed choice replaces disabled mode")
    restarted.pauseAutomatic(for: indefinite, now: now)
    restarted.setAutomaticActive(true)
    expect(restarted.automatic && restarted.pausedUntil == nil, "plain Auto click resumes after Indefinitely")
}

test("Today ends at the next local midnight including daylight-saving changes") {
    let (control, _) = environment()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
    for day in [DateComponents(year: 2027, month: 3, day: 28, hour: 0, minute: 30), DateComponents(year: 2027, month: 10, day: 31, hour: 0, minute: 30)] {
        let start = calendar.date(from: day)!
        control.pauseAutomatic(for: .today, now: start, calendar: calendar)
        let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start))!
        expect(control.pausedUntil == next, "Today follows the calendar rather than adding 24 hours")
    }
}

test("upgrading an earlier trial preserves its indefinite suspension as disabled automatic mode") {
    let (_, defaults) = environment()
    defaults.set(true, forKey: "automaticPausedIndefinitely")
    defaults.set(now.addingTimeInterval(900), forKey: "automaticPausedUntil")
    let upgraded = HotspotControl(defaults: defaults)
    expect(!upgraded.automatic && upgraded.pausedUntil == nil, "legacy indefinite state becomes Off with no deadline")
    expect(defaults.object(forKey: "automaticPausedIndefinitely") == nil, "obsolete trial preference is removed")
    expect(!HotspotControl(defaults: defaults).shouldAutomaticallyEnable(phoneState(), phoneReady: true, now: now.addingTimeInterval(86400)), "migration remains Off after another restart")
}

test("menu can resume or choose a duration even after automatic mode was disabled in Settings") {
    for duration in [AutomaticPauseDuration.hour1, .minutes15] {
        let (control, _) = environment(automatic: false)
        control.pauseAutomatic(for: duration, now: now)
        expect(control.automatic, "duration selection schedules automatic activation even from Settings Off")
        expect(control.pausedUntil == now.addingTimeInterval(duration == .hour1 ? 3600 : 900), "selected deadline is applied")
        control.automatic = false
        control.setAutomaticActive(true)
        expect(control.automatic && control.pausedUntil == nil,
               "menu resume enables automatic mode and clears suspension")
    }
}

test("automatic shutdown cooldowns never shorten an explicit suspension") {
    for duration in [AutomaticPauseDuration.hour1, .hours3] {
        let (control, _) = environment()
        control.pauseAutomatic(for: duration, now: now)
        let expiry = control.pausedUntil
        _ = control.toggle(phoneState(.on), now: now.addingTimeInterval(10))
        control.refresh(phoneState(.on), now: now.addingTimeInterval(11), receivedStatus: true)
        control.refresh(phoneState(.off), now: now.addingTimeInterval(12), receivedStatus: true)
        expect(control.pausedUntil == expiry, "automatic five-minute pause preserves a longer choice")
    }
}

runMenuBarTests()
runBluetoothRecoveryTests()
runPowerActivityTests()
runPreferredWifiPresenceTests()
runWifiAccessTests()
runWifiPreferenceTests()
runWifiJoinProbePolicyTests()
for suite in suites { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
print("\(count) tests, \(failures) failures")
exit(failures == 0 ? 0 : 1)
