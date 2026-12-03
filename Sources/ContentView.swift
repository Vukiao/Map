import SwiftUI
import MapKit
import UIKit

struct ContentView: View {
    @ObservedObject var nav: NavigationManager
    
    @State private var cameraPosition: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var searchText: String = ""
    @State private var is3DFollow: Bool = true
    @State private var mapMode: MapDisplayMode = .standard3D
    @State private var showCockpitHUD: Bool = false
    @State private var showStepsSheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var showSavedPlacesSheet: Bool = false
    @FocusState private var isSearchFocused: Bool
    
    private var activeMapStyle: MapStyle {
        switch mapMode {
        case .standard3D:
            return .standard(elevation: .realistic, showsTraffic: true)
        case .hybridTraffic:
            return .hybrid(elevation: .realistic, showsTraffic: true)
        case .satellite:
            return .imagery(elevation: .realistic)
        }
    }
    
    private var isOverSpeedLimit: Bool {
        nav.settings.speedLimitKmh > 0 && Int(nav.currentSpeedKmh) > nav.settings.speedLimitKmh
    }
    
    var body: some View {
        ZStack {
            // MARK: - 1. Bản đồ Nền 3D Tương tác
            MapReader { proxy in
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    
                    // Điểm gửi xe đã lưu
                    if let parked = nav.parkedLocation {
                        Marker("Xe đã gửi", systemImage: "parkingsign.circle.fill", coordinate: parked.coordinate)
                            .tint(.purple)
                    }
                    
                    // Danh sách ghim tiện ích POI quanh đây
                    ForEach(nav.poiResults) { poi in
                        Annotation(poi.name, coordinate: poi.coordinate) {
                            Button {
                                nav.previewRoute(to: poi.coordinate, name: poi.name, subtitle: poi.subtitle)
                            } label: {
                                Image(systemName: poi.category.iconName)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 32, height: 32)
                                    .background(Color.orange)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                                    .shadow(radius: 3)
                            }
                        }
                    }
                    
                    // Các lộ trình phụ (màu xám xanh)
                    ForEach(nav.routeOptions) { option in
                        if option.id != nav.selectedRouteID {
                            MapPolyline(option.route.polyline)
                                .stroke(Color.gray.opacity(0.55), lineWidth: 5)
                        }
                    }
                    
                    // Lộ trình chính đang chọn
                    if let activeRoute = nav.route {
                        MapPolyline(activeRoute.polyline)
                            .stroke(Color.blue, lineWidth: 8)
                    }
                    
                    // Điểm đến
                    if let dest = nav.destinationCoordinate {
                        Marker(nav.destinationName, systemImage: "flag.checkered", coordinate: dest)
                            .tint(.red)
                    }
                    
                    // Xe mô phỏng chạy thử
                    if nav.isSimulating, let simCoord = nav.simulatedCoordinate {
                        Annotation("Mô phỏng", coordinate: simCoord) {
                            ZStack {
                                Circle()
                                    .fill(Color.blue.opacity(0.25))
                                    .frame(width: 42, height: 42)
                                Image(systemName: "location.north.fill")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .background(Color.blue)
                                    .clipShape(Circle())
                                    .rotationEffect(.degrees(nav.userHeading))
                                    .shadow(radius: 4)
                            }
                        }
                    }
                }
                .mapStyle(activeMapStyle)
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .onTapGesture { screenPoint in
                    isSearchFocused = false
                    if !nav.isNavigating, let coord = proxy.convert(screenPoint, from: .local) {
                        nav.selectCustomPin(coordinate: coord)
                    }
                }
            }
            .ignoresSafeArea()
            .onChange(of: nav.userLocation) { _, newLoc in
                if nav.isNavigating && is3DFollow, let loc = newLoc {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        cameraPosition = .camera(
                            MapCamera(
                                centerCoordinate: loc.coordinate,
                                distance: 390,
                                heading: nav.userHeading,
                                pitch: 58
                            )
                        )
                    }
                }
            }
            .onChange(of: nav.cameraFitTrigger) { _, _ in
                isSearchFocused = false
                fitMapToCurrentContent()
            }
            .onChange(of: nav.isNavigating) { _, navigating in
                if navigating, let loc = nav.userLocation {
                    is3DFollow = true
                    withAnimation(.easeInOut(duration: 0.5)) {
                        cameraPosition = .camera(
                            MapCamera(
                                centerCoordinate: loc.coordinate,
                                distance: 390,
                                heading: nav.userHeading,
                                pitch: 58
                            )
                        )
                    }
                }
            }
            
            // MARK: - 2. Các lớp Giao diện Điều khiển Nổi
            VStack(spacing: 8) {
                // Phần đầu màn hình: Banner chỉ dẫn rẽ HOẶC Thanh tên đường hiện tại
                if nav.isNavigating {
                    topNavigationTurnCard
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                } else {
                    idleTopStreetPill
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                }
                
                // Thông báo nhanh Toast
                if let toast = nav.statusBannerMessage {
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.82))
                        .clipShape(Capsule())
                        .shadow(radius: 4)
                        .transition(.opacity)
                }
                
                // Hàng giữa: Đồng hồ tốc độ bên trái + Cụm công cụ nổi bên phải
                HStack(alignment: .top) {
                    speedometerBadge
                        .padding(.leading, 12)
                    
                    Spacer()
                    
                    rightFloatingToolbar
                        .padding(.trailing, 12)
                }
                .padding(.top, 4)
                
                Spacer()
                
                // Phần đáy màn hình: 3 Chế độ Bottom Sheet
                if nav.isNavigating {
                    activeNavigationBottomPanel
                } else if nav.isPreviewingRoute {
                    RoutePreviewSheetView(nav: nav)
                } else {
                    ExploreBottomSheetView(
                        nav: nav,
                        searchText: $searchText,
                        isSearchFocused: $isSearchFocused,
                        onOpenSavedPlaces: { showSavedPlacesSheet = true },
                        onOpenSettings: { showSettingsSheet = true }
                    )
                }
            }
            
            // MARK: - 3. Màn hình HUD Đêm Toàn Màn Hình (Cockpit Mode)
            if showCockpitHUD {
                CockpitHUDView(nav: nav, isPresented: $showCockpitHUD)
                    .transition(.opacity)
            }
        }
        .onAppear {
            nav.refreshNotificationStatus()
        }
        .sheet(isPresented: $showStepsSheet) {
            RouteStepsSheetView(nav: nav)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsDiagnosticSheetView(nav: nav)
        }
        .sheet(isPresented: $showSavedPlacesSheet) {
            SavedPlacesSheetView(nav: nav)
        }
    }
    
    // MARK: - Thành phần Giao diện Chính
    
    private var idleTopStreetPill: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(nav.gpsAccuracyMeters <= 25 && nav.userLocation != nil ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                
                Text(nav.currentStreetName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                
                Spacer(minLength: 4)
                
                Text(nav.compassDirectionText())
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.12))
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            
            if !nav.notificationAuthorized {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.slash.fill")
                        Text("Thông báo đang tắt - Chạm để bật cho màn hình khóa")
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.orange)
                    .clipShape(Capsule())
                }
            }
        }
    }
    
    private var topNavigationTurnCard: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 56, height: 56)
                    
                    Image(systemName: nav.maneuverIconName(for: nav.currentInstruction))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(.white)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(nav.formatDistance(nav.distanceToNextTurn))
                            .font(.system(size: 28, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        
                        if nav.isSimulating {
                            Button {
                                nav.cycleSimulationSpeed()
                            } label: {
                                Text("MÔ PHỎNG \(Int(nav.simulationSpeedMultiplier))X")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.yellow)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    
                    Text(nav.currentInstruction)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white.opacity(0.96))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                
                Spacer(minLength: 0)
                
                Button {
                    showStepsSheet = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(Color(red: 0.06, green: 0.39, blue: 0.25))
            
            // Thanh tiến trình tiến sát khúc cua
            GeometryReader { geo in
                let progress = max(0.05, min(1.0, 1.0 - (nav.distanceToNextTurn / max(50.0, nav.stepTotalDistance))))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.black.opacity(0.25))
                    Rectangle()
                        .fill(Color.green)
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 4)
            
            if !nav.nextSubInstruction.isEmpty {
                HStack(spacing: 8) {
                    Text("Tiếp theo:")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.78))
                    Image(systemName: nav.maneuverIconName(for: nav.nextSubInstruction))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                    Text(nav.nextSubInstruction)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(red: 0.04, green: 0.28, blue: 0.18))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
    
    private var speedometerBadge: some View {
        Button {
            showCockpitHUD = true
        } label: {
            VStack(spacing: 1) {
                Text("\(Int(nav.currentSpeedKmh))")
                    .font(.system(size: 24, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(isOverSpeedLimit ? .white : .primary)
                
                Text("km/h")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(isOverSpeedLimit ? .white.opacity(0.9) : .secondary)
                
                if nav.settings.speedLimitKmh > 0 {
                    Text("GH \(nav.settings.speedLimitKmh)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(isOverSpeedLimit ? .yellow : .red)
                        .padding(.top, 1)
                }
            }
            .frame(width: 66, height: 68)
            .background {
                if isOverSpeedLimit {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.red)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isOverSpeedLimit ? Color.yellow : Color.primary.opacity(0.1), lineWidth: isOverSpeedLimit ? 2.5 : 1)
            )
            .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
        }
    }
    
    private var rightFloatingToolbar: some View {
        VStack(spacing: 0) {
            Button {
                toggleCameraFollow()
            } label: {
                Image(systemName: is3DFollow ? "location.north.line.fill" : "location.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(is3DFollow ? .blue : .primary)
                    .frame(width: 44, height: 42)
            }
            
            Divider().frame(width: 28)
            
            Button {
                cycleMapDisplayMode()
            } label: {
                Image(systemName: mapMode.iconName)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 42)
            }
            
            Divider().frame(width: 28)
            
            Button {
                showCockpitHUD = true
            } label: {
                Image(systemName: "speedometer")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 42)
            }
            
            Divider().frame(width: 28)
            
            Button {
                if nav.parkedLocation != nil && !nav.isNavigating {
                    nav.navigateToParkedSpot()
                } else {
                    nav.saveCurrentParkingSpot()
                }
            } label: {
                Image(systemName: "parkingsign.circle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(nav.parkedLocation != nil ? .purple : .primary)
                    .frame(width: 44, height: 42)
            }
            
            Divider().frame(width: 28)
            
            Button {
                nav.settings.voiceGuidance.toggle()
                nav.showToast(nav.settings.voiceGuidance ? "Đã bật giọng đọc Tiếng Việt" : "Đã tắt giọng đọc")
            } label: {
                Image(systemName: nav.settings.voiceGuidance ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(nav.settings.voiceGuidance ? .blue : .secondary)
                    .frame(width: 44, height: 42)
            }
            
            Divider().frame(width: 28)
            
            Button {
                showSettingsSheet = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 42)
            }
        }
        .foregroundColor(.primary)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
    }
    
    private var activeNavigationBottomPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                VStack(spacing: 2) {
                    Text(nav.formatDuration(nav.remainingTime))
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(.green)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("Thời gian")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                
                Divider().frame(height: 28)
                
                VStack(spacing: 2) {
                    Text(nav.formatDistance(nav.remainingDistance))
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("Còn lại")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                
                Divider().frame(height: 28)
                
                VStack(spacing: 2) {
                    Text(nav.arrivalTimeString())
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("Giờ đến")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                
                Button {
                    nav.stopNavigation()
                    cameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
                } label: {
                    Text("Kết thúc")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Color.red)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.leading, 8)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: -2)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
    
    // MARK: - Điều khiển Camera Bản đồ
    private func toggleCameraFollow() {
        is3DFollow.toggle()
        if is3DFollow, let loc = nav.userLocation {
            withAnimation(.easeInOut(duration: 0.45)) {
                cameraPosition = .camera(
                    MapCamera(
                        centerCoordinate: loc.coordinate,
                        distance: nav.isNavigating ? 390 : 750,
                        heading: nav.userHeading,
                        pitch: nav.isNavigating ? 58 : 45
                    )
                )
            }
        } else {
            fitMapToCurrentContent()
        }
    }
    
    private func cycleMapDisplayMode() {
        let all = MapDisplayMode.allCases
        if let idx = all.firstIndex(of: mapMode) {
            mapMode = all[(idx + 1) % all.count]
            nav.showToast("Chế độ bản đồ: \(mapMode.title)")
        }
    }
    
    private func fitMapToCurrentContent() {
        if let r = nav.route {
            let rect = r.polyline.boundingMapRect
            let padded = rect.insetBy(dx: -rect.size.width * 0.28, dy: -rect.size.height * 0.28)
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .region(MKCoordinateRegion(padded))
            }
        } else {
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .automatic
            }
        }
    }
}
