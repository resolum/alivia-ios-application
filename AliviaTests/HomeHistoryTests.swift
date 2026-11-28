import XCTest
@testable import Alivia

final class HomeHistoryTests: XCTestCase {
    private let light = HistoryDevice(id: 5, alias: "Luz ESP32 Farid", type: "LIGHT")

    func testSuccessfulOffCommandDescribesTheLightAsOff() {
        let event = HistoryEvent(id: "e1", type: "COMMAND_RESULT", severity: "INFORMATIVE",
                                 result: "SUCCESS", action: "off", deviceId: 5,
                                 occurredAt: Date(timeIntervalSince1970: 20), batteryPct: nil,
                                 detail: nil, commandId: "c1")

        let entry = event.describe(device: light)

        XCTAssertEqual("Luz ESP32 Farid apagada", entry.title)
        XCTAssertEqual(.actions, entry.category)
        XCTAssertEqual(.success, entry.tone)
    }

    func testMergeDeduplicatesAndSortsNewestFirst() {
        let old = HistoryEvent.stub(id: "old", at: 10)
        let newer = HistoryEvent.stub(id: "new", at: 30)
        let duplicate = HistoryEvent.stub(id: "old", at: 10)

        XCTAssertEqual(["new", "old"], mergeHistory(current: [old], incoming: [duplicate, newer]).map(\.id))
    }
}

private extension HistoryEvent {
    static func stub(id: String, at: TimeInterval) -> HistoryEvent {
        HistoryEvent(id: id, type: "COMMAND_REQUESTED", severity: nil, result: nil, action: "on",
                     deviceId: 5, occurredAt: Date(timeIntervalSince1970: at), batteryPct: nil,
                     detail: nil, commandId: id)
    }
}
