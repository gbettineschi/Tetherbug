import Foundation
func runWifiJoinProbePolicyTests() {
    test("diagnostic restores the original home while disconnected") {
        expect(WifiJoinProbePolicy.permits(mode:"restore-home", current:nil, home:"Home", hotspot:"Phone"), "nil SSID must not block recovery")
    }
    test("diagnostic can recover to the exact paired hotspot while disconnected") {
        expect(WifiJoinProbePolicy.permits(mode:"restore-hotspot", current:nil, home:"Home", hotspot:"Phone"), "allow scoped recovery")
    }
    test("diagnostic never starts a departure without a known initial network") {
        expect(!WifiJoinProbePolicy.permits(mode:"hotspot", current:nil, home:"Home", hotspot:"Phone"), "fail closed")
    }
    test("diagnostic rejects an unexpected external selection") {
        expect(!WifiJoinProbePolicy.permits(mode:"home", current:"Other", home:"Home", hotspot:"Phone"), "do not override another network")
    }
    test("diagnostic rejects ambiguous home and phone identities") {
        expect(!WifiJoinProbePolicy.permits(mode:"restore-home", current:nil, home:"Phone", hotspot:"Phone"), "distinct scopes required")
    }
    test("diagnostic allows the explicitly authorized home to phone departure") {
        expect(WifiJoinProbePolicy.permits(mode:"hotspot", current:"Home", home:"Home", hotspot:"Phone"), "known initial scope")
    }
}
