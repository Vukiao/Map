import Foundation
import CoreLocation
import MapKit

enum TransportMode: String, CaseIterable, Codable, Identifiable {
    case scooter = "scooter"
    case car = "car"
    case walk = "walk"
    
    var id: String { rawValue }
    
    var title: String {
        switch self {
        case .scooter: return "Xe máy"
        case .car: return "Ô tô"
        case .walk: return "Đi bộ"
        }
    }
    
    var iconName: String {
        switch self {
        case .scooter: return "bicycle"
        case .car: return "car.fill"
        case .walk: return "figure.walk"
        }
    }
    
    var mkTransportType: MKDirectionsTransportType {
        switch self {
        case .scooter, .car: return .automobile
        case .walk: return .walking
        }
    }
}

enum MapDisplayMode: String, CaseIterable, Identifiable {
    case standard3D = "standard"
    case hybridTraffic = "hybrid"
    case satellite = "satellite"
    
    var id: String { rawValue }
    
    var title: String {
        switch self {
        case .standard3D: return "Bản đồ 3D"
        case .hybridTraffic: return "Vệ tinh + Giao thông"
        case .satellite: return "Ảnh vệ tinh"
        }
    }
    
    var iconName: String {
        switch self {
        case .standard3D: return "map.fill"
        case .hybridTraffic: return "globe.asia.australia.fill"
        case .satellite: return "camera.aperture"
        }
    }
}

enum PlaceCategory: String, Codable {
    case home
    case work
    case favorite
    case recent
    case parking
}

struct SavedPlace: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var category: PlaceCategory
    var note: String = ""
    var createdAt: Date = Date()
    
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum POICategory: String, CaseIterable, Identifiable {
    case gas = "Trạm xăng"
    case parking = "Bãi đỗ xe"
    case repair = "Sửa xe"
    case atm = "ATM"
    case coffee = "Quán cà phê"
    case food = "Nhà hàng"
    case hospital = "Bệnh viện"
    case store = "Cửa hàng tiện lợi"
    
    var id: String { rawValue }
    
    var shortLabel: String {
        switch self {
        case .gas: return "Cây xăng"
        case .parking: return "Đỗ xe"
        case .repair: return "Sửa xe"
        case .atm: return "ATM"
        case .coffee: return "Cà phê"
        case .food: return "Quán ăn"
        case .hospital: return "Y tế"
        case .store: return "Tiện lợi"
        }
    }
    
    var iconName: String {
        switch self {
        case .gas: return "fuelpump.fill"
        case .parking: return "parkingsign.circle.fill"
        case .repair: return "wrench.and.screwdriver.fill"
        case .atm: return "banknote.fill"
        case .coffee: return "cup.and.saucer.fill"
        case .food: return "fork.knife"
        case .hospital: return "cross.case.fill"
        case .store: return "basket.fill"
        }
    }
}

struct POIMapItem: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let distanceMeters: Double
    let category: POICategory
}

struct RouteOption: Identifiable {
    let id = UUID()
    let route: MKRoute
    let label: String
    let hasHighway: Bool
}

struct NavSettings: Codable, Equatable {
    var asciiNotificationMode: Bool = false
    var notifyDistanceStep: Double = 10.0
    var notifyMinInterval: Double = 2.5
    var notificationSound: Bool = false
    var hapticFeedback: Bool = true
    var voiceGuidance: Bool = true
    var speedLimitKmh: Int = 60
    var avoidHighwaysForScooter: Bool = true
    var autoReroute: Bool = true
}

struct TripStats {
    var startTime: Date? = nil
    var distanceTraveledMeters: Double = 0
    var maxSpeedKmh: Double = 0
    
    var averageSpeedKmh: Double {
        guard let start = startTime else { return 0 }
        let hours = Date().timeIntervalSince(start) / 3600.0
        guard hours > 0.002 else { return 0 }
        return (distanceTraveledMeters / 1000.0) / hours
    }
    
    var elapsedText: String {
        guard let start = startTime else { return "00:00" }
        let totalSec = max(0, Int(Date().timeIntervalSince(start)))
        let hrs = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let secs = totalSec % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

extension String {
    /// Chuyển chuỗi Tiếng Việt có dấu sang ASCII sạch không lỗi font cho màn hình phụ / BLE ANCS
    func toVietnameseASCII() -> String {
        let pre = self
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .replacingOccurrences(of: "•", with: "|")
            .replacingOccurrences(of: "→", with: "->")
        let folded = pre.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "vi_VN"))
        let chars = folded.unicodeScalars.map { scalar -> Character in
            if scalar.value >= 32 && scalar.value <= 126 {
                return Character(scalar)
            }
            return " "
        }
        var result = String(chars)
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
