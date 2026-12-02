import AppKit
import CoreLocation
import CoreWLAN
import Foundation

/// Explicit, one-shot hardware experiment. Never called by the agent or menu.
/// It changes no profile, trust setting or phone state. Only scoped credentials are used.
enum WifiJoinProbe {
    static func run(_ arguments: [String]) -> Never {
        guard arguments.count == 3, ["inspect", "home", "hotspot", "restore-home", "restore-hotspot"].contains(arguments[0]) else { exit(64) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let probe = Runner(mode: arguments[0], home: arguments[1], credential: arguments[2])
        withExtendedLifetime(probe) {
            probe.start()
            app.run()
        }
        exit(70)
    }

    private final class Runner {
        let mode: String
        let home: String
        let credential: URL
        var operationLock: AgentLock?
        let began = ProcessInfo.processInfo.systemUptime
        let activity = PowerActivity(capabilities: SystemPowerMonitor.capabilities)
        let location = CLLocationManager()
        var monitor: SystemPowerMonitor?

        init(mode: String, home: String, credential: String) { self.mode = mode; self.home = home; self.credential = URL(fileURLWithPath: credential) }

        func emit(_ stage: String, _ details: [String: Any] = [:]) {
            var value = details
            value["stage"] = stage
            value["elapsed"] = ProcessInfo.processInfo.systemUptime - began
            value["mode"] = mode
            if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
                print(String(decoding: data, as: UTF8.self)); fflush(stdout)
            }
        }

        func stop(_ stage: String, _ details: [String: Any] = [:], code: Int32 = 1) -> Never {
            emit(stage, details)
            monitor?.stop()
            exit(code)
        }

        func start() {
            operationLock = AgentLock(path: credential.deletingLastPathComponent().appendingPathComponent("operation.lock").path)
            guard operationLock != nil else { stop("another-diagnostic-is-running") }
            monitor = SystemPowerMonitor { [weak self] event in self?.activity.update(event) }
            guard monitor?.start() == true else { stop("power-monitor-unavailable") }
            activity.update(.startup)
            waitForAuthorization()
        }

        func waitForAuthorization() {
            guard activity.active else { stop("not-full-wake") }
            if location.authorizationStatus == .notDetermined,
               ProcessInfo.processInfo.systemUptime - began < 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.waitForAuthorization() }
                return
            }
            guard location.authorizationStatus == .authorizedAlways else {
                stop("location-not-authorized", ["authorization": Int(location.authorizationStatus.rawValue)])
            }
            prepare()
        }

        func prepare() {
            var state: AgentState?
            guard SocketClient.request("status", onState: { state = $0; return false }),
                  let state, state.connected, state.status?.controllable == true,
                  state.requestPending == false,
                  state.automatic != true || state.automaticSuspended,
                  let hotspot = state.status?.ssid, !hotspot.isEmpty,
                  let interface = CWWiFiClient.shared().interface(), interface.powerOn(),
                  WifiJoinProbePolicy.permits(mode: mode, current: interface.ssid(), home: home, hotspot: hotspot)
            else { stop("precondition-unavailable") }
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: credential.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  (attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600,
                  let data = try? Data(contentsOf: credential),
                  let homePassword = String(data: data, encoding: .utf8), !homePassword.isEmpty
            else { stop("scoped-home-credential-unavailable") }
            let current = interface.ssid()
            emit("ready", ["currentIsHotspot": current == hotspot, "currentIsHome": current == home,
                           "homeCredentialAvailable": true, "hotspotOn": state.status?.hotspot == .on])
            if mode == "inspect" { stop("inspection-complete", code: 0) }
            guard state.status?.hotspot == .on else { stop("paired-hotspot-is-off") }
            let toHome = mode == "home" || mode == "restore-home"
            let target = toHome ? home : hotspot
            guard current != target else { stop("target-already-current", code: 3) }
            let profiles = (interface.configuration()?.networkProfiles.array as? [CWNetworkProfile] ?? [])
                .filter { $0.ssidData == Data(target.utf8) && $0.security != .unknown }
            guard !profiles.isEmpty else { stop("target-not-saved") }
            var password: String? = toHome ? homePassword : nil
            if !toHome {
                SocketClient.request("password") { password = $0.password; return false }
            }
            guard password?.isEmpty == false else { stop("scoped-target-password-unavailable") }
            let token = activity.generation
            let passphrase = password
            emit("scan-started")
            DispatchQueue.global(qos: .userInitiated).async {
                guard self.activity.allows(token) else {
                    DispatchQueue.main.async { self.stop("cancelled-before-scan") }; return
                }
                let networks: Set<CWNetwork>
                do { networks = try interface.scanForNetworks(withName: nil) }
                catch { self.failed(error, stage: "scan-failed"); return }
                let candidates = networks.filter { network in
                    network.ssidData == Data(target.utf8) && profiles.contains { network.supportsSecurity($0.security) }
                }
                guard let network = candidates.max(by: { $0.rssiValue < $1.rssiValue }) else {
                    DispatchQueue.main.async { self.stop("target-not-visible") }; return
                }
                guard self.activity.allows(token) else {
                    DispatchQueue.main.async { self.stop("cancelled-before-association") }; return
                }
                // Retain this exact scan object; no redundant directed scan or credential lookup.
                DispatchQueue.main.async { self.emit("association-started", ["matchingResults": candidates.count]) }
                do {
                    try interface.associate(to: network, password: passphrase)
                } catch { self.failed(error, stage: "association-failed"); return }
                DispatchQueue.main.async {
                    guard self.activity.allows(token) else { self.stop("association-returned-after-power-change") }
                    self.stop("association-returned", ["targetIsCurrent": interface.ssid() == target], code: 0)
                }
            }
        }

        func failed(_ error: Error, stage: String) {
            let value = error as NSError
            DispatchQueue.main.async { self.stop(stage, ["domain": value.domain, "code": value.code]) }
        }
    }
}
