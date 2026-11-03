# Fixlog

## Route-table parser read the wrong ABI offsets
- Symptom: `Traffic.counters()` returned no interfaces, then wrong speeds.
- Cause: FreeBSD's `KERN_ROUTE` MIB and remembered offsets (`index @10`,
  `if_data64 @24`, `ibytes @+48`) don't match Darwin; macOS uses
  `{CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0}` with `RTM_IFINFO2`
  = 0x12, `ifm_index` @12, `if_data64` @32 (`ifi_ibytes` +64, `ifi_obytes`
  +72), and the stream legally contains short messages that must be
  skipped, not aborted on.
- Fix: constants from the macOS SDK headers, verified byte-for-byte against
  `netstat -I en0 -b`; parse guard `msglen >= outOffset + 8`.
- Rule: never reconstruct a C struct ABI from memory — read the SDK header,
  then cross-check the parsed values against a system tool before use.

## Sub-kilobyte speeds were labelled 1000× too large
- Symptom: 500 B/s rendered as "500.0 KB/s".
- Cause: the unit loop only divided at ≥1000, so values under 1000 B/s
  never landed in KB.
- Fix: after the rounding-aware loop, values that never divided get one
  division into KB/s; regression cases at 1/500/999 B/s.
- Rule: every formatting boundary needs a test exactly at and just under
  the transition, including the "loop never ran" case.

## Island silhouette arcs bulged instead of biting
- Symptom: concave ears rendered as black circles above the island; bottom
  corners were bitten in instead of rounded.
- Cause: all four `Path.addArc(clockwise:)` flags inverted for SwiftUI's
  flipped coordinate space.
- Fix: verified against the settings preview snapshot, then the same shape
  checked in the menu-bar strip.
- Rule: for custom paths, review the rendered shape in a snapshot before
  building features on it; arc sweep direction is not derivable by
  reasoning alone in flipped spaces.

## Interface rows showed every idle tunnel
- Symptom: the card grew to 626 pt and listed a dozen idle `utun` rows.
- Cause: a TUN setup (Clash Verge) keeps many utun interfaces alive; the
  row filter only excluded lo/awdl/llw.
- Fix: rows show moving interfaces (>0 B/s), capped at 4, with a single
  fallback row when idle.
- Rule: on a developer Mac with a VPN, "all interfaces" is a trap — filter
  by activity, then cap.
