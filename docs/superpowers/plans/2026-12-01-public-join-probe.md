# Explicit public Wi-Fi association experiment

The user approved one isolated hotspot-to-EPFL test after installing EPFL's official Wi-Fi profile, before choosing the app's future automation behavior.

The external command-line readiness probe could not read SSIDs and had no Location authorization. It made no scan or association request. The controlled probe therefore runs through the existing application identity and retained signer, replacing the one installed app in place for the trial.

The internal `wifi-join-probe` command is never invoked by agent maintenance or menu actions. It requires FullWake, existing Location approval, an operational phone with hotspot On, no pending hotspot command and Automatic Mode disabled/paused. It performs one full scan, retains the matching saved network object, and calls only public CoreWLAN. EPFL uses the native enterprise call with nil credential arguments, allowing the newly installed system profile to supply authentication. Restoration uses only the existing paired-phone password characteristic, in memory. No Keychain extraction, profile/trust changes, Wi-Fi power changes, sudo, Android change or phone Off command is performed.

Separate JSON stages identify preflight, discovery and the blocking association's return. The main run loop maintains power monitoring while the OS call owns its operation. Sleep invalidates permission for subsequent calls; an unresolved native request is never followed by a competing join. The coordinator observes association, DHCP and interface-bound HTTPS separately and restores the original hotspot connection when needed after the native operation returns.

This is an unpublished hardware diagnostic, not implementation of preferred-network switching. No merge, release or tap update is included. Normal app settings and the user's existing suspension deadline must be preserved.
