import Foundation
import Testing
@testable import AiMeterCore

@Suite struct DisplayChoiceTests {
    private let a = FoundDisplay(id: UUID(), name: "AiMeter 169C", pairing: .unpaired)
    private let b = FoundDisplay(id: UUID(), name: "AiMeter 4B20", pairing: .unpaired)

    private func with(_ d: FoundDisplay, _ pairing: FoundDisplay.Pairing) -> FoundDisplay {
        FoundDisplay(id: d.id, name: d.name, pairing: pairing)
    }

    @Test func connectsToTheOnlyUnpairedDisplay() {
        #expect(DisplayChoice.among([]) == .none)
        #expect(DisplayChoice.among([a]) == .connect(a))
        #expect(DisplayChoice.among([with(b, .paired), a]) == .connect(a))
    }

    @Test func asksWhenSeveralAreUnpaired() {
        #expect(DisplayChoice.among([b, a]) == .choose([a, b]))
    }

    @Test func holdingPlusPicksTheDisplay() {
        #expect(DisplayChoice.among([a, with(b, .asking)]) == .connect(with(b, .asking)))
        #expect(DisplayChoice.among([with(b, .asking), with(a, .asking)]) == .choose([with(a, .asking), with(b, .asking)]))
    }

    @Test func leavesOtherMacsDisplaysAlone() {
        #expect(DisplayChoice.among([with(a, .paired), with(b, .paired)]) == .allTaken)
    }

    @Test func readsTheAdvertisedState() {
        #expect(FoundDisplay.pairing(fromManufacturerData: nil) == .unpaired)
        #expect(FoundDisplay.pairing(fromManufacturerData: Data([0xFF, 0xFF, 0])) == .unpaired)
        #expect(FoundDisplay.pairing(fromManufacturerData: Data([0xFF, 0xFF, 1])) == .paired)
        #expect(FoundDisplay.pairing(fromManufacturerData: Data([0xFF, 0xFF, 2])) == .asking)
        #expect(FoundDisplay.pairing(fromManufacturerData: Data([0x4C, 0x00, 1])) == .unpaired)
    }
}
