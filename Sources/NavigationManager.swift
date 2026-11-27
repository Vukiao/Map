import Foundation
import CoreLocation
import MapKit
import UserNotifications

class NavigationManager: NSObject, ObservableObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate, MKLocalSearchCompleterDelegate {
    private let locationManager = CLLocationManager()
    private let searchCompleter = MKLocalSearchCompleter()
    
    // Vị trí & hướng la bàn
    @Published var userLocation: CLLocation?
    @Published var userHeading: Double = 0
    
    // Tìm kiếm địa điểm
    @Published var searchCompletions: [MKLocalSearchCompletion] = []
    
    // Lộ trình & trạng thái dẫn đường
    @Published var route: MKRoute?
    @Published var destinationCoordinate: CLLocationCoordinate2D?
    @Published var destinationName: String = "Điểm đến"
    @Published var isPreviewingRoute: Bool = false
    @Published var isNavigating: Bool = false
    
    // Thông tin điều hướng từng chặng
    @Published var currentInstruction: String = "Đi thẳng"
    @Published var nextSubInstruction: String = ""
    @Published var distanceToNextTurn: Double = 0
    @Published var remainingDistance: Double = 0
    @Published var remainingTime: TimeInterval = 0
    
    // Trạng thái quyền
    @Published var notificationAuthorized: Bool = true
    @Published var locationStatus: CLAuthorizationStatus = .notDetermined
    
    private var steps: [MKRoute.Step] = []
    private var currentStepIndex: Int = 0
    private var lastNotifiedDistance: Double = -1
    private var lastNotifyTime: Date = .distantPast
    
    override init() {
        super.init()
        setupSearchCompleter()
        setupLocation()
        setupNotificationDelegate()
        refreshNotificationStatus()
    }
    
    private func setupSearchCompleter() {
        searchCompleter.delegate = self
        searchCompleter.resultTypes = [.pointOfInterest, .address]
    }
    
    private func setupLocation() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 5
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
    
