import Foundation
import CoreLocation
import MapKit
import UserNotifications

class NavigationManager: NSObject, ObservableObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    private let locationManager = CLLocationManager()

    @Published var userLocation: CLLocation?
    @Published var route: MKRoute?
    @Published var currentInstruction: String = "Chưa có lộ trình"
    @Published var distanceToNextTurn: Double = 0
    @Published var isNavigating: Bool = false

    private var steps: [MKRoute.Step] = []
    private var destinationCoordinate: CLLocationCoordinate2D?
    private var currentStepIndex: Int = 0
    private var lastNotifiedDistance: Double = -1
    private var lastNotifyTime: Date = .distantPast

    override init() {
        super.init()
        setupLocation()
        setupNotifications()
    }

    private func setupLocation() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 5
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.activityType = .automotiveNavigation

        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            locationManager.requestAlwaysAuthorization()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    private func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func startNavigation(to destination: CLLocationCoordinate2D) {
        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
            return
        }

        guard let sourceCoord = locationManager.location?.coordinate else {
            locationManager.startUpdatingLocation()
            return
        }
        self.destinationCoordinate = destination

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: sourceCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = .automobile

        MKDirections(request: request).calculate { [weak self] response, _ in
            guard let self = self, let route = response?.routes.first else { return }
            DispatchQueue.main.async {
                self.route = route
                self.steps = route.steps.filter { !$0.instructions.isEmpty }
                self.currentStepIndex = 0
                self.lastNotifiedDistance = -1
                self.isNavigating = true

                if self.locationManager.authorizationStatus == .authorizedAlways ||
                   self.locationManager.authorizationStatus == .authorizedWhenInUse {
                    self.locationManager.allowsBackgroundLocationUpdates = true
                }
                self.locationManager.startUpdatingLocation()
                self.evaluateProgress()
            }
        }
    }

    func stopNavigation() {
        isNavigating = false
        route = nil
        steps = []
        destinationCoordinate = nil
        locationManager.allowsBackgroundLocationUpdates = false
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["nav_step"])
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        DispatchQueue.main.async {
            self.userLocation = latest
            if self.isNavigating {
                self.evaluateProgress()
            }
        }
    }

    private func evaluateProgress() {
        guard isNavigating, let currentLoc = userLocation, !steps.isEmpty else { return }

        if currentStepIndex >= steps.count - 1 {
            let destCoord = destinationCoordinate ?? steps.last!.polyline.coordinate
            let distToEnd = currentLoc.distance(from: CLLocation(latitude: destCoord.latitude, longitude: destCoord.longitude))
            distanceToNextTurn = distToEnd
            currentInstruction = "Đã gần tới đích"
            sendNotificationIfNeeded(distance: distToEnd, instruction: currentInstruction)
            if distToEnd < 15 { stopNavigation() }
            return
        }

        let nextStep = steps[currentStepIndex + 1]
        let nextTurnPoint = nextStep.polyline.points()[0].coordinate
        let nextTurnLoc = CLLocation(latitude: nextTurnPoint.latitude, longitude: nextTurnPoint.longitude)

        let distance = currentLoc.distance(from: nextTurnLoc)
        self.distanceToNextTurn = distance
        self.currentInstruction = nextStep.instructions

        if distance < 15 {
            currentStepIndex += 1
            lastNotifiedDistance = -1
            evaluateProgress()
            return
        }

        sendNotificationIfNeeded(distance: distance, instruction: nextStep.instructions)
    }

    private func sendNotificationIfNeeded(distance: Double, instruction: String) {
        let now = Date()
        let distanceDelta = abs(distance - lastNotifiedDistance)

        guard (lastNotifiedDistance < 0 || distanceDelta >= 15),
              now.timeIntervalSince(lastNotifyTime) >= 3.0 else { return }

        lastNotifiedDistance = distance
        lastNotifyTime = now

        let distText = distance >= 1000
            ? String(format: "%.1f km", distance / 1000.0)
            : "\(Int(distance)) m"

        let content = UNMutableNotificationContent()
        content.title = "\(distText) • Sắp rẽ"
        content.body = instruction

        let request = UNNotificationRequest(identifier: "nav_step", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
