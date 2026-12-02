# Explicit public Wi-Fi association experiment

The user approved one isolated hotspot-to-EPFL test after installing EPFL's official Wi-Fi profile, before choosing the app's future automation behavior.

The external command-line readiness probe could not read SSIDs and had no Location authorization. It made no scan or association request. The controlled probe therefore runs through the existing application identity and retained signer, replacing the one installed app in place for the trial.

The internal `wifi-join-probe` command is never invoked by agent maintenance or menu actions. It requires FullWake, existing Location approval, an operational phone with hotspot On, no pending hotspot command and Automatic Mode disabled/paused. It performs one full scan, retains the matching saved network object, and calls only public CoreWLAN. EPFL uses the native enterprise call with nil credential arguments, allowing the newly installed system profile to supply authentication. Restoration uses only the existing paired-phone password characteristic, in memory. No Keychain extraction, profile/trust changes, Wi-Fi power changes, sudo, Android change or phone Off command is performed.

Separate JSON stages identify preflight, discovery and the blocking association's return. The main run loop maintains power monitoring while the OS call owns its operation. Sleep invalidates permission for subsequent calls; an unresolved native request is never followed by a competing join. The coordinator observes association, DHCP and interface-bound HTTPS separately and restores the original hotspot connection when needed after the native operation returns.

This is an unpublished hardware diagnostic, not implementation of preferred-network switching. No merge, release or tap update is included. Normal app settings and the user's existing suspension deadline must be preserved.


## Observed result, 1 December 2026 (Europe/Zurich)

- Source `f8929314f9dae8dfbf9a748bd0eac05b10de7ea9`, trial `0.1.13-joinprobe.1`, passed type checking and 118 existing native regression tests. The universal build and retained-certificate signing succeeded in [run 46699274547](https://github.com/gbettineschi/Tetherbug/actions/runs/46699274547). The temporary signing rule was removed afterward. No Android build, publication, merge or tap update occurred.
- Same-signer in-place installation retained pairing, native login, Location access, preferred networks and the existing automatic suspension deadline. Inspection through the installed binary could read the current hotspot identity without requesting a new permission.
- At 18:11:21, the controlled experiment began on the working phone hotspot. One full scan found twelve matching saved EPFL results in about five seconds. The public enterprise association call was then actually submitted; it returned after about 21 seconds with `com.apple.coreWLAN.error` code 1 (`kCWEAPOLErr`). This is distinct from the earlier unlocalized EBUSY and the credential-prefetch failures.
- The native supplicant started user-mode 802.1X, associated to an EPFL access point, received Request Identity and sent the configured anonymous identity. It later reported `No Authenticator`; no completed EAP authentication or usable EPFL DHCP connection was established. This result is not proof of an incorrect password, a broken DHCP setting, or that no programmatic join is possible.
- A single native control at 18:13:39 selected `epfl` in macOS Wi-Fi Settings. The system itself displayed that the network could not be joined. This control also started and stopped an 802.1X client, then macOS returned to the phone hotspot. Because the native control also failed, this environment cannot establish comparative reliability of the API.
- In the first recovery, the diagnostic restoration command stopped at preflight because it required a current SSID even while disconnected. It submitted no personal-network association. macOS auto-join restored the phone hotspot; the coordinator confirmed the original gateway and interface-bound HTTPS. Do not claim that the personal association/restoration API was validated. Any future diagnostic must allow the explicitly scoped recovery while the current SSID is unavailable.
- Endpoint phone status remained On and no phone On/Off command was sent. App settings were unchanged. During the Wi-Fi interruptions the local coordinator continued recording independently of the remote chat.

## Cleanup and conclusion

The diagnostic command was removed from the branch after the experiment; its exact historical source remains in commit `f892931`. The original retained-signer `0.1.13-presence.2` application was restored in place from the pre-test archive. Verified phone connection, hotspot On, native login enabled without pending approval, original mode/pause/list, official EPFL profile still installed, one discoverable `/Applications/Tetherbug.app`, and interface-bound HTTPS 200. No additional connection attempt was scheduled.

A reliable automatic switch remains **unproven**. Public CoreWLAN demonstrably reached native 802.1X; this failed EPFL session does not decide whether it can be reliable on a functioning target. The next valid comparison requires a network that the native selector can successfully join, or investigation of the EPFL session before further handover work. App semantics/UI remain postponed at the user's request.

Private local evidence: the directory recorded in `/tmp/tetherbug-current-switch-probe.txt` contains `trial.jsonl`, `result.json`, `system-network.log`, native-stage reports and `final-restoration.json`. Additional native control evidence is `/tmp/tetherbug-joinprobe-native-control.log`. Neither raw system logs nor network/device identifiers are published in this document.


## Scoped home-network comparison, 2 December

The user requested a new trial while on the working home network. The diagnostic now supports one explicit personal-network association per invocation, with exact home/paired-phone identities. A scoped home credential is obtained before any departure and retained only in a private local file; the paired phone provides its existing hotspot credential. Neither is logged or included in build inputs. Six policy cases cover disconnected recovery, unknown initial/external networks and ambiguous identities. In particular, restore-home and restore-hotspot no longer require a current SSID. Normal agent/menu behavior is unchanged. No product handover policy, Android update, merge or release is part of the experiment.
