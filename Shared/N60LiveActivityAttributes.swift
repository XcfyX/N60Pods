import Foundation
import ActivityKit

struct N60LiveActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var leftBattery: Int?
        var rightBattery: Int?
        var caseBattery: Int?
        var mode: N60Protocol.ModeState
        var isConnected: Bool
        var isConversationMode: Bool

        var lowestBud: Int? {
            switch (leftBattery, rightBattery) {
            case let (l?, r?): return min(l, r)
            case let (l?, nil): return l
            case let (nil, r?): return r
            case (nil, nil): return nil
            }
        }
    }

    var deviceName: String
}
