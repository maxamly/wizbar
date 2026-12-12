import ServiceManagement
import SwiftUI

struct Panel: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updater: Updater
    @Environment(\.openWindow) private var openWindow
    @State private var toggled: Set<String> = []
    @State private var contentHeight: CGFloat = 0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var anyOn: Bool { store.bulbs.contains(where: \.lit) }

    private var litColor: Color? {
        let lit = store.bulbs.filter(\.lit)
        return lit.isEmpty ? nil : Kelvin.color(lit.map(\.temp).reduce(0, +) / Double(lit.count))
    }

    private var maxScrollHeight: CGFloat {
        (NSScreen.main?.visibleFrame.height ?? 800) - 110
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)
            ScrollView {
                content
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(contentHeight, 80), maxScrollHeight))
            .onPreferenceChange(HeightKey.self) { contentHeight = $0 }
        }
        .frame(width: 344)
        .background(alignment: .top) { ambience }
        .fontDesign(.rounded)
        .onAppear {
            store.refreshIfNeeded()
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    // The panel is lit by the lights themselves: their color, and more of it the brighter the home is.
    private var ambience: some View {
        let lit = store.bulbs.filter(\.lit)
        let share = store.bulbs.isEmpty ? 0 : Double(lit.count) / Double(store.bulbs.count)
        let level = lit.isEmpty ? 0 : lit.map { $0.dimmable ? $0.dimming / 100 : 1 }.reduce(0, +) / Double(lit.count)
        return EllipticalGradient(
            colors: [(litColor ?? .clear).opacity(0.5 * level * (0.4 + 0.6 * share)), .clear],
            center: .top, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: 480, height: 280)
            .offset(y: -40)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.4), value: litColor)
            .animation(.easeOut(duration: 0.4), value: level * share)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Lights").font(.system(size: 20, weight: .bold))
                Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).contentTransition(.numericText())
            }
            Spacer()
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    IconButton(symbol: "arrow.trianglehead.2.clockwise", help: "Refresh", spinning: store.scanning) { store.scan() }
                        .keyboardShortcut("r")
                        .disabled(store.scanning)
                    if store.bulbs.contains(where: \.online) {
                        IconButton(symbol: "power", help: anyOn ? "Turn all online lights off" : "Turn all online lights on", tint: litColor) {
                            store.apply(store.bulbs.filter(\.online).map(\.id), ["state": !anyOn])
                        }
                    }
                    Menu {
                        Button("Set Up Lights…", action: openSetup).keyboardShortcut(",")
                        Button("Check for Updates…") { Task { await updater.check(manual: true) } }
                        Toggle("Launch at Login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                        Divider()
                        Text("WizBar \(updater.currentVersion)")
                        Button("Quit WizBar") { NSApp.terminate(nil) }.keyboardShortcut("q")
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .glassCircle()
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("More")
                    .accessibilityLabel("More")
                }
            }
        }
    }

    private func setLaunchAtLogin(_ enable: Bool) {
        try? enable ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private var summary: String {
        if store.bulbs.isEmpty { return store.scanning ? "Searching…" : "No lights" }
        let on = store.bulbs.filter(\.lit).count
        let offline = store.bulbs.count(where: { !$0.online })
        if offline == store.bulbs.count { return "All lights offline" }
        if offline > 0 { return "\(on) of \(store.bulbs.count) on · \(offline) offline" }
        return on == 0 ? "All off" : "\(on) of \(store.bulbs.count) on"
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 10) {
            updateBanner
            if store.bulbs.isEmpty {
                emptyState
            } else {
                if store.config.rooms.isEmpty { setupHint }
                ForEach(store.rooms) { room in
                    RoomCard(room: room, expanded: expandedBinding(room))
                        .contextMenu {
                            if !room.unassigned {
                                Button("Move Up") { store.moveRoom(room.name, by: -1) }
                                    .disabled(store.config.rooms.first == room.name)
                                Button("Move Down") { store.moveRoom(room.name, by: 1) }
                                    .disabled(store.config.rooms.last == room.name)
                                Divider()
                            }
                            Button("Set Up Lights…", action: openSetup)
                        }
                }
            }
        }
    }

    private func expandedBinding(_ room: Room) -> Binding<Bool> {
        let byDefault = store.config.rooms.isEmpty
        return Binding(
            get: { toggled.contains(room.id) != byDefault },
            set: { if $0 != byDefault { toggled.insert(room.id) } else { toggled.remove(room.id) } })
    }

    @ViewBuilder private var updateBanner: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case .checking:
            banner("arrow.triangle.2.circlepath", .secondary, "Checking for updates…", nil) {
                ProgressView().controlSize(.small)
            }
        case .upToDate:
            banner("checkmark.circle.fill", .green, "You're up to date", "WizBar \(updater.currentVersion)") { EmptyView() }
        case .available(let version):
            banner("arrow.down.circle.fill", .blue, "WizBar \(version) is available", "You have \(updater.currentVersion)") {
                Button("Install") { Task { await updater.install() } }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
            }
        case .installing:
            banner("arrow.down.circle.fill", .blue, "Installing update…", "WizBar will relaunch") {
                ProgressView().controlSize(.small)
            }
        case .failed(let message):
            banner("exclamationmark.triangle.fill", .orange, "Update failed", message) {
                Button("Retry") { Task { await updater.check(manual: true) } }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
    }

    private func banner(_ icon: String, _ tint: Color, _ title: String, _ subtitle: String?,
                        @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(10)
        .glassEffect(.regular, in: cardShape)
        .transition(.blurReplace)
    }

    private var setupHint: some View {
        Button(action: openSetup) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(.blue.gradient))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Group lights by room").font(.system(size: 12, weight: .semibold))
                    Text("Blink each one to see which is which").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: cardShape)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: store.scanning ? "dot.radiowaves.left.and.right" : "lightbulb.slash")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
                .symbolEffect(.variableColor.iterative, isActive: store.scanning)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 32)
            Text(store.scanning ? "Looking for lights…" : "No lights found")
                .font(.system(size: 13, weight: .semibold))
            if !store.scanning {
                Text("Make sure this Mac is on the same Wi-Fi as your bulbs and Local Network access is allowed.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack {
                    Button("Network Access…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.glass)
                    Button("Search Again") { store.scan() }
                        .buttonStyle(.glassProminent)
                }
                .controlSize(.small)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 12)
    }

    private func openSetup() {
        openWindow(id: "setup")
        NSApp.activate()
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct RoomCard: View {
    @EnvironmentObject var store: Store
    let room: Room
    @Binding var expanded: Bool

    private static let presets: [(name: String, icon: String, temp: Int, dimming: Int)] = [
        ("Night", "moon.fill", 2200, 10),
        ("Relax", "sofa.fill", 2700, 50),
        ("Read", "book.fill", 4000, 100),
        ("Focus", "sun.max.fill", 6500, 100),
    ]

    private var color: Color { room.isOn ? Kelvin.color(room.temp) : Color.primary.opacity(0.18) }
    private var hasDetails: Bool { room.dimmable || room.bulbs.count > 1 }
    private var level: Double { room.dimmable ? (room.dimming - 10) / 90 : 1 }

    // Light spilling from the orb, stronger as the room gets brighter.
    private var glow: some View {
        Circle()
            .fill(RadialGradient(
                colors: [Kelvin.color(room.temp).opacity(room.isOn ? 0.25 + 0.45 * level : 0), .clear],
                center: .center, startRadius: 0, endRadius: 170))
            .frame(width: 340, height: 340)
            .offset(x: -141, y: -141)
            .allowsHitTesting(false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Orb(on: room.isOn, color: Kelvin.color(room.temp), level: level, name: room.name, enabled: room.online) {
                    store.apply(room.ids, ["state": !room.isOn])
                }
                Button {
                    withAnimation(.snappy(duration: 0.25)) { expanded.toggle() }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(room.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).help(room.name)
                            Text(status).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.7))
                                .contentTransition(.numericText())
                        }
                        Spacer()
                        if hasDetails {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(expanded ? 90 : 0))
                                .frame(width: 28, height: 28)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!hasDetails)
                .accessibilityLabel(room.name)
                .accessibilityValue(status)
                .accessibilityHint(expanded ? "Collapse" : "Expand")
            }

            Group {
                if room.dimmable {
                    LevelSlider(value: room.dimming, color: color, on: room.isOn, height: 28) {
                        store.apply(room.ids, ["state": true, "dimming": $0])
                    }
                }
                if let range = room.kelvinRange {
                    TempSlider(kelvin: room.temp, range: range, on: room.isOn) {
                        store.apply(room.ids, ["state": true, "temp": $0])
                    }
                }

                if expanded, room.dimmable {
                    GlassEffectContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            ForEach(room.kelvinRange == nil ? Self.presets.dropLast() : Self.presets[...], id: \.name) { preset($0) }
                        }
                    }
                    .transition(.blurReplace)
                }

                if expanded, room.bulbs.count > 1 {
                    VStack(spacing: 10) {
                        Divider()
                        ForEach(room.bulbs) { BulbRow(bulb: $0) }
                    }
                    .padding(.top, 2)
                    .transition(.blurReplace)
                }
            }
            .disabled(!room.online)
        }
        .padding(12)
        .background(alignment: .topLeading) { glow }
        .clipShape(cardShape)
        .glassEffect(room.isOn ? .regular.tint(Kelvin.color(room.temp).opacity(0.18)) : .regular, in: cardShape)
        .opacity(room.online ? 1 : 0.55)
        .animation(.easeOut(duration: 0.2), value: room.isOn)
    }

    private func preset(_ p: (name: String, icon: String, temp: Int, dimming: Int)) -> some View {
        let active = isActive(p)
        return Button {
            store.apply(room.ids, ["state": true, "temp": p.temp, "dimming": p.dimming])
        } label: {
            VStack(spacing: 3) {
                Image(systemName: p.icon).font(.system(size: 12))
                Text(p.name).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(active ? AnyShapeStyle(.black.opacity(0.65)) : AnyShapeStyle(.primary.opacity(0.8)))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(active ? Kelvin.color(room.temp) : .clear, in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
        .accessibilityLabel(p.name)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func isActive(_ p: (name: String, icon: String, temp: Int, dimming: Int)) -> Bool {
        room.online && room.bulbs.allSatisfy { bulb in
            guard bulb.online else { return true }
            guard bulb.on, !bulb.dimmable || bulb.dimming == Double(p.dimming) else { return false }
            guard let range = bulb.kelvin else { return true }
            return bulb.scene == 0 && bulb.rgb == nil &&
                abs(bulb.temp - min(max(Double(p.temp), range.lowerBound), range.upperBound)) < 50
        }
    }

    private var status: String {
        let n = room.bulbs.count
        let lights = n == 1 ? "1 light" : "\(n) lights"
        if !room.online { return "Offline · \(lights)" }
        if room.onlineCount < n { return "\(room.onCount) on · \(n - room.onlineCount) offline" }
        if room.onCount == 0 { return "Off · \(lights)" }
        if room.onCount == n { return "On · \(lights)" }
        return "\(room.onCount) of \(n) on"
    }
}

struct BulbRow: View {
    @EnvironmentObject var store: Store
    let bulb: Bulb

    var body: some View {
        HStack(spacing: 8) {
            Orb(on: bulb.lit, color: Kelvin.color(bulb.temp), size: 24, level: bulb.dimmable ? (bulb.dimming - 10) / 90 : 1,
                name: store.name(bulb), enabled: bulb.online) {
                store.apply([bulb.id], ["state": !bulb.on])
            }
            Text(store.name(bulb)).font(.system(size: 12)).lineLimit(1).help(store.name(bulb))
            Spacer(minLength: 8)
            if !bulb.online {
                Label("Offline", systemImage: "wifi.slash")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            } else if bulb.dimmable {
                LevelSlider(
                    value: bulb.dimming,
                    color: bulb.lit ? Kelvin.color(bulb.temp) : Color.primary.opacity(0.18),
                    on: bulb.lit, height: 22
                ) { store.apply([bulb.id], ["state": true, "dimming": $0]) }
                .frame(width: 138)
            }
        }
        .contextMenu {
            Button("Blink") { store.blink(bulb.id) }.disabled(!bulb.online)
        }
    }
}
