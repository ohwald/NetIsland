import AppKit
import NetIslandKit
import SwiftUI

/// The expanded detail card: graph, rows, totals, IPs, a headline with
/// sections, MAC/IPv6 and the footer all render here.
struct CardView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Live-animation gate, same contract as IslandView: Reduce Motion
    /// turns motion off; snapshots settle instantly.
    private var animating: Bool { !reduceMotion && !Snapshot.isActive }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Space.lg) {
                    headline
                    speedSection
                    interfacesSection
                    addressesSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The card is as tall as its content: the measured scroll height
            // reaches the model, which fits the panel to it (rows come and
            // go with VPN tunnels — a fixed height put a scrollbar here).
            // Only the content's own height is read: the visible size changes
            // as the panel resizes, which would start a resize loop.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.height.rounded(.up)
            } action: { _, new in
                model.setCardScrollHeight(new)
            }

            VStack(alignment: .leading, spacing: Space.md) {
                Divider().overlay(Surface.islandHairline)
                footer
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { _, new in
                model.setCardFooterHeight(new)
            }
        }
        .padding(Island.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Surface.islandText)
        .contentShape(.rect)
        // Tap anywhere on the card collapses it; the copy buttons and footer
        // buttons take priority over this gesture.
        .onTapGesture { model.setExpanded(false) }
    }

    // MARK: Footer — app commands on the only surface.

    /// The island is the app's only surface: there is no main window or menu
    /// bar to reach Settings or Quit from, so the Card carries both inline.
    private var footer: some View {
        HStack(spacing: Space.md) {
            Button {
                model.setExpanded(false)
                _ = SettingsOpener.shared.openIfPossible()
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
            .help("Open Settings")
            Spacer(minLength: 0)
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
            .help("Quit NetIsland")
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Surface.islandSecondary)
    }

    // MARK: Headline — the numbers a glance is for.

    private var headline: some View {
        let down = SpeedFormat.format(model.download, unit: model.speedUnit)
        let up = SpeedFormat.format(model.upload, unit: model.speedUnit)
        // The two directions anchor at opposite edges (user brief
        // 2026-11-15): download leads, upload trails — a longer number
        // grows into the middle instead of sliding the other cluster.
        return HStack {
            headlineValue("Download", arrow: "↓", down,
                          direction: Palette.speed.down, bps: model.download,
                          alignment: .leading)
            Spacer(minLength: Space.sm)
            headlineValue("Upload", arrow: "↑", up,
                          direction: Palette.speed.up, bps: model.upload,
                          alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit).")
    }

    /// The glance numbers. At the hot tier (≥ 1 MB/s) the digits go bold and
    /// take the direction hue — the card speaks the same loudness language
    /// as the menu bar flanks.
    // Labels arrive as plain English keys; localize at the render point so
    // the call sites above stay readable.
    private func headlineValue(_ label: String, arrow: String,
                               _ formatted: (value: String, unit: String),
                               direction: SpeedTheme.Direction, bps: Double,
                               alignment: HorizontalAlignment) -> some View {
        let hot = SpeedTier.of(bps) == .hot
        return VStack(alignment: alignment, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(arrow)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(direction.onIsland)
                Text(formatted.value)
                    .font(.system(size: 28, weight: hot ? .bold : .semibold).monospacedDigit())
                    // Craft ③: optical sizing — large digits tighten (§15).
                    .kerning(-0.6)
                    .foregroundStyle(hot ? direction.onIsland : Surface.islandText)
                Text(formatted.unit)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Surface.islandSecondary)
            }
            Text(String(localized: String.LocalizationValue(label)))
                .font(.caption)
                .foregroundStyle(Surface.islandSecondary)
        }
    }

    // MARK: Sections — titled groups, each a VoiceOver heading.

    private func sectionHeader(_ title: String) -> some View {
        Text(String(localized: String.LocalizationValue(title)))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Surface.islandSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private var speedSection: some View {
        let peak = SpeedFormat.format(model.peakSpeed, unit: model.speedUnit)
        return VStack(alignment: .leading, spacing: Space.sm) {
            sectionHeader("Speed")
            GraphLegend(peak: "\(peak.value) \(peak.unit)", window: model.graphWindowLabel)
            TrafficGraph(model: model)
                .frame(height: 88)
                .allowsHitTesting(false)
        }
    }

    private var interfacesSection: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            sectionHeader("Interfaces")
            interfaceRows
            connectionRow
            if model.wifiSignalEnabled, let wifi = model.wifiSignal {
                wifiSignalRows(wifi)
            }
            totalRow("Total Download", model.totalsIn, arrow: "↓")
            totalRow("Total Upload", model.totalsOut, arrow: "↑")
            // The totals count since boot until reset; the reset
            // anchors the baseline at the current kernel counters. When a
            // reset exists, the window is stated beside the button.
            HStack(spacing: Space.xs) {
                Spacer()
                if let reset = model.totalsResetDate {
                    Text("since \(reset.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(Surface.islandSecondary)
                }
                Button {
                    model.resetTotals()
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                        .font(.caption)
                        .foregroundStyle(Surface.islandSecondary)
                }
                .buttonStyle(.plain)
                .help("Zero the totals (the kernel counters since boot become the new baseline)")
            }
            usageSection
        }
    }

    @ViewBuilder
    private var usageSection: some View {
        if model.usageMonth.total > 0 || model.usageToday.total > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                Divider().overlay(Surface.islandHairline)
                sectionHeader("Usage")
                usageRow("Today", model.usageToday)
                usageRow("This Week", model.usageWeek)
                usageRow("This Month", model.usageMonth)
            }
        }
    }

    private func usageRow(_ label: String, _ summary: UsageSummary) -> some View {
        HStack(spacing: Space.sm) {
            Text(String(localized: String.LocalizationValue(label)))
                .font(.caption)
                .foregroundStyle(Surface.islandSecondary)
            Spacer()
            Text("↓\(SpeedFormat.formatBytes(summary.bytesIn)) · ↑\(SpeedFormat.formatBytes(summary.bytesOut))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Surface.islandText)
        }
    }

    private func wifiSignalRows(_ wifi: WiFiSignalInfo) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let ssid = wifi.ssid {
                HStack(spacing: Space.sm) {
                    Text(String(localized: "Wi-Fi Network"))
                        .font(.caption)
                        .foregroundStyle(Surface.islandSecondary)
                    Spacer()
                    Text(ssid)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Surface.islandText)
                        .lineLimit(1)
                }
            }
            HStack(spacing: Space.sm) {
                Text(String(localized: "Wi-Fi Signal"))
                    .font(.caption)
                    .foregroundStyle(Surface.islandSecondary)
                Spacer()
                Text("\(wifi.rssi) dBm · \(localizedQuality(wifi.quality)) · \(wifi.transmitRateText)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Surface.islandText)
                    .lineLimit(1)
            }
            if wifi.channel > 0 {
                HStack(spacing: Space.sm) {
                    Text(String(localized: "Channel"))
                        .font(.caption)
                        .foregroundStyle(Surface.islandSecondary)
                    Spacer()
                    Text(wifi.channelSummary)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Surface.islandSecondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func localizedQuality(_ quality: WiFiSignalInfo.SignalQuality) -> String {
        switch quality {
        case .excellent: return String(localized: "Excellent")
        case .good: return String(localized: "Good")
        case .fair: return String(localized: "Fair")
        case .weak: return String(localized: "Weak")
        }
    }

    private var addressesSection: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            sectionHeader("Addresses")
            publicRow
            regionRow
            // Both rows are omitted when there is no value — never a
            // dash. The copy button truncates a long IPv6 in the middle but
            // still copies the full literal.
            if let mac = model.macAddress {
                addressRow("MAC Address", mac).transition(.opacity)
            }
            if let ipv6 = model.publicIPv6 {
                addressRow("IPv6", ipv6).transition(.opacity)
            }
        }
        .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
                   value: model.macAddress)
        .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
                   value: model.publicIPv6)
        .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
                   value: model.region)
    }

    private func addressRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(String(localized: String.LocalizationValue(label))).font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            copyButton(value)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(value)")
        .accessibilityAction(named: "Copy") { model.copy(value) }
    }

    private var connectionRow: some View {
        HStack(spacing: Space.sm) {
            Text("Connection").font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            Text(model.networkSatisfied ? "Connected" : "Disconnected")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(model.networkSatisfied ? Surface.islandText : Surface.warning)
        }
        .accessibilityElement(children: .combine)
    }

    private func totalRow(_ label: String, _ bytes: Double, arrow: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(String(localized: String.LocalizationValue(label))).font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            Text("\(arrow)\(SpeedFormat.formatBytes(bytes))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Surface.islandText)
        }
    }

    /// One row per moving interface, busiest first.
    private var interfaceRows: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(model.interfaces, id: \.name) { speed in
                row(speed).transition(.opacity)
            }
        }
        .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
                   value: model.interfaces.map(\.name))
    }

    private func row(_ speed: InterfaceSpeed) -> some View {
        let down = SpeedFormat.format(speed.bytesInPerSecond, unit: model.speedUnit)
        let up = SpeedFormat.format(speed.bytesOutPerSecond, unit: model.speedUnit)
        let shared = SpeedFormat.sharedUnit(down, up)
        let dimmed = speed.totalPerSecond < Traffic.idleFloor
        let valueInk: Color = dimmed ? Surface.islandSecondary : Surface.islandText
        return HStack(spacing: Space.sm) {
            Text(model.typeLabel(for: speed))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(speed.isVPN ? Palette.accentText : Surface.islandSecondary)
                .padding(.horizontal, Space.xs)
                .background(Capsule().fill(Surface.islandHairline))
            Text(speed.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(valueInk)
                .lineLimit(1)
            Spacer(minLength: Space.sm)
            if let ip = model.ipText(for: speed.name) {
                copyButton(ip)
            } else {
                Text("—")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Surface.islandSecondary)
                    .frame(maxWidth: 108, alignment: .trailing)
            }
            speedLabel(down: down, up: up, shared: shared)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(valueInk)
                // A speed never wraps. With two units in one row ("1.9 MB/s"
                // beside "659.1 KB/s") the label is at its widest; the row
                // gives up its slack and truncates the address instead.
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .frame(minWidth: 124, alignment: .trailing)
        }
    }

    /// Public IPv4: opt-in only. Hidden unless enabled (or seeded for snapshots)
    /// so default runs never imply an active third-party lookup.
    @ViewBuilder
    private var publicRow: some View {
        if model.publicIPEnabled || model.region != nil {
            HStack(spacing: Space.sm) {
                Text("Public")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Surface.islandSecondary)
                    .padding(.horizontal, Space.xs)
                    .background(Capsule().fill(Surface.islandHairline))
                Text("IPv4")
                    .font(.system(size: 10))
                    .foregroundStyle(Surface.islandSecondary)
                Spacer(minLength: Space.sm)
                copyButton(model.publicIPText ?? (model.publicIPLoading ? "…" : "—"),
                           loading: model.publicIPLoading)
            }
        }
    }

    /// Region row: city + country + flag, omitted entirely when unknown.
    @ViewBuilder
    private var regionRow: some View {
        if let region = model.region {
            HStack(spacing: Space.sm) {
                Text("Region")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Surface.islandSecondary)
                    .padding(.horizontal, Space.xs)
                    .background(Capsule().fill(Surface.islandHairline))
                Text(region.shortText)
                    .font(.system(size: 11, weight: .medium))
                Text(Self.flag(for: region.countryCode))
                    .font(.system(size: 12))
                Spacer(minLength: Space.sm)
            }
            .transition(.opacity)
        }
    }

    /// Regional-indicator flag for an ISO code ("HK" → 🇭🇰); empty when the
    /// code is not two ASCII letters.
    static func flag(for countryCode: String) -> String {
        let letters = countryCode.uppercased().unicodeScalars
        guard letters.count == 2, letters.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return ""
        }
        return String(String.UnicodeScalarView(letters.map {
            Unicode.Scalar(0x1F1E6 + ($0.value - 65))!
        }))
    }

    /// An IP rendered as a copy button: tap copies exactly the shown text and
    /// flashes "Copied" in place.
    private func copyButton(_ value: String, loading: Bool = false) -> some View {
        let copied = model.copied == value
        return Button {
            if !loading { model.copy(value) }
        } label: {
            HStack(spacing: Space.xs) {
                if copied {
                    Text("Copied")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accentText)
                        .transition(.opacity)
                } else {
                    Group {
                        Text(loading ? "…" : value)
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Surface.islandSecondary)
                        if !loading, value != "—" {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9))
                                .foregroundStyle(Surface.islandSecondary)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animation(animating ? Motion.quick(reduceMotion: reduceMotion) : nil,
                       value: copied)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 128, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(value == "—")
        .help(loading
            ? String(localized: "Public IP is loading")
            : String(format: String(localized: "Copy %@"), value))
        .accessibilityLabel(copied
            ? String(localized: "Copied")
            : String(format: String(localized: "Copy %@"), value))
    }

    /// Direction glyphs take the speed theme's hue; the values keep the row's
    /// ink (dimmed when idle). Arrows carry the direction — meaning never
    /// rests on color alone (the label reads "↓184.2 ↑12.4").
    private func speedLabel(down: (value: String, unit: String),
                            up: (value: String, unit: String),
                            shared: String?) -> some View {
        HStack(spacing: 2) {
            Text("↓").foregroundStyle(Palette.speed.down.onIsland)
            // Two units in one row ("4.6 MB/s" beside "318.2 KB/s") do not
            // fit beside the name and the address; the row then uses the
            // short units the compact flank uses ("4.6M", "318.2K").
            Text(shared != nil ? down.value
                 : "\(down.value) \(SpeedFormat.shortUnit(down.unit))")
            Text("↑").foregroundStyle(Palette.speed.up.onIsland)
                .padding(.leading, Space.xs)
            Text(shared != nil ? "\(up.value) \(shared!)"
                 : "\(up.value) \(SpeedFormat.shortUnit(up.unit))")
        }
    }
}
