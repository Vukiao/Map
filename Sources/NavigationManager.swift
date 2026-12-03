import Foundation
import Combine
import CoreLocation
import MapKit
import UserNotifications
import AVFoundation
import UIKit

class NavigationManager: NSObject, ObservableObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate, MKLocalSearchCompleterDelegate {
    private let locationManager = CLLocationManager()
    private let searchCompleter = MKLocalSearchCompleter()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private let geocoder = CLGeocoder()
    
    // MARK: - Vị trí, Tốc độ & Cảm biến
    @Published var userLocation: CLLocation?
    @Published var userHeading: Double = 0
    @Published var currentSpeedKmh: Double = 0
    @Published var altitudeMeters: Double = 0
    @Published var gpsAccuracyMeters: Double = 0
    @Published var currentStreetName: String = "Đang xác định vị trí..."
    
    // MARK: - Tìm kiếm & Tiện ích quanh đây
    @Published var searchCompletions: [MKLocalSearchCompletion] = []
    @Published var poiResults: [POIMapItem] = []
    @Published var selectedPOICategory: POICategory? = nil
    @Published var isSearchingPOI: Bool = false
    
    // MARK: - Lưu trữ Địa điểm & Gửi xe
    @Published var savedPlaces: [SavedPlace] = []
    @Published var parkedLocation: SavedPlace? = nil
    
    // MARK: - Lộ trình & Điều hướng
    @Published var transportMode: TransportMode = .scooter
    @Published var routeOptions: [RouteOption] = []
    @Published var selectedRouteID: UUID? = nil
    @Published var route: MKRoute? = nil
    @Published var destinationCoordinate: CLLocationCoordinate2D? = nil
    @Published var destinationName: String = "Điểm đến"
    @Published var destinationSubtitle: String = ""
    
    @Published var isCalculatingRoute: Bool = false
    @Published var isPreviewingRoute: Bool = false
    @Published var isNavigating: Bool = false
    @Published var isSimulating: Bool = false
    @Published var simulationSpeedMultiplier: Double = 1.0
    @Published var simulatedCoordinate: CLLocationCoordinate2D? = nil
    
    // MARK: - Chỉ dẫn từng bước
    @Published var steps: [MKRoute.Step] = []
    @Published var currentStepIndex: Int = 0
    @Published var currentInstruction: String = "Đi thẳng theo lộ trình"
    @Published var nextSubInstruction: String = ""
    @Published var distanceToNextTurn: Double = 0
    @Published var stepTotalDistance: Double = 100
    @Published var remainingDistance: Double = 0
    @Published var remainingTime: TimeInterval = 0
    @Published var tripStats = TripStats()
    
    // MARK: - Cài đặt & Quyền hệ thống
    @Published var settings: NavSettings = NavSettings() {
        didSet { saveSettings() }
    }
    @Published var notificationAuthorized: Bool = true
    @Published var locationStatus: CLAuthorizationStatus = .notDetermined
    @Published var cameraFitTrigger: Int = 0
    @Published var statusBannerMessage: String? = nil
    
    // Biến nội bộ
    private var minDistanceSeenForStep: Double = .greatestFiniteMagnitude
    private var lastNotifiedDistance: Double = -1
    private var lastNotifyTime: Date = .distantPast
    private var lastGeocodeTime: Date = .distantPast
    private var lastRawLocation: CLLocation? = nil
    private var offRouteStrikeCount: Int = 0
    private var lastRerouteTime: Date = .distantPast
    private var spokenMilestones: Set<String> = []
    
    // Mô phỏng chạy thử
    private var simulationTimer: Timer? = nil
    private var simCoordinates: [CLLocationCoordinate2D] = []
    private var simSegmentIndex: Int = 0
    private var simSegmentProgress: Double = 0
    
    private let settingsKey = "MapNavPro_Settings_v3"
    private let placesKey = "MapNavPro_SavedPlaces_v3"
    private let parkingKey = "MapNavPro_Parking_v3"
    
    override init() {
        super.init()
        loadPersistedData()
        setupSearchCompleter()
        setupNotificationDelegate()
        setupLocation()
        refreshNotificationStatus()
    }
    
