import Foundation
import Testing
@testable import AiMeterCore

@Suite struct OldPairingsTests {
    @Test func countsOnlyThisDisplaysUnconnectedEntries() {
        let json = Data("""
        {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
         "device_connected":[{"AiMeter 169C":{"device_address":"C0:00:00:00:00:01"}}],
         "device_not_connected":[{"AiMeter 169C":{"device_address":"C0:00:00:00:00:02"}},
          {"AiMeter 4B20":{"device_address":"C0:00:00:00:00:03"}},
          {"AiMeter 169C":{"device_address":"C0:00:00:00:00:04"}},
          {"Headphones":{"device_address":"00:00:00:00:00:05"}}]}]}
        """.utf8)
        #expect(OldPairings.count(of: "AiMeter 169C", inProfile: json) == 2)
        #expect(OldPairings.count(of: "AiMeter 0000", inProfile: json) == 0)
    }

    @Test func noneWhenMacOSCantSay() {
        #expect(OldPairings.count(of: "AiMeter 169C", inProfile: Data()) == 0)
        #expect(OldPairings.count(of: "AiMeter 169C", inProfile: Data(#"{"SPBluetoothDataType":[{}]}"#.utf8)) == 0)
    }
}