    private func setupNotificationDelegate() {
        UNUserNotificationCenter.current().delegate = self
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
    
    // Cho phép hiện banner ngay cả khi đang mở app
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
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
    
    // MARK: - Tìm kiếm gợi ý kiểu Apple Maps
    func updateSearchQuery(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            searchCompletions = []
        } else {
            if let loc = userLocation {
                searchCompleter.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000)
            }
            searchCompleter.queryFragment = trimmed
        }
    }
    
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        DispatchQueue.main.async {
            self.searchCompletions = Array(completer.results.prefix(6))
        }
    }
    
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
    
    func selectCompletion(_ completion: MKLocalSearchCompletion) {
        let request = MKLocalSearch.Request(completion: completion)
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self = self, let item = response?.mapItems.first else { return }
            DispatchQueue.main.async {
                self.searchCompletions = []
                self.previewRoute(to: item.placemark.coordinate, name: item.name ?? completion.title)
            }
        }
    }
    
    func searchFirstMatch(query: String) {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let loc = userLocation {
            request.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 25000, longitudinalMeters: 25000)
        }
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self = self, let item = response?.mapItems.first else { return }
            DispatchQueue.main.async {
                self.searchCompletions = []
                self.previewRoute(to: item.placemark.coordinate, name: item.name ?? query)
            }
        }
    }
    
    // Ghim trực tiếp điểm bất kỳ trên bản đồ
    func selectCustomPin(coordinate: CLLocationCoordinate2D) {
        self.destinationName = String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude)
        previewRoute(to: coordinate, name: self.destinationName)
        
        CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) { [weak self] placemarks, _ in
            guard let self = self, let place = placemarks?.first else { return }
            DispatchQueue.main.async {
                if let name = place.name ?? place.thoroughfare {
                    self.destinationName = name
                }
            }
        }
    }
    
    // MARK: - Tính toán lộ trình (Xem trước trước khi bấm Đi)
    func previewRoute(to destination: CLLocationCoordinate2D, name: String) {
        self.destinationCoordinate = destination
        self.destinationName = name
        
        guard let sourceCoord = locationManager.location?.coordinate ?? userLocation?.coordinate else {
            locationManager.requestWhenInUseAuthorization()
            locationManager.startUpdatingLocation()
            return
        }
        
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: sourceCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = .automobile
        
        MKDirections(request: request).calculate { [weak self] response, _ in
            guard let self = self, let route = response?.routes.first else { return }
            DispatchQueue.main.async {
                self.route = route
                self.steps = route.steps.filter { !$0.instructions.isEmpty }
                self.remainingDistance = route.distance
                self.remainingTime = route.expectedTravelTime
                self.isPreviewingRoute = true
                self.isNavigating = false
            }
        }
    }
    
    // Bắt đầu dẫn đường thực tế
    func startNavigation() {
        guard let route = self.route else { return }
        requestNotificationPermission()
        
        self.steps = route.steps.filter { !$0.instructions.isEmpty }
        self.currentStepIndex = 0
        self.lastNotifiedDistance = -1
        self.lastNotifyTime = .distantPast
        self.isPreviewingRoute = false
        self.isNavigating = true
        
        let status = locationManager.authorizationStatus
        if status == .authorizedAlways || status == .authorizedWhenInUse {
            locationManager.allowsBackgroundLocationUpdates = true
        }
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()
        
        evaluateProgress(forceNotify: true)
    }
    
    func stopNavigation() {
        isNavigating = false
        isPreviewingRoute = false
        route = nil
        steps = []
        destinationCoordinate = nil
        locationManager.allowsBackgroundLocationUpdates = false
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["nav_step"])
    }
    
    // Gửi thử thông báo ngay lập tức để kiểm tra
    func sendTestNotification() {
        requestNotificationPermission()
        let content = UNMutableNotificationContent()
        content.title = "150 m • Re trai"
        content.body = "Test thong bao dan duong nen thanh cong!"
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: "nav_step", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if error != nil {
                DispatchQueue.main.async {
                    self?.notificationAuthorized = false
                }
            }
        }
    }
    
    // MARK: - Cập nhật GPS & La bàn
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        DispatchQueue.main.async {
            self.userLocation = latest
            if self.isNavigating {
                self.evaluateProgress(forceNotify: false)
            }
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        DispatchQueue.main.async {
            self.userHeading = heading
        }
    }
    
    private func evaluateProgress(forceNotify: Bool) {
        guard isNavigating, let currentLoc = userLocation ?? locationManager.location else { return }
        
        if let dest = destinationCoordinate {
            let totalLeft = currentLoc.distance(from: CLLocation(latitude: dest.latitude, longitude: dest.longitude))
            self.remainingDistance = totalLeft
            if let r = route, r.distance > 0 {
                self.remainingTime = r.expectedTravelTime * min(1.0, totalLeft / r.distance)
            }
        }
        
        if steps.isEmpty || currentStepIndex >= steps.count - 1 {
            let destCoord = destinationCoordinate ?? steps.last?.polyline.coordinate ?? currentLoc.coordinate
            let distToEnd = currentLoc.distance(from: CLLocation(latitude: destCoord.latitude, longitude: destCoord.longitude))
            self.distanceToNextTurn = distToEnd
            self.currentInstruction = "Đến \(destinationName)"
            self.nextSubInstruction = ""
            
            sendNotificationIfNeeded(distance: distToEnd, instruction: currentInstruction, force: forceNotify)
            if distToEnd < 15 {
                stopNavigation()
            }
            return
        }
        
        let nextStep = steps[currentStepIndex + 1]
        let turnCoord: CLLocationCoordinate2D
        if nextStep.polyline.pointCount > 0 {
            turnCoord = nextStep.polyline.points()[0].coordinate
        } else {
            turnCoord = nextStep.polyline.coordinate
        }
        
        let nextTurnLoc = CLLocation(latitude: turnCoord.latitude, longitude: turnCoord.longitude)
        let distance = currentLoc.distance(from: nextTurnLoc)
        
        self.distanceToNextTurn = distance
        self.currentInstruction = nextStep.instructions
        if currentStepIndex + 2 < steps.count {
            self.nextSubInstruction = steps[currentStepIndex + 2].instructions
        } else {
            self.nextSubInstruction = "Đến \(destinationName)"
        }
        
        if distance < 15 {
            currentStepIndex += 1
            lastNotifiedDistance = -1
            evaluateProgress(forceNotify: true)
            return
        }
        
        sendNotificationIfNeeded(distance: distance, instruction: nextStep.instructions, force: forceNotify)
    }
    
    private func sendNotificationIfNeeded(distance: Double, instruction: String, force: Bool) {
        let now = Date()
        let distanceDelta = abs(distance - lastNotifiedDistance)
        
        guard force || lastNotifiedDistance < 0 || (distanceDelta >= 10 && now.timeIntervalSince(lastNotifyTime) >= 2.5) else {
            return
        }
        
        lastNotifiedDistance = distance
        lastNotifyTime = now
        
        let distText = formatDistance(distance)
        let content = UNMutableNotificationContent()
        content.title = "\(distText) • \(shortManeuverTitle(from: instruction))"
        content.body = instruction
        if force {
            content.sound = .default
        }
        
        let request = UNNotificationRequest(identifier: "nav_step", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    // MARK: - Helper hiển thị kiểu Apple Maps
    func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        } else {
            let rounded = max(5, Int((meters / 5.0).rounded() * 5))
            return "\(rounded) m"
        }
    }
    
    func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = max(1, Int(seconds / 60.0))
        if mins >= 60 {
            return "\(mins / 60) giờ \(mins % 60) phút"
        }
        return "\(mins) phút"
    }
    
    func arrivalTimeString() -> String {
        let arrival = Date().addingTimeInterval(remainingTime)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: arrival)
    }
    
    func maneuverIconName(for instruction: String) -> String {
        let lower = instruction.lowercased()
        if lower.contains("quay đầu") || lower.contains("u-turn") {
            return "arrow.uturn.left"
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
    
    private func shortManeuverTitle(from instruction: String) -> String {
        let lower = instruction.lowercased()
        if lower.contains("quay đầu") || lower.contains("u-turn") { return "Quay đầu" }
        if lower.contains("trái") || lower.contains("left") { return "Rẽ trái" }
        if lower.contains("phải") || lower.contains("right") { return "Rẽ phải" }
        if lower.contains("vòng xuyến") || lower.contains("roundabout") { return "Vòng xuyến" }
        if lower.contains("đến") || lower.contains("đích") { return "Sắp tới đích" }
        return "Đi thẳng"
    }
}
