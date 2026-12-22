import Foundation
import Testing
@testable import AiMeterCore

/// The versions firmware/tools/version.py makes, as the panel shows them.
@Suite struct FirmwareVersionTests {
    private func version(_ s: String) -> FirmwareVersion? { FirmwareVersion(Data(s.utf8)) }

    @Test func release() throws {
        let v = try #require(version("0.2.0"))
        #expect(v.short == "0.2.0")
        #expect(v.description == "Firmware 0.2.0")
    }

    @Test func builtAfterARelease() throws {
        let v = try #require(version("0.2.0+3 (a1b2c3d)"))
        #expect(v.short == "0.2.0+3")
        #expect(v.description == "Firmware 0.2.0+3 (a1b2c3d): 3 changes after 0.2.0")
        #expect(version("0.2.0+1 (a1b2c3d)")?.description == "Firmware 0.2.0+1 (a1b2c3d): 1 change after 0.2.0")
    }

    @Test func beforeAnyRelease() throws {
        let v = try #require(version("dev (a1b2c3d)"))
        #expect(v.short == "dev")
        #expect(v.description == "Firmware dev (a1b2c3d)")
    }

    @Test func nothingUsable() {
        #expect(FirmwareVersion(nil) == nil)
        #expect(version("") == nil)
        #expect(version(String(repeating: "9", count: 65)) == nil)
        #expect(FirmwareVersion(Data([0xff, 0xfe])) == nil)
    }
}
