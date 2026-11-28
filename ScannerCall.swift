import SwiftUI

enum CountyFilter: String, CaseIterable, Identifiable, Codable {
    case all = "All"
    case covington = "Covington"
    case coffee = "Coffee"

    var id: String { rawValue }
}

enum AgencyFilter: String, CaseIterable, Identifiable, Codable {
    case all = "All"
    case sheriff = "Sheriff"
    case police = "Police"
    case fire = "Fire"
    case ems = "EMS"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .all: return "dot.radiowaves.left.and.right"
        case .sheriff: return "shield.fill"
        case .police: return "car.fill"
        case .fire: return "flame.fill"
        case .ems: return "cross.case.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .all: return Color(red: 0.95, green: 0.62, blue: 0.15)
        case .sheriff: return Color(red: 0.92, green: 0.72, blue: 0.22)
        case .police: return Color(red: 0.25, green: 0.56, blue: 0.98)
        case .fire: return Color(red: 0.95, green: 0.34, blue: 0.24)
        case .ems: return Color(red: 0.20, green: 0.78, blue: 0.52)
        }
    }
}

struct ScannerCall: Identifiable, Equatable, Hashable {
    let id: String
    let audioURL: URL
    let agency: String
    let county: String
    let summary: String
    let transcript: String
    let timestamp: Date
    var duration: Double?

    var agencyCategory: AgencyFilter {
        let combined = "\(agency) \(summary)".lowercased()
        if combined.contains("sheriff") || combined.contains("so ") || combined.contains("ccso") {
            return .sheriff
        }
        if combined.contains("fire") || combined.contains("vfd") || combined.contains("rescue") {
            return .fire
        }
        if combined.contains("ems") || combined.contains("ambul") || combined.contains("medic") || combined.contains("medical") {
            return .ems
        }
        if combined.contains("police") || combined.contains("pd") || combined.contains("trooper") || combined.contains("ale") {
            return .police
        }
        return .all
    }

    var countyCategory: CountyFilter {
        let combined = "\(county) \(agency) \(summary)".lowercased()
        if combined.contains("covington") || combined.contains("andalusia") || combined.contains("opp") || combined.contains("florala") || combined.contains("red level") || combined.contains("lockhart") {
            return .covington
        }
        if combined.contains("coffee") || combined.contains("enterprise") || combined.contains("elba") || combined.contains("new brockton") || combined.contains("kinston") {
            return .coffee
        }
        return .all
    }

    func matches(county: CountyFilter, agency: AgencyFilter) -> Bool {
        let countyOK = (county == .all) || (countyCategory == county) || (countyCategory == .all)
        let agencyOK = (agency == .all) || (agencyCategory == agency)
        return countyOK && agencyOK
    }

    var displayAgency: String {
        agency.isEmpty ? "Scanner Dispatch" : agency
    }

    var displaySummary: String {
        if !summary.isEmpty { return summary }
        if !transcript.isEmpty { return String(transcript.prefix(90)) }
        return "Live Radio Transmission"
    }

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: timestamp)
    }
}