    // MARK: - Lưu / Đọc dữ liệu UserDefaults
    private func loadPersistedData() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(NavSettings.self, from: data) {
            self.settings = decoded
        }
        if let data = UserDefaults.standard.data(forKey: placesKey),
           let decoded = try? JSONDecoder().decode([SavedPlace].self, from: data) {
            self.savedPlaces = decoded
        }
        if let data = UserDefaults.standard.data(forKey: parkingKey),
           let decoded = try? JSONDecoder().decode(SavedPlace.self, from: data) {
            self.parkedLocation = decoded
        }
    }
    
    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }
    
    private func persistPlaces() {
        if let data = try? JSONEncoder().encode(savedPlaces) {
            UserDefaults.standard.set(data, forKey: placesKey)
        }
    }
    
    // MARK: - Thiết lập GPS, Thông báo & Âm thanh nền
    private func setupSearchCompleter() {
        searchCompleter.delegate = self
        searchCompleter.resultTypes = [.pointOfInterest, .address]
    }
    
    private func setupNotificationDelegate() {
        UNUserNotificationCenter.current().delegate = self
    }
    
    private func setupLocation() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 3
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.activityType = .automotiveNavigation
        
        let status = locationManager.authorizationStatus
        self.locationStatus = status
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            locationManager.requestAlwaysAuthorization()
            locationManager.startUpdatingLocation()
            locationManager.startUpdatingHeading()
            requestNotificationPermission()
        } else if status == .authorizedAlways {
            locationManager.startUpdatingLocation()
            locationManager.startUpdatingHeading()
            requestNotificationPermission()
        }
    }
    
    private func configureAudioSessionIfNeeded() {
        guard settings.voiceGuidance else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .voicePrompt, options: [.mixWithOthers, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            // Bỏ qua nếu thiết bị đang bận cuộc gọi
        }
    }
    
    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.notificationAuthorized = granted
            }
        }
    }
    
    func refreshNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.notificationAuthorized = (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
            }
        }
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if settings.notificationSound {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([.banner, .list])
        }
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        DispatchQueue.main.async {
            self.locationStatus = status
        }
        if status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
            requestNotificationPermission()
        } else if status == .authorizedAlways {
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
            requestNotificationPermission()
        }
    }
    
    private func enableBackgroundLocationSafely(_ enabled: Bool) {
        let status = locationManager.authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse else { return }
        if let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String],
           modes.contains("location") {
            locationManager.allowsBackgroundLocationUpdates = enabled
            locationManager.showsBackgroundLocationIndicator = enabled
        }
    }
    
    // MARK: - Quản lý Địa điểm yêu thích, Lịch sử & Vị trí Gửi xe
    var homePlace: SavedPlace? {
        savedPlaces.first { $0.category == .home }
    }
    
    var workPlace: SavedPlace? {
        savedPlaces.first { $0.category == .work }
    }
    
    var favoritePlaces: [SavedPlace] {
        savedPlaces.filter { $0.category == .favorite }
    }
    
    var recentPlaces: [SavedPlace] {
        savedPlaces.filter { $0.category == .recent }
    }
    
    func savePlace(name: String, subtitle: String, coordinate: CLLocationCoordinate2D, category: PlaceCategory) {
        if category == .home || category == .work {
            savedPlaces.removeAll { $0.category == category }
        } else if category == .recent {
            savedPlaces.removeAll { $0.category == .recent && $0.name.lowercased() == name.lowercased() }
        }
        let item = SavedPlace(
            name: name,
            subtitle: subtitle,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            category: category
        )
        savedPlaces.insert(item, at: 0)
        if savedPlaces.filter({ $0.category == .recent }).count > 12 {
            if let lastRecentIdx = savedPlaces.lastIndex(where: { $0.category == .recent }) {
                savedPlaces.remove(at: lastRecentIdx)
            }
        }
        persistPlaces()
        showToast(category == .recent ? nil : "Đã lưu \(name)")
    }
    
    func deletePlace(_ place: SavedPlace) {
        savedPlaces.removeAll { $0.id == place.id }
        persistPlaces()
    }
    
    func clearRecents() {
        savedPlaces.removeAll { $0.category == .recent }
        persistPlaces()
    }
    
    func isDestinationFavorited() -> Bool {
        guard let dest = destinationCoordinate else { return false }
        return favoritePlaces.contains {
            abs($0.latitude - dest.latitude) < 0.0005 && abs($0.longitude - dest.longitude) < 0.0005
        }
    }
    
    func toggleFavoriteCurrentDestination() {
        guard let dest = destinationCoordinate else { return }
        if let existing = favoritePlaces.first(where: {
            abs($0.latitude - dest.latitude) < 0.0005 && abs($0.longitude - dest.longitude) < 0.0005
        }) {
            deletePlace(existing)
            showToast("Đã xóa khỏi Yêu thích")
        } else {
            savePlace(name: destinationName, subtitle: destinationSubtitle, coordinate: dest, category: .favorite)
        }
    }
    
    func saveCurrentParkingSpot(note: String = "") {
        guard let loc = userLocation ?? locationManager.location else {
            showToast("Chưa lấy được tín hiệu GPS hiện tại")
            return
        }
        let place = SavedPlace(
            name: "Vị trí gửi xe",
            subtitle: currentStreetName,
            latitude: loc.coordinate.latitude,
            longitude: loc.coordinate.longitude,
            category: .parking,
            note: note
        )
        self.parkedLocation = place
        if let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: parkingKey)
        }
        triggerHaptic(.success)
        showToast("Đã ghim vị trí gửi xe tại \(currentStreetName)")
    }
    
    func clearParkingSpot() {
        self.parkedLocation = nil
        UserDefaults.standard.removeObject(forKey: parkingKey)
        showToast("Đã xóa ghim gửi xe")
    }
    
    func navigateToParkedSpot() {
        guard let parked = parkedLocation else { return }
        transportMode = .walk
        previewRoute(to: parked.coordinate, name: "Xe đã gửi", subtitle: parked.subtitle)
    }
    
    func shareLocationText() -> String {
        guard let loc = userLocation ?? locationManager.location else {
            return "Chưa xác định được tọa độ GPS."
        }
        let lat = String(format: "%.6f", loc.coordinate.latitude)
        let lon = String(format: "%.6f", loc.coordinate.longitude)
        return "\(currentStreetName)\nTọa độ: \(lat), \(lon)\nApple Maps: https://maps.apple.com/?ll=\(lat),\(lon)\nGoogle Maps: https://maps.google.com/?q=\(lat),\(lon)"
    }
    
    // MARK: - Tìm kiếm Địa điểm & Tiện ích Xung quanh (POI)
    func updateSearchQuery(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            searchCompletions = []
        } else {
            if let loc = userLocation {
                searchCompleter.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 25000, longitudinalMeters: 25000)
            }
            searchCompleter.queryFragment = trimmed
        }
    }
    
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        DispatchQueue.main.async {
            self.searchCompletions = Array(completer.results.prefix(8))
        }
    }
    
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
    
    func selectCompletion(_ completion: MKLocalSearchCompletion) {
        let request = MKLocalSearch.Request(completion: completion)
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self = self, let item = response?.mapItems.first else { return }
            DispatchQueue.main.async {
                self.searchCompletions = []
                let title = item.name ?? completion.title
                let sub = completion.subtitle.isEmpty ? (item.placemark.title ?? "") : completion.subtitle
                self.savePlace(name: title, subtitle: sub, coordinate: item.placemark.coordinate, category: .recent)
                self.previewRoute(to: item.placemark.coordinate, name: title, subtitle: sub)
            }
        }
    }
    
    func searchFirstMatch(query: String) {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let loc = userLocation {
            request.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 30000, longitudinalMeters: 30000)
        }
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self = self, let item = response?.mapItems.first else { return }
            DispatchQueue.main.async {
                self.searchCompletions = []
                let title = item.name ?? query
                let sub = item.placemark.title ?? ""
                self.savePlace(name: title, subtitle: sub, coordinate: item.placemark.coordinate, category: .recent)
                self.previewRoute(to: item.placemark.coordinate, name: title, subtitle: sub)
            }
        }
    }
    
    func searchNearbyPOI(category: POICategory) {
        if selectedPOICategory == category {
            selectedPOICategory = nil
            poiResults = []
            return
        }
        guard let loc = userLocation ?? locationManager.location else {
            showToast("Đang lấy tín hiệu GPS...")
            return
        }
        selectedPOICategory = category
        isSearchingPOI = true
        
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = category.rawValue
        request.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 8000, longitudinalMeters: 8000)
        
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self = self else { return }
            let items = (response?.mapItems ?? []).compactMap { item -> POIMapItem? in
                let coord = item.placemark.coordinate
                let dist = loc.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude))
                return POIMapItem(
                    name: item.name ?? category.shortLabel,
                    subtitle: item.placemark.title ?? "",
                    coordinate: coord,
                    distanceMeters: dist,
                    category: category
                )
            }.sorted { $0.distanceMeters < $1.distanceMeters }
            
            DispatchQueue.main.async {
                self.isSearchingPOI = false
                self.poiResults = Array(items.prefix(12))
                self.cameraFitTrigger += 1
                if self.poiResults.isEmpty {
                    self.showToast("Không tìm thấy \(category.shortLabel) gần đây")
                }
            }
        }
    }
    
    func clearPOIResults() {
        selectedPOICategory = nil
        poiResults = []
    }
    
    func selectCustomPin(coordinate: CLLocationCoordinate2D) {
        let coordString = String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
        previewRoute(to: coordinate, name: "Điểm đã ghim", subtitle: coordString)
        
        CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) { [weak self] placemarks, _ in
            guard let self = self, let place = placemarks?.first else { return }
            DispatchQueue.main.async {
                if let name = place.name ?? place.thoroughfare {
                    self.destinationName = name
                }
                let parts = [place.subLocality, place.locality, place.administrativeArea].compactMap { $0 }
                if !parts.isEmpty {
                    self.destinationSubtitle = parts.joined(separator: ", ")
                }
            }
        }
    }
    
    // MARK: - Tính toán Đa Lộ Trình (Multi-Route)
    func previewRoute(to destination: CLLocationCoordinate2D, name: String, subtitle: String = "") {
        stopSimulationTimer()
        self.destinationCoordinate = destination
        self.destinationName = name
        self.destinationSubtitle = subtitle
        self.poiResults = []
        self.selectedPOICategory = nil
        
        guard let sourceCoord = locationManager.location?.coordinate ?? userLocation?.coordinate else {
            locationManager.requestWhenInUseAuthorization()
            locationManager.startUpdatingLocation()
            showToast("Đang chờ vị trí GPS...")
            return
        }
        
        isCalculatingRoute = true
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: sourceCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = transportMode.mkTransportType
        request.requestsAlternateRoutes = true
        
        MKDirections(request: request).calculate { [weak self] response, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.isCalculatingRoute = false
                guard var rawRoutes = response?.routes, !rawRoutes.isEmpty else {
                    self.showToast("Không tìm được đường đi tới địa điểm này")
                    return
                }
                
                // Khi chọn Xe máy + Tránh cao tốc: ưu tiên đưa lộ trình nội đô lên đầu
                if self.transportMode == .scooter && self.settings.avoidHighwaysForScooter {
                    rawRoutes.sort { r1, r2 in
                        let h1 = self.routeContainsHighway(r1)
                        let h2 = self.routeContainsHighway(r2)
                        if h1 != h2 { return !h1 }
                        return r1.expectedTravelTime < r2.expectedTravelTime
                    }
                }
                
                let options: [RouteOption] = rawRoutes.enumerated().map { idx, r in
                    let highway = self.routeContainsHighway(r)
                    let tag: String
                    if idx == 0 {
                        tag = (self.transportMode == .scooter && !highway) ? "Tối ưu xe máy" : "Nhanh nhất"
                    } else {
                        tag = r.name.isEmpty ? "Tuyến \(idx + 1)" : r.name
                    }
                    return RouteOption(route: r, label: tag, hasHighway: highway)
                }
                
                self.routeOptions = options
                if let first = options.first {
                    self.applySelectedRoute(first)
                }
                self.isPreviewingRoute = true
                self.isNavigating = false
                self.cameraFitTrigger += 1
            }
        }
    }
    
    func recalculatePreviewForMode(_ mode: TransportMode) {
        self.transportMode = mode
        if let dest = destinationCoordinate {
            previewRoute(to: dest, name: destinationName, subtitle: destinationSubtitle)
        }
    }
    
    func applySelectedRoute(_ option: RouteOption) {
        self.selectedRouteID = option.id
        self.route = option.route
        self.steps = option.route.steps.filter { !$0.instructions.isEmpty }
        self.remainingDistance = option.route.distance
        self.remainingTime = option.route.expectedTravelTime
    }
    
    private func routeContainsHighway(_ route: MKRoute) -> Bool {
        let joined = (route.name + " " + route.steps.map { $0.instructions }.joined(separator: " ")).lowercased()
        let keywords = ["cao tốc", "đct", "ct0", "ct1", "ct2", "ct3", "vành đai 3 trên cao", "expressway", "freeway"]
        return keywords.contains { joined.contains($0) }
    }
    
    // MARK: - Bắt đầu Dẫn đường Thực tế & Mô phỏng Chạy thử
    func startNavigation(simulate: Bool = false) {
        guard let activeRoute = self.route else { return }
        requestNotificationPermission()
        configureAudioSessionIfNeeded()
        
        self.steps = activeRoute.steps.filter { !$0.instructions.isEmpty }
        self.currentStepIndex = 0
        self.minDistanceSeenForStep = .greatestFiniteMagnitude
        self.lastNotifiedDistance = -1
        self.lastNotifyTime = .distantPast
        self.offRouteStrikeCount = 0
        self.spokenMilestones.removeAll()
        self.tripStats = TripStats(startTime: Date(), distanceTraveledMeters: 0, maxSpeedKmh: 0)
        
        self.isPreviewingRoute = false
        self.isNavigating = true
        self.isSimulating = simulate
        
        // Giữ GPS nền hoạt động liên tục ngay cả khi khóa màn hình iPhone
        locationManager.distanceFilter = simulate ? kCLDistanceFilterNone : 3
        enableBackgroundLocationSafely(true)
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()
        
        if simulate {
            startSimulationAlongRoute(activeRoute)
        } else {
            stopSimulationTimer()
            if let loc = userLocation ?? locationManager.location {
                evaluateProgress(at: loc, forceNotify: true)
            }
        }
        
        if settings.voiceGuidance {
            let startSpeech = simulate ? "Bắt đầu mô phỏng dẫn đường tới \(destinationName)" : "Bắt đầu dẫn đường tới \(destinationName)"
            speakVietnamese(startSpeech)
        }
    }
    
    func stopNavigation() {
        stopSimulationTimer()
        isNavigating = false
        isPreviewingRoute = false
        isSimulating = false
        simulatedCoordinate = nil
        route = nil
        routeOptions = []
        steps = []
        destinationCoordinate = nil
        locationManager.distanceFilter = 5
        enableBackgroundLocationSafely(false)
        speechSynthesizer.stopSpeaking(at: .immediate)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["nav_step"])
    }
    
    func cycleSimulationSpeed() {
        if simulationSpeedMultiplier == 1.0 {
            simulationSpeedMultiplier = 2.0
        } else if simulationSpeedMultiplier == 2.0 {
            simulationSpeedMultiplier = 4.0
        } else {
            simulationSpeedMultiplier = 1.0
        }
        showToast("Tốc độ mô phỏng: \(Int(simulationSpeedMultiplier))x")
    }
    
    private func startSimulationAlongRoute(_ route: MKRoute) {
        stopSimulationTimer()
        let count = route.polyline.pointCount
        guard count >= 2 else { return }
        let pts = route.polyline.points()
        var coords: [CLLocationCoordinate2D] = []
        coords.reserveCapacity(count)
        for i in 0..<count {
            coords.append(pts[i].coordinate)
        }
        self.simCoordinates = coords
        self.simSegmentIndex = 0
        self.simSegmentProgress = 0
        self.simulatedCoordinate = coords[0]
        
        let startLoc = CLLocation(latitude: coords[0].latitude, longitude: coords[0].longitude)
        evaluateProgress(at: startLoc, forceNotify: true)
        
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickSimulation()
        }
    }
    
    private func tickSimulation() {
        guard isNavigating, isSimulating, simSegmentIndex < simCoordinates.count - 1 else {
            if isSimulating {
                showToast("Đã hoàn thành mô phỏng tới đích!")
                stopNavigation()
            }
            return
        }
        
        let baseSpeedMetersPerSec = 12.5 * simulationSpeedMultiplier // ~45 km/h * hệ số
        var metersToAdvance = baseSpeedMetersPerSec
        
        while metersToAdvance > 0 && simSegmentIndex < simCoordinates.count - 1 {
            let c1 = simCoordinates[simSegmentIndex]
            let c2 = simCoordinates[simSegmentIndex + 1]
            let l1 = CLLocation(latitude: c1.latitude, longitude: c1.longitude)
            let l2 = CLLocation(latitude: c2.latitude, longitude: c2.longitude)
            let segLen = max(0.5, l1.distance(from: l2))
            let remainingInSeg = segLen * (1.0 - simSegmentProgress)
            
            if metersToAdvance < remainingInSeg {
                simSegmentProgress += metersToAdvance / segLen
                metersToAdvance = 0
            } else {
                metersToAdvance -= remainingInSeg
                simSegmentIndex += 1
                simSegmentProgress = 0
            }
        }
        
        let idx = min(simSegmentIndex, simCoordinates.count - 1)
        let nextIdx = min(idx + 1, simCoordinates.count - 1)
        let a = simCoordinates[idx]
        let b = simCoordinates[nextIdx]
        let lat = a.latitude + (b.latitude - a.latitude) * simSegmentProgress
        let lon = a.longitude + (b.longitude - a.longitude) * simSegmentProgress
        let newCoord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        
        let bearing = Self.calculateBearing(from: a, to: b)
        self.userHeading = bearing
        self.currentSpeedKmh = baseSpeedMetersPerSec * 3.6
        self.simulatedCoordinate = newCoord
        self.tripStats.distanceTraveledMeters += baseSpeedMetersPerSec
        self.tripStats.maxSpeedKmh = max(self.tripStats.maxSpeedKmh, self.currentSpeedKmh)
        
        let simLoc = CLLocation(
            coordinate: newCoord,
            altitude: altitudeMeters,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            course: bearing,
            speed: baseSpeedMetersPerSec,
            timestamp: Date()
        )
        self.userLocation = simLoc
        evaluateProgress(at: simLoc, forceNotify: false)
    }
    
    private func stopSimulationTimer() {
        simulationTimer?.invalidate()
        simulationTimer = nil
    }
    
    // MARK: - Cập nhật Vị trí GPS Thực tế
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        
        // Khi đang chạy chế độ Mô phỏng: vẫn giữ callback để iOS không ngủ đông khi tắt màn hình
        if isSimulating {
            return
        }
        
        DispatchQueue.main.async {
            if let prev = self.lastRawLocation, self.isNavigating {
                let delta = latest.distance(from: prev)
                if delta > 1 && delta < 250 {
                    self.tripStats.distanceTraveledMeters += delta
                }
            }
            self.lastRawLocation = latest
            self.userLocation = latest
            self.altitudeMeters = latest.altitude
            self.gpsAccuracyMeters = max(0, latest.horizontalAccuracy)
            
            let rawKmh = latest.speed >= 0 ? latest.speed * 3.6 : 0
            self.currentSpeedKmh = rawKmh < 1.5 ? 0 : rawKmh
            if self.isNavigating {
                self.tripStats.maxSpeedKmh = max(self.tripStats.maxSpeedKmh, self.currentSpeedKmh)
            }
            if latest.course >= 0 && self.currentSpeedKmh > 4 {
                self.userHeading = latest.course
            }
            
            self.reverseGeocodeCurrentStreetIfNeeded(latest)
            
            if self.isNavigating {
                self.evaluateProgress(at: latest, forceNotify: false)
            }
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard !isSimulating else { return }
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        DispatchQueue.main.async {
            if self.currentSpeedKmh <= 4 {
                self.userHeading = heading
            }
        }
    }
    
    private func reverseGeocodeCurrentStreetIfNeeded(_ location: CLLocation) {
        let now = Date()
        guard now.timeIntervalSince(lastGeocodeTime) >= 12.0 else { return }
        lastGeocodeTime = now
        
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            guard let self = self, let place = placemarks?.first else { return }
            let street = place.thoroughfare ?? place.name
            let district = place.subAdministrativeArea ?? place.locality
            let display = [street, district].compactMap { $0 }.joined(separator: ", ")
            if !display.isEmpty {
                DispatchQueue.main.async {
                    self.currentStreetName = display
                }
            }
        }
    }
    
    // MARK: - Đánh giá Chặng rẽ, Tự động Tìm lại đường & Bắn Thông báo Nền
    private func evaluateProgress(at currentLoc: CLLocation, forceNotify: Bool) {
        guard isNavigating else { return }
        
        // 1. Kiểm tra chệch lộ trình (Auto-Reroute) khi đi thực tế
        if !isSimulating && settings.autoReroute, let poly = route?.polyline {
            let offDist = Self.distanceToPolylineMeters(location: currentLoc, polyline: poly)
            if offDist > 65 {
                offRouteStrikeCount += 1
                if offRouteStrikeCount >= 3 && Date().timeIntervalSince(lastRerouteTime) > 15 {
                    offRouteStrikeCount = 0
                    lastRerouteTime = Date()
                    rerouteAutomatically(from: currentLoc.coordinate)
                    return
                }
            } else {
                offRouteStrikeCount = 0
            }
        }
        
        // 2. Tính tổng quãng đường & thời gian còn lại
        if let dest = destinationCoordinate {
            let directLeft = currentLoc.distance(from: CLLocation(latitude: dest.latitude, longitude: dest.longitude))
            if let r = route, r.distance > 0 {
                let stepsRemainingDist = steps.dropFirst(min(currentStepIndex + 1, steps.count)).reduce(0.0) { $0 + $1.distance }
                self.remainingDistance = max(directLeft, stepsRemainingDist + distanceToNextTurn)
                let ratio = min(1.2, self.remainingDistance / max(1.0, r.distance))
                self.remainingTime = max(15, r.expectedTravelTime * ratio)
            } else {
                self.remainingDistance = directLeft
            }
        }
        
        // 3. Nếu đang ở chặng cuối cùng về đích
        if steps.isEmpty || currentStepIndex >= steps.count - 1 {
            let destCoord = destinationCoordinate ?? steps.last?.polyline.coordinate ?? currentLoc.coordinate
            let distToEnd = currentLoc.distance(from: CLLocation(latitude: destCoord.latitude, longitude: destCoord.longitude))
            self.distanceToNextTurn = distToEnd
            self.stepTotalDistance = max(stepTotalDistance, distToEnd)
            self.currentInstruction = "Đến \(destinationName)"
            self.nextSubInstruction = destinationSubtitle
            
            sendNavigationNotification(distance: distToEnd, instruction: currentInstruction, nextHint: "", force: forceNotify)
            checkVoiceMilestones(stepIdx: currentStepIndex, distance: distToEnd, instruction: currentInstruction)
            
            if distToEnd < 18 {
                triggerHaptic(.success)
                speakVietnamese("Bạn đã đến \(destinationName)")
                sendArrivalNotification()
                stopNavigation()
            }
            return
        }
        
        // 4. Tính khoảng cách tới điểm rẽ tiếp theo
        let nextStep = steps[currentStepIndex + 1]
        let turnCoord: CLLocationCoordinate2D
        if nextStep.polyline.pointCount > 0 {
            turnCoord = nextStep.polyline.points()[0].coordinate
        } else {
            turnCoord = nextStep.polyline.coordinate
        }
        
        let distance = currentLoc.distance(from: CLLocation(latitude: turnCoord.latitude, longitude: turnCoord.longitude))
        self.distanceToNextTurn = distance
        self.stepTotalDistance = max(steps[currentStepIndex].distance, distance, 50)
        self.currentInstruction = nextStep.instructions
        
        if currentStepIndex + 2 < steps.count {
            self.nextSubInstruction = steps[currentStepIndex + 2].instructions
        } else {
            self.nextSubInstruction = "Đến \(destinationName)"
        }
        
        minDistanceSeenForStep = min(minDistanceSeenForStep, distance)
        
        // Chuyển sang bước kế tiếp khi < 22m HOẶC đã đi lướt qua ngã rẽ (< 45m rồi xa dần)
        let passedIntersection = (minDistanceSeenForStep < 42 && distance > minDistanceSeenForStep + 14)
        if distance < 22 || passedIntersection {
            currentStepIndex += 1
            minDistanceSeenForStep = .greatestFiniteMagnitude
            lastNotifiedDistance = -1
            if settings.hapticFeedback {
                triggerHaptic(.warning)
            }
            evaluateProgress(at: currentLoc, forceNotify: true)
            return
        }
        
        checkVoiceMilestones(stepIdx: currentStepIndex + 1, distance: distance, instruction: nextStep.instructions)
        sendNavigationNotification(distance: distance, instruction: nextStep.instructions, nextHint: nextSubInstruction, force: forceNotify)
    }
    
    private func rerouteAutomatically(from currentCoord: CLLocationCoordinate2D) {
        guard let dest = destinationCoordinate else { return }
        showToast("Đang tính lại lộ trình mới...")
        speakVietnamese("Đang tính lại lộ trình")
        
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: currentCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: dest))
        request.transportType = transportMode.mkTransportType
        
        MKDirections(request: request).calculate { [weak self] response, _ in
            guard let self = self, let newRoute = response?.routes.first else { return }
            DispatchQueue.main.async {
                self.route = newRoute
                self.steps = newRoute.steps.filter { !$0.instructions.isEmpty }
                self.currentStepIndex = 0
                self.minDistanceSeenForStep = .greatestFiniteMagnitude
                self.lastNotifiedDistance = -1
                self.spokenMilestones.removeAll()
                if let loc = self.userLocation {
                    self.evaluateProgress(at: loc, forceNotify: true)
                }
            }
        }
    }
    
    // MARK: - Đẩy Thông báo Nền & Test Màn hình khóa (Lock Screen / BLE ANCS)
    private func sendNavigationNotification(distance: Double, instruction: String, nextHint: String, force: Bool) {
        let now = Date()
        let distanceDelta = abs(distance - lastNotifiedDistance)
        
        guard force || lastNotifiedDistance < 0 ||
              (distanceDelta >= settings.notifyDistanceStep && now.timeIntervalSince(lastNotifyTime) >= settings.notifyMinInterval) else {
            return
        }
        
        lastNotifiedDistance = distance
        lastNotifyTime = now
        
        let distText = formatDistance(distance)
        let shortTurn = shortManeuverTitle(from: instruction)
        let etaText = arrivalTimeString()
        let remText = formatDistance(remainingDistance)
        let bar = progressBarText(distance: distance, total: stepTotalDistance)
        
        var titleStr = "[\(distText)] \(shortTurn)"
        var subtitleStr = "Còn \(remText) | Đến \(etaText)"
        if currentSpeedKmh >= 3 {
            subtitleStr += " | \(Int(currentSpeedKmh)) km/h"
        }
        var bodyStr = "\(bar) \(instruction)"
        if !nextHint.isEmpty {
            bodyStr += "\nTiếp: \(nextHint)"
        }
        
        if settings.asciiNotificationMode {
            titleStr = titleStr.toVietnameseASCII()
            subtitleStr = subtitleStr.toVietnameseASCII()
            bodyStr = bodyStr.toVietnameseASCII()
        }
        
        let content = UNMutableNotificationContent()
        content.title = titleStr
        content.subtitle = subtitleStr
        content.body = bodyStr
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
        }
        if force && settings.notificationSound {
            content.sound = .default
        }
        
        let request = UNNotificationRequest(identifier: "nav_step", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    private func sendArrivalNotification() {
        let content = UNMutableNotificationContent()
        let rawTitle = "Đã đến nơi | \(destinationName)"
        let rawBody = "Quãng đường đã đi: \(formatDistance(tripStats.distanceTraveledMeters)) trong \(tripStats.elapsedText)"
        content.title = settings.asciiNotificationMode ? rawTitle.toVietnameseASCII() : rawTitle
        content.body = settings.asciiNotificationMode ? rawBody.toVietnameseASCII() : rawBody
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: "nav_step", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    func sendImmediateTestNotification() {
        requestNotificationPermission()
        let rawTitle = "[120 m] Rẽ phải"
        let rawSub = "Còn 2.4 km | Đến 15:30 | 42 km/h"
        let rawBody = "[######----] Rẽ phải vào Đường Nguyễn Trãi\nTiếp: Đi thẳng 800 m"
        
        let content = UNMutableNotificationContent()
        content.title = settings.asciiNotificationMode ? rawTitle.toVietnameseASCII() : rawTitle
        content.subtitle = settings.asciiNotificationMode ? rawSub.toVietnameseASCII() : rawSub
        content.body = settings.asciiNotificationMode ? rawBody.toVietnameseASCII() : rawBody
        content.sound = .default
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
        }
        
        let req = UNNotificationRequest(identifier: "nav_step", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
        showToast("Đã bắn thông báo thử nghiệm!")
    }
    
    /// Hẹn chuỗi 3 thông báo đếm lùi sau 5 giây để người dùng tắt màn hình kiểm tra trực tiếp
    func scheduleLockScreenCountdownTest() {
        requestNotificationPermission()
        let samples: [(TimeInterval, String, String)] = [
            (5, "[200 m] Sắp rẽ trái", "[####------] Chuẩn bị rẽ trái vào Đại lộ Thăng Long"),
            (9, "[80 m] Rẽ trái", "[########--] Giảm tốc độ, rẽ trái tại ngã tư phía trước"),
            (13, "[15 m] Rẽ trái ngay", "[##########] Đang vào làn rẽ trái | Tiếp: Đi thẳng 1.2 km")
        ]
        
        for (idx, sample) in samples.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = settings.asciiNotificationMode ? sample.1.toVietnameseASCII() : sample.1
            let sub = "Test khóa màn hình (\(idx + 1)/3)"
            content.subtitle = settings.asciiNotificationMode ? sub.toVietnameseASCII() : sub
            content.body = settings.asciiNotificationMode ? sample.2.toVietnameseASCII() : sample.2
            content.sound = .default
            if #available(iOS 15.0, *) {
                content.interruptionLevel = .timeSensitive
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: sample.0, repeats: false)
            let req = UNNotificationRequest(identifier: "nav_step", content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(req)
        }
        showToast("Hãy tắt màn hình ngay! Thông báo sẽ đếm lùi sau 5 giây")
    }
    
    // MARK: - Giọng đọc Tiếng Việt & Haptics
    private func checkVoiceMilestones(stepIdx: Int, distance: Double, instruction: String) {
        guard settings.voiceGuidance else { return }
        if distance <= 520 && distance >= 440 {
            let key = "\(stepIdx)_500"
            if !spokenMilestones.contains(key) {
                spokenMilestones.insert(key)
                speakVietnamese("Sau 500 mét, \(instruction)")
            }
        } else if distance <= 160 && distance >= 100 {
            let key = "\(stepIdx)_150"
            if !spokenMilestones.contains(key) {
                spokenMilestones.insert(key)
                speakVietnamese("Sau \(Int((distance / 10).rounded() * 10)) mét, \(instruction)")
            }
        }
    }
    
    func speakVietnamese(_ text: String) {
        guard settings.voiceGuidance else { return }
        configureAudioSessionIfNeeded()
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .word)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        utterance.rate = 0.51
        utterance.volume = 0.95
        speechSynthesizer.speak(utterance)
    }
    
    private func triggerHaptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(type)
    }
    
    func showToast(_ message: String?) {
        guard let msg = message else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            self.statusBannerMessage = msg
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.statusBannerMessage == msg {
                withAnimation(.easeInOut(duration: 0.25)) {
                    self?.statusBannerMessage = nil
                }
            }
        }
    }
    
    // MARK: - Định dạng Hiển thị & Toán học Bản đồ
    func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        } else {
            let rounded = max(5, Int((meters / 5.0).rounded() * 5))
            return "\(rounded) m"
        }
    }
    
    func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = max(1, Int((seconds / 60.0).rounded()))
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            return m > 0 ? "\(h)g \(m)p" : "\(h) giờ"
        }
        return "\(mins) phút"
    }
    
    func arrivalTimeString() -> String {
        let arrival = Date().addingTimeInterval(remainingTime)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: arrival)
    }
    
    func compassDirectionText() -> String {
        let dirs = ["Bắc", "Đông Bắc", "Đông", "Đông Nam", "Nam", "Tây Nam", "Tây", "Tây Bắc"]
        let normalized = ((userHeading.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let idx = Int(((normalized + 22.5) / 45.0).rounded(.down)) % 8
        return dirs[idx]
    }
    
    func maneuverIconName(for instruction: String) -> String {
        let lower = instruction.lowercased()
        if lower.contains("quay đầu") || lower.contains("u-turn") {
            return "arrow.uturn.left"
        } else if lower.contains("chếch sang trái") || lower.contains("slight left") {
            return "arrow.up.left"
        } else if lower.contains("chếch sang phải") || lower.contains("slight right") {
            return "arrow.up.right"
        } else if lower.contains("trái") || lower.contains("left") {
            return "arrow.turn.up.left"
        } else if lower.contains("phải") || lower.contains("right") {
            return "arrow.turn.up.right"
        } else if lower.contains("vòng xuyến") || lower.contains("roundabout") {
            return "arrow.triangle.2.circlepath"
        } else if lower.contains("đến") || lower.contains("đích") || lower.contains("arrive") {
            return "flag.checkered"
        }
        return "arrow.up"
    }
    
    func shortManeuverTitle(from instruction: String) -> String {
        let lower = instruction.lowercased()
        if lower.contains("quay đầu") || lower.contains("u-turn") { return "Quay đầu" }
        if lower.contains("trái") || lower.contains("left") { return "Rẽ trái" }
        if lower.contains("phải") || lower.contains("right") { return "Rẽ phải" }
        if lower.contains("vòng xuyến") || lower.contains("roundabout") { return "Vòng xuyến" }
        if lower.contains("đến") || lower.contains("đích") { return "Sắp tới đích" }
        return "Đi thẳng"
    }
    
    private func progressBarText(distance: Double, total: Double) -> String {
        let ratio = max(0.0, min(1.0, 1.0 - (distance / max(50.0, total))))
        let filled = Int((ratio * 8.0).rounded())
        let empty = max(0, 8 - filled)
        return "[" + String(repeating: "#", count: filled) + String(repeating: "-", count: empty) + "]"
    }
    
    static func distanceToPolylineMeters(location: CLLocation, polyline: MKPolyline) -> Double {
        let count = polyline.pointCount
        guard count > 0 else { return 0 }
        let pts = polyline.points()
        let p = MKMapPoint(location.coordinate)
        if count == 1 {
            return p.distance(to: pts[0])
        }
        var minDist = Double.greatestFiniteMagnitude
        for i in 0..<(count - 1) {
            let a = pts[i]
            let b = pts[i + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let lenSq = dx * dx + dy * dy
            let proj: MKMapPoint
            if lenSq > 0 {
                let t = max(0.0, min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
                proj = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
            } else {
                proj = a
            }
            let dist = p.distance(to: proj)
            if dist < minDist {
                minDist = dist
            }
        }
        return minDist
    }
    
    static func calculateBearing(from c1: CLLocationCoordinate2D, to c2: CLLocationCoordinate2D) -> Double {
        let lat1 = c1.latitude * .pi / 180.0
        let lon1 = c1.longitude * .pi / 180.0
        let lat2 = c2.latitude * .pi / 180.0
        let lon2 = c2.longitude * .pi / 180.0
        let dLon = lon2 - lon1
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let rad = atan2(y, x)
        let deg = rad * 180.0 / .pi
        return (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
    }
}
