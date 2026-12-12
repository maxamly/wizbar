import Testing
@testable import WizBar

private func light(_ mac: String, on: Bool = true, online: Bool = true, level: Int = 50) -> Bulb {
    var bulb = Bulb(ip: "192.0.2.1", reply: ["result": ["mac": mac, "state": on, "dimming": level]])!
    bulb.online = online
    return bulb
}

@Test func cachedOrderReadsCurrentState() {
    var bulbs = [light("a"), light("b"), light("c")]
    let config = Config(names: ["a": "Lamp 10", "b": "Lamp 2"],
                        rooms: ["Empty", "Other"], roomOf: ["a": "Other", "b": "Other"])
    let layout = RoomLayout.make(bulbs, config)
    bulbs[0].dimming = 80
    let rooms = layout.map { Room($0, bulbs: bulbs) }
    #expect(rooms.count == 2)
    #expect(rooms.first?.ids == ["b", "a"])
    #expect(rooms.first?.dimming == 65)
    #expect(rooms.last?.ids == ["c"])
    #expect(rooms.first?.id != rooms.last?.id)
}

@Test func stalePowerDoesNotChangeGroupAction() {
    let bulbs = [light("a", online: false), light("b", on: false, level: 25)]
    let room = Room(RoomLayout.make(bulbs, Config())[0], bulbs: bulbs)
    #expect(bulbs.filter(\.lit).isEmpty)
    #expect(!room.isOn)
    #expect(room.ids == ["b"])
    #expect(room.onlineCount == 1)
    #expect(room.dimming == 25)
}

@Test func mixedCapabilities() {
    var plug = light("plug")
    plug.apply(.init(dimmable: false, kelvin: nil))
    var lamp = light("lamp", level: 75)
    lamp.kelvin = 2200...4500
    let bulbs = [plug, lamp, light("off", on: false, level: 10)]
    let room = Room(RoomLayout.make(bulbs, Config())[0], bulbs: bulbs)
    #expect(room.dimming == 75)
    #expect(room.kelvinRange == 2200...6500)
    #expect(room.onCount == 2)
    #expect(lamp.supported(["temp": 6500])?["temp"] as? Int == 4500)
    #expect(plug.supported(["temp": 4000, "dimming": 50]) == nil)
}
