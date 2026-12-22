# Glossary

| Term | Means | Not |
| --- | --- | --- |
| Island | The collapsed notch-shaped window showing up/down speed (+ region) | notch, bar, pill |
| Pill | The floating capsule fallback shape on displays without a notch | island, island-mini |
| Card | The expanded detail view that opens from the island | popover, panel, menu, sheet |
| Expand / Collapse | Open / close the Card | open, show, toggle on |
| Download / Upload | Received / sent traffic, shown as ↓ / ↑ | in, out, RX, TX |
| Speed | Per-second throughput in bytes, auto-scaled KB/s→GB/s | bandwidth, rate, Mbps |
| Region | City + country from a geo-IP lookup of the public IP | location, SSID, network name |
| Interface | A network adapter: Wi-Fi, Ethernet, or VPN tunnel | device, NIC, adapter |
| Totals | Total bytes received/sent since boot | session, history, usage |
| Curve | One line of the ~60 s rolling graph in the Card | chart, widget |
| Idle | Traffic below the dim threshold; digits render dimmed | offline, sleeping |
| Peak | Highest Speed in the ~60 s rolling window, labelled above the Curve | maximum, scale, axis, limit |
| Connection | NWPathMonitor's verdict, shown as "Connected" / "Disconnected" in the Card | status, UP, offline |
| Address | An IP address shown in the Card: private or public, IPv4 or IPv6 | host, endpoint, location |
| MAC Address | The link-layer address of the active Interface, shown in the Card; which of the system's several values is shown is an S-022 decision | physical, ether, hardware ID |
| IPv6 Address | A global-unicast IPv6 Address in the Card; link-local and loopback are not shown | IP6, v6, link-local |
| Menu bar overflow | macOS's "show hidden menu bar items" toggle; when expanded, hidden status icons spread left across the menu bar. Not the Card's Expand/Collapse | expand icons, reveal icons, show more |
| Dodge | Measured sidestep: the island panel widens so its right flank lands in free menu-bar space beside the status-item run, icons staying visible and clickable. AX (macOS 27) or layer-25 window scan measures; capped at two flanks | avoid, hide, jump |
| Settings | The app's Settings window, opened from the Card footer | preferences, options, config |
| Quit | Ends the app; available from the Card footer | exit, terminate, close app |
| Update | A newer NetIsland release offered by the signed Update feed | upgrade, patch |
| Update feed | The signed latest.json on GitHub Releases the app checks for an Update | appcast, channel |
| Install | Download, verify, and stage an Update; completes at Restart to Install | apply, replace |

UI copy language: English (macOS convention); Region values rendered as returned by geo-IP (e.g. "Shanghai CN").
The Island and its Card are the app's only surfaces. Settings and Quit are reachable from the Card footer; Quit also lives in the Dock context menu.

## Voice

calm, direct, brief. Talk to people as "you"; say "click", never "tap".
