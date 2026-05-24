import Foundation

// DTOs must match the Mac server exactly
struct DisplayInfo: Codable, Identifiable {
    var id: UInt32 { displayID }
    let displayID: UInt32
    let colorName: String
    let colorHex: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let isPrimary: Bool
}

struct StartResponse: Codable {
    let displays: [DisplayInfo]
}

struct DisplayPosition: Codable {
    let displayID: UInt32
    let x: Int32
    let y: Int32
}

struct ArrangeRequest: Codable {
    let displays: [DisplayPosition]
}

struct ArrangeResponse: Codable {
    let success: Bool
    let message: String
}
