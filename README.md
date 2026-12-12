# FRC-Driver-Station-Connectivity-Script

![](https://img.shields.io/github/v/release/FletcherS7/FRC-Driver-Station-Connectivity-Script)&nbsp;![](https://img.shields.io/badge/Windows-10%2B-success)&nbsp;![](https://img.shields.io/github/license/FletcherS7/FRC-Driver-Station-Connectivity-Script)

## PowerShell Version
A PowerShell script that performs the most common fixes for Driver Station comms issues to the FRC Field Network (supports the 2027+ FIRST Driver Station).

Because of default Windows PowerShell execution policies, `FFS_Connect.ps1` is launched by `Launch_FFS_ConnectPS.bat`. Both files must be in the same directory.

`Launch_FFS_ConnectPS.bat` automatically prompts for Administrator privileges if it is not already running elevated. If `FFS_Connect.ps1` is run directly without Administrator privileges, it prints a warning since most steps require elevation.

The script pauses between major stages so the FTA/FTAA can read the output and check for errors, or close the window early once the connection issue is resolved.

### Disable Windows Firewall
Disables all three Windows Firewall profiles (Domain, Private, Public) and verifies the active enforced state (`ActiveStore`). Warns if Group Policy keeps any firewall profile enabled or set to ignore local firewall rules.

### Check for Third-Party Firewalls
Queries Windows Security Center for registered third-party firewalls (e.g., Norton, McAfee, Bitdefender) and warns if any are installed or turned on, since this script cannot disable them.

### Enable Firewall Rules for Field Network Comms
Creates (or updates and enables) Windows Firewall allow rules in case Group Policy keeps the firewall enabled (and permits local rules):
- Inbound and outbound TCP/UDP rules on `10.0.0.0/8` for all FRC/FMS ports listed in the FMS White Paper, Season Manual, WPILib Docs, and FTAA/CSA Troubleshooting.
- Outbound UDP port `5353` rule to `224.0.0.251` for mDNS multicast queries.
- Inbound (`10.0.0.0/8`) and outbound (`10.0.0.0/8` and `224.0.0.251`) program rules for the FIRST Driver Station (`C:\Program Files\FIRST Driver Station\FirstDriverStation.exe`), allowing it by program to cover its dynamically chosen UDP ports and built-in mDNS responder.

Also checks whether `FirstDriverStation.exe` exists at the expected path and warns if it is not found.

### Stop Windows Updates
Stops the Windows Update service (`wuauserv`) if it is running.

*(Pause: confirms before resetting network adapters.)*

### Disable All Network Adapters and Reset Physical 802.3 (Ethernet) Adapters
Disables all network adapters (including Wi-Fi, Bluetooth, and Cellular), then re-enables Physical 802.3 (Ethernet) adapters and disables IPv6 on them. Warns if no Physical 802.3 (Ethernet) adapters are found, then displays the status of all adapters.

*(Pause: confirms before configuring DHCP and clearing static IPs/routes.)*

### Set Physical 802.3 (Ethernet) Adapters to Use DHCP and Clear Conflicting Static IPs/Routes
- Refreshes Physical 802.3 (Ethernet) adapters (disabling IPv6 on any Ethernet adapter newly plugged in during the pause) and sets them to use DHCP for IP addresses and DNS.
- Removes leftover manual static IPv4 addresses (`ActiveStore` and `PersistentStore`) on Ethernet adapters.
- Removes static IPv4 routes on Ethernet adapters and `route -p add` persistent routes that impact `10.0.0.0/8` or multicast (`224.0.0.0/4`), including `0.0.0.0/0` default routes. Confirms Ethernet static routes are cleared from both `ActiveStore` and `PersistentStore`, and leaves unrelated routes untouched.
- Flushes the DNS cache and releases all IPv4 and IPv6 DHCP leases.

### Prompt to Open Network Adapter Control Panel
Prompts to open `ncpa.cpl` to set a static IP manually for the connected Ethernet adapter. If opened, the script exits immediately (skipping DHCP renewal and the Private network step).

### Renew DHCP for Physical 802.3 (Ethernet) Adapters
Issues `ipconfig /renew` for Physical 802.3 (Ethernet) adapters if `ncpa.cpl` is not opened.

### Set Ethernet Network Category to Private
Sets active non-domain network profiles on Physical 802.3 (Ethernet) adapters to `Private` (skipped if `ncpa.cpl` was opened, or if the adapter is unplugged or on a domain-authenticated network).

---

## Domain-Managed Devices (PowerShell GPO Restrictions)
If the device has a GPO applied that blocks unsigned PowerShell scripts, open `FFS_Connect.ps1` (or `Revert_FFS_Connect_Changes.ps1`) in PowerShell ISE launched as Administrator, select all lines of the script, and press `F8` (Run Selection).

## Revert Script
`Launch_Revert_FFS_Connect_ChangesPS.bat` automatically prompts for Administrator privileges and launches `Revert_FFS_Connect_Changes.ps1` (both files must be in the same directory).

In order, the revert script:
1. Re-enables Windows Firewall (Domain, Private, Public).
2. Disables all FFS Connect firewall rules in the `"Allow FRC Driver Station FMS Comms"` group (including legacy NI rules).
3. Starts the Windows Update service (`wuauserv`).
4. Re-enables all network adapters, re-enables IPv6 on Physical 802.3 (Ethernet) adapters, and displays adapter status.

Removed static IP addresses, static/persistent routes, and the Ethernet `Private` network category change are not reverted.

## Acknowledgements
[Ed Jordan](https://github.com/ejordan376)

[Juan Jose Chong](https://github.com/juchong)

[Eric Fletcher](https://github.com/fletch3555)

Doug Frisk
