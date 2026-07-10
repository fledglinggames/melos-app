import Foundation

struct AppSettings: Codable {
    var skipIntervalSeconds: Int
    var confirmClearQueue: Bool

    static let `default` = AppSettings(skipIntervalSeconds: 15, confirmClearQueue: true)
    static let skipIntervalOptions = [5, 10, 15, 30]

    enum CodingKeys: String, CodingKey {
        case skipIntervalSeconds
        case confirmClearQueue
    }

    init(skipIntervalSeconds: Int, confirmClearQueue: Bool) {
        self.skipIntervalSeconds = skipIntervalSeconds
        self.confirmClearQueue = confirmClearQueue
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.skipIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .skipIntervalSeconds) ?? AppSettings.default.skipIntervalSeconds
        self.confirmClearQueue = try c.decodeIfPresent(Bool.self, forKey: .confirmClearQueue) ?? AppSettings.default.confirmClearQueue
    }
}
