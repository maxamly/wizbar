import SwiftUI

struct SetupView: View {
    @EnvironmentObject var store: Store
    @State private var newRoom = ""

    private static let suggestions = ["Living Room", "Bedroom", "Kitchen", "Office", "Hallway", "Bathroom"]

    private var trimmedRoom: String { newRoom.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool { store.config.rooms.contains(trimmedRoom) }

    private func addRoom() {
        guard !trimmedRoom.isEmpty, !duplicate else { return }
        withAnimation(.snappy) { store.addRoom(trimmedRoom) }
        newRoom = ""
    }

    private var bulbs: [Bulb] {
        store.bulbs.sorted { $0.ip.compare($1.ip, options: .numeric) == .orderedAscending }
    }

    private var unusedSuggestions: [String] {
        Self.suggestions.filter { !store.config.rooms.contains($0) }
    }

    var body: some View {
        Form {
            Section {
                ForEach(store.config.rooms, id: \.self) { RoomRow(room: $0) }
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    TextField("New Room", text: $newRoom, prompt: Text("New Room"))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .onSubmit(addRoom)
                    if duplicate {
                        Text("Room already exists").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Add", action: addRoom)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(duplicate || trimmedRoom.isEmpty)
                }
            } header: {
                Text("Rooms")
            } footer: {
                if !unusedSuggestions.isEmpty {
                    Flow(spacing: 6) {
                        Text("Suggestions").foregroundStyle(.secondary)
                        ForEach(unusedSuggestions, id: \.self) { room in
                            Button(room) { withAnimation(.snappy) { store.addRoom(room) } }
                                .buttonStyle(.link)
                        }
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                if bulbs.isEmpty {
                    Text(store.scanning ? "Looking for lights…" : "No lights found.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(bulbs) { LightRow(bulb: $0) }
                }
            } header: {
                HStack {
                    Text("Lights")
                    Spacer()
                    Button { store.scan() } label: {
                        Image(systemName: "arrow.trianglehead.2.clockwise")
                            .symbolEffect(.rotate, isActive: store.scanning)
                    }
                    .buttonStyle(.borderless)
                    .disabled(store.scanning)
                    .help("Search for lights again")
                    .accessibilityLabel("Search for lights again")
                }
            } footer: {
                if !bulbs.isEmpty {
                    Text("Use Blink to identify a light before naming it or choosing a room.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, idealWidth: 540, minHeight: 380, idealHeight: 600)
        .onAppear { store.refreshIfNeeded() }
    }
}

private struct RoomRow: View {
    @EnvironmentObject var store: Store
    let room: String
    @State private var draft = ""
    @State private var targeted = false
    @FocusState private var focused: Bool

    private var lights: String {
        let count = store.bulbs.filter { store.config.roomOf[$0.id] == room }.count
        return count == 0 ? "No lights" : count == 1 ? "1 light" : "\(count) lights"
    }

    var body: some View {
        let rooms = store.config.rooms
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(width: 16)
                .contentShape(Rectangle())
                .draggable(room)
                .help("Drag to reorder")
                .accessibilityHidden(true)
            TextField("Room name", text: $draft)
                .labelsHidden()
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(commit)
            Text(lights)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            Button { remove() } label: {
                Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.tertiary)
            .help("Remove \(room)")
            .accessibilityLabel("Remove \(room)")
        }
        .overlay(alignment: .top) {
            if targeted { Capsule().fill(.tint).frame(height: 2).offset(y: -6) }
        }
        .dropDestination(for: String.self) { names, _ in
            guard let name = names.first, name != room, rooms.contains(name) else { return false }
            withAnimation(.snappy) { store.moveRoom(name, onto: room) }
            return true
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button("Move Up") { withAnimation(.snappy) { store.moveRoom(room, by: -1) } }
                .disabled(rooms.first == room)
            Button("Move Down") { withAnimation(.snappy) { store.moveRoom(room, by: 1) } }
                .disabled(rooms.last == room)
            Divider()
            Button("Remove", role: .destructive, action: remove)
        }
        .onAppear { draft = room }
        .onChange(of: focused) { if !focused { commit() } }
    }

    private func commit() {
        if !store.renameRoom(room, to: draft) { draft = room }
    }

    private func remove() {
        withAnimation(.snappy) { store.removeRoom(room) }
    }
}

private struct LightRow: View {
    @EnvironmentObject var store: Store
    let bulb: Bulb

    private var isBlinking: Bool { store.blinking.contains(bulb.id) }

    var body: some View {
        HStack(spacing: 12) {
            Orb(on: bulb.lit, color: Kelvin.color(bulb.temp), size: 28, name: store.name(bulb), enabled: bulb.online) {
                store.apply([bulb.id], ["state": !bulb.on])
            }

            VStack(alignment: .leading, spacing: 1) {
                TextField("Name", text: nameBinding, prompt: Text(Store.defaultName(bulb)))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                Text(bulb.online ? bulb.ip : "\(bulb.ip) · offline")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Picker("Room", selection: roomBinding) {
                Text("No Room").tag("")
                if !store.config.rooms.isEmpty { Divider() }
                ForEach(store.config.rooms, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .lineLimit(1)
            .frame(width: 140, alignment: .trailing)

            Button { store.blink(bulb.id) } label: {
                Label(isBlinking ? "Blinking" : "Blink", systemImage: isBlinking ? "lightbulb.max.fill" : "lightbulb.max")
                    .labelStyle(.titleAndIcon)
                    .symbolEffect(.pulse, isActive: isBlinking)
                    .foregroundStyle(isBlinking ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(width: 72, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(isBlinking || !bulb.online)
            .help("Blink this light so you can find it")
            .accessibilityLabel("Blink \(store.name(bulb))")
        }
        .padding(.vertical, 2)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { store.config.names[bulb.id] ?? "" },
            set: { store.config.names[bulb.id] = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 })
    }

    private var roomBinding: Binding<String> {
        Binding(
            get: { store.config.roomOf[bulb.id].flatMap { store.config.rooms.contains($0) ? $0 : nil } ?? "" },
            set: { store.config.roomOf[bulb.id] = $0.isEmpty ? nil : $0 })
    }
}
