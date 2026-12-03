import SwiftUI
import MapKit
import UIKit

// MARK: - 1. Bottom Sheet Tìm kiếm & Tiện ích Xung quanh (Màn hình chính)
struct ExploreBottomSheetView: View {
    @ObservedObject var nav: NavigationManager
    @Binding var searchText: String
    var isSearchFocused: FocusState<Bool>.Binding
    var onOpenSavedPlaces: () -> Void
    var onOpenSettings: () -> Void
    
    @State private var isExpanded: Bool = false
    
    var body: some View {
        VStack(spacing: 11) {
            // Thanh kéo mở rộng / thu gọn
            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    isExpanded.toggle()
                }
            } label: {
                Capsule()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 40, height: 5)
                    .padding(.top, 8)
            }
            
            // Ô tìm kiếm địa điểm
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.system(size: 16, weight: .semibold))
                
                TextField("Tìm đường, địa điểm hoặc chạm bản đồ...", text: $searchText)
                    .font(.system(size: 15))
                    .focused(isSearchFocused)
                    .submitLabel(.search)
                    .onChange(of: searchText) { _, newValue in
                        nav.updateSearchQuery(newValue)
                    }
                    .onSubmit {
                        if !searchText.isEmpty {
                            nav.searchFirstMatch(query: searchText)
                        }
                    }
                
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        nav.searchCompletions = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 14)
            
            // Nếu đang gõ tìm kiếm -> Hiện gợi ý tự động
            if !nav.searchCompletions.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(nav.searchCompletions, id: \.self) { item in
                            Button {
                                searchText = item.title
                                nav.selectCompletion(item)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundColor(.red)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle)
                                                .font(.system(size: 12))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 9)
                                .padding(.horizontal, 16)
                            }
                            Divider().padding(.leading, 50)
                        }
                    }
                }
                .frame(maxHeight: 220)
            } else {
                // Hàng phím tắt nhanh: Nhà, Trường/Cty, Xe đã gửi, Yêu thích, Chia sẻ GPS
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        quickActionPill(
                            icon: "house.fill",
                            color: .blue,
                            title: nav.homePlace?.name ?? "Nhà riêng"
                        ) {
                            if let home = nav.homePlace {
                                nav.previewRoute(to: home.coordinate, name: "Nhà riêng", subtitle: home.subtitle)
                            } else {
                                onOpenSavedPlaces()
                            }
                        }
                        
                        quickActionPill(
                            icon: "building.2.fill",
                            color: .indigo,
                            title: nav.workPlace?.name ?? "Trường / Cty"
                        ) {
                            if let work = nav.workPlace {
                                nav.previewRoute(to: work.coordinate, name: "Trường / Cơ quan", subtitle: work.subtitle)
                            } else {
                                onOpenSavedPlaces()
                            }
                        }
                        
                        quickActionPill(
                            icon: "parkingsign.circle.fill",
                            color: .purple,
                            title: nav.parkedLocation != nil ? "Tìm xe gửi" : "Lưu chỗ đỗ"
                        ) {
                            if nav.parkedLocation != nil {
                                nav.navigateToParkedSpot()
                            } else {
                                nav.saveCurrentParkingSpot()
                            }
                        }
                        
                        quickActionPill(
                            icon: "star.fill",
                            color: .orange,
                            title: "Đã lưu (\(nav.favoritePlaces.count))"
                        ) {
                            onOpenSavedPlaces()
                        }
                        
                        ShareLink(item: nav.shareLocationText()) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.green)
                                Text("Chia sẻ vị trí")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.primary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(Capsule())
                        }
                        
                        quickActionPill(
                            icon: "bell.badge.fill",
                            color: .red,
                            title: "Test khóa máy"
                        ) {
                            nav.scheduleLockScreenCountdownTest()
                        }
                    }
                    .padding(.horizontal, 14)
                }
                
                // Hàng chip Tiện ích quanh đây (8 danh mục)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(POICategory.allCases) { cat in
                            let selected = (nav.selectedPOICategory == cat)
                            Button {
                                nav.searchNearbyPOI(category: cat)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: cat.iconName)
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(cat.shortLabel)
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundColor(selected ? .white : .primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(selected ? Color.orange : Color(.secondarySystemBackground))
                                .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                }
                
                // Danh sách kết quả POI quanh đây (khi chọn chip)
                if !nav.poiResults.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Quanh đây (\(nav.poiResults.count) địa điểm)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Đóng") {
                                nav.clearPOIResults()
                            }
                            .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 16)
                        
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(nav.poiResults) { poi in
                                    Button {
                                        nav.previewRoute(to: poi.coordinate, name: poi.name, subtitle: poi.subtitle)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Image(systemName: poi.category.iconName)
                                                    .foregroundColor(.orange)
                                                Text(nav.formatDistance(poi.distanceMeters))
                                                    .font(.system(size: 12, weight: .bold))
                                                    .monospacedDigit()
                                                    .foregroundColor(.blue)
                                            }
                                            Text(poi.name)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                            Text(poi.subtitle)
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 175, alignment: .leading)
                                        .padding(10)
                                        .background(Color(.secondarySystemBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                    }
                } else if isExpanded && !nav.recentPlaces.isEmpty {
                    // Lịch sử điểm đến gần đây khi kéo mở rộng
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Gần đây")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Xóa lịch sử") {
                                nav.clearRecents()
                            }
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                        }
                        .padding(.horizontal, 16)
                        
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(nav.recentPlaces.prefix(5)) { rec in
                                    Button {
                                        nav.previewRoute(to: rec.coordinate, name: rec.name, subtitle: rec.subtitle)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "clock.fill")
                                                .foregroundColor(.secondary)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(rec.name)
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundColor(.primary)
                                                    .lineLimit(1)
                                                if !rec.subtitle.isEmpty {
                                                    Text(rec.subtitle)
                                                        .font(.system(size: 11))
                                                        .foregroundColor(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }
                }
            }
        }
        .padding(.bottom, 12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: -2)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
    
    private func quickActionPill(icon: String, color: Color, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground))
            .clipShape(Capsule())
        }
    }
}

// MARK: - 2. Bottom Sheet Xem trước Lộ trình & Chọn Phương tiện / Tuyến đường
struct RoutePreviewSheetView: View {
    @ObservedObject var nav: NavigationManager
    
    var body: some View {
        VStack(spacing: 12) {
            Capsule()
                .fill(Color.secondary.opacity(0.4))
                .frame(width: 38, height: 5)
                .padding(.top, 8)
            
            // Tiêu đề địa điểm + Nút Lưu yêu thích + Đóng
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(nav.destinationName)
                        .font(.system(size: 19, weight: .bold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    if !nav.destinationSubtitle.isEmpty {
                        Text(nav.destinationSubtitle)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                
                Spacer()
                
                Button {
                    nav.toggleFavoriteCurrentDestination()
                } label: {
                    Image(systemName: nav.isDestinationFavorited() ? "star.fill" : "star")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.orange)
                        .frame(width: 34, height: 34)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Circle())
                }
                
                Button {
                    nav.stopNavigation()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)
            
            // Bộ chọn chế độ phương tiện: Xe máy | Ô tô | Đi bộ
            HStack(spacing: 8) {
                ForEach(TransportMode.allCases) { mode in
                    let isSelected = (nav.transportMode == mode)
                    Button {
                        nav.recalculatePreviewForMode(mode)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 13, weight: .semibold))
                            Text(mode.title)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(isSelected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(isSelected ? Color.blue : Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            
            // Danh sách các tuyến đường thay thế
            if nav.isCalculatingRoute {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Đang tìm lộ trình tối ưu...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 8)
            } else if !nav.routeOptions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(nav.routeOptions) { opt in
                            let active = (opt.id == nav.selectedRouteID)
                            Button {
                                nav.applySelectedRoute(opt)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(nav.formatDuration(opt.route.expectedTravelTime))
                                            .font(.system(size: 16, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundColor(active ? .green : .primary)
                                        
                                        Text(opt.label)
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(active ? .blue : .secondary)
                                            .lineLimit(1)
                                    }
                                    
                                    Text("\(nav.formatDistance(opt.route.distance)) • \(opt.hasHighway ? "Có cao tốc" : "Đường phố")")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Color(.secondarySystemBackground))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(active ? Color.blue : Color.clear, lineWidth: 2)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            
            // Cặp nút hành động: Bắt đầu đi thực tế & Mô phỏng chạy thử
            HStack(spacing: 10) {
                Button {
                    nav.startNavigation(simulate: false)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "location.fill")
                        Text("Bắt đầu đi")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.green)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                
                Button {
                    nav.startNavigation(simulate: true)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("Mô phỏng")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundColor(.blue)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Color.blue.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12, y: -2)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
}

// MARK: - 3. Màn hình HUD Đêm Toàn Màn Hình (Cockpit Dashboard)
struct CockpitHUDView: View {
    @ObservedObject var nav: NavigationManager
    @Binding var isPresented: Bool
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            VStack(spacing: 20) {
                // Hàng trên: Hướng la bàn + Độ cao + Đóng HUD
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HƯỚNG \(nav.compassDirectionText().uppercased()) • \(Int(nav.userHeading))°")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(.cyan)
                        Text(nav.currentStreetName)
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        isPresented = false
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "map.fill")
                            Text("Bản đồ")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                
                Spacer()
                
                // Đồng hồ tốc độ khổng lồ
                VStack(spacing: 2) {
                    Text("\(Int(nav.currentSpeedKmh))")
                        .font(.system(size: 92, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(
                            nav.settings.speedLimitKmh > 0 && Int(nav.currentSpeedKmh) > nav.settings.speedLimitKmh
                            ? .red : .green
                        )
                    Text("KM/H")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.gray)
                }
                
                // Khối chỉ dẫn rẽ nếu đang dẫn đường
                if nav.isNavigating {
                    VStack(spacing: 10) {
                        HStack(spacing: 16) {
                            Image(systemName: nav.maneuverIconName(for: nav.currentInstruction))
                                .font(.system(size: 44, weight: .bold))
                                .foregroundColor(.yellow)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text(nav.formatDistance(nav.distanceToNextTurn))
                                    .font(.system(size: 34, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                                Text(nav.currentInstruction)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.9))
                                    .lineLimit(2)
                            }
                            Spacer()
                        }
                        .padding(18)
                        .background(Color.white.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .padding(.horizontal, 20)
                }
                
                Spacer()
                
                // Thống kê hành trình
                HStack(spacing: 0) {
                    hudStatBox(title: "ĐÃ ĐI", value: nav.formatDistance(nav.tripStats.distanceTraveledMeters))
                    hudStatBox(title: "TỐI ĐA", value: "\(Int(nav.tripStats.maxSpeedKmh)) km/h")
                    hudStatBox(title: "THỜI GIAN", value: nav.tripStats.elapsedText)
                }
                .padding(.vertical, 14)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
    }
    
    private func hudStatBox(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .foregroundColor(.white)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 4. Sheet Danh sách Toàn bộ Các bước rẽ trên Lộ trình
struct RouteStepsSheetView: View {
    @ObservedObject var nav: NavigationManager
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(nav.steps.enumerated()), id: \.offset) { idx, step in
                    HStack(spacing: 14) {
                        Image(systemName: nav.maneuverIconName(for: step.instructions))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(idx == nav.currentStepIndex + 1 ? .green : .blue)
                            .frame(width: 32)
                        
                        VStack(alignment: .leading, spacing: 3) {
                            Text(step.instructions)
                                .font(.system(size: 15, weight: idx == nav.currentStepIndex + 1 ? .bold : .medium))
                            Text(nav.formatDistance(step.distance))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Chi tiết các chặng rẽ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 5. Sheet Quản lý Địa điểm Đã lưu (Nhà, Trường/Cty, Yêu thích, Gửi xe)
struct SavedPlacesSheetView: View {
    @ObservedObject var nav: NavigationManager
    @Environment(\.dismiss) private var dismiss
    @State private var customLabel: String = ""
    
    var body: some View {
        NavigationStack {
            List {
                Section("Đặt vị trí hiện tại làm") {
                    Button {
                        if let loc = nav.userLocation {
                            nav.savePlace(name: "Nhà riêng", subtitle: nav.currentStreetName, coordinate: loc.coordinate, category: .home)
                        }
                    } label: {
                        Label("Lưu vị trí hiện tại làm Nhà riêng", systemImage: "house.fill")
                    }
                    
                    Button {
                        if let loc = nav.userLocation {
                            nav.savePlace(name: "Trường / Cơ quan", subtitle: nav.currentStreetName, coordinate: loc.coordinate, category: .work)
                        }
                    } label: {
                        Label("Lưu vị trí hiện tại làm Trường / Cơ quan", systemImage: "building.2.fill")
                    }
                    
                    HStack {
                        TextField("Tên địa điểm yêu thích...", text: $customLabel)
                        Button("Lưu") {
                            if let loc = nav.userLocation {
                                let title = customLabel.isEmpty ? nav.currentStreetName : customLabel
                                nav.savePlace(name: title, subtitle: nav.currentStreetName, coordinate: loc.coordinate, category: .favorite)
                                customLabel = ""
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                
                if let parked = nav.parkedLocation {
                    Section("Vị trí gửi xe") {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(parked.name).font(.system(size: 15, weight: .bold))
                                Text(parked.subtitle).font(.system(size: 12)).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Chỉ đường") {
                                dismiss()
                                nav.navigateToParkedSpot()
                            }
                            .buttonStyle(.borderedProminent)
                            Button(role: .destructive) {
                                nav.clearParkingSpot()
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
                
                Section("Danh sách địa điểm đã lưu") {
                    if nav.favoritePlaces.isEmpty && nav.homePlace == nil && nav.workPlace == nil {
                        Text("Chưa có địa điểm nào được lưu.")
                            .foregroundColor(.secondary)
                    }
                    if let home = nav.homePlace {
                        savedRow(home, icon: "house.fill", tint: .blue)
                    }
                    if let work = nav.workPlace {
                        savedRow(work, icon: "building.2.fill", tint: .indigo)
                    }
                    ForEach(nav.favoritePlaces) { item in
                        savedRow(item, icon: "star.fill", tint: .orange)
                    }
                }
            }
            .navigationTitle("Địa điểm đã lưu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }
    
    private func savedRow(_ place: SavedPlace, icon: String, tint: Color) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(.system(size: 15, weight: .semibold))
                if !place.subtitle.isEmpty {
                    Text(place.subtitle).font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Button("Đi") {
                dismiss()
                nav.previewRoute(to: place.coordinate, name: place.name, subtitle: place.subtitle)
            }
            .buttonStyle(.bordered)
        }
        .swipeActions {
            Button(role: .destructive) {
                nav.deletePlace(place)
            } label: {
                Label("Xóa", systemImage: "trash")
            }
        }
    }
}

// MARK: - 6. Sheet Cài đặt Chuyên sâu & Kiểm tra Thông báo Nền
struct SettingsDiagnosticSheetView: View {
    @ObservedObject var nav: NavigationManager
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Kiểm tra thông báo khi tắt màn hình") {
                    Button {
                        nav.sendImmediateTestNotification()
                    } label: {
                        Label("Bắn thử thông báo ngay lập tức", systemImage: "bell.badge.fill")
                    }
                    
                    Button {
                        dismiss()
                        nav.scheduleLockScreenCountdownTest()
                    } label: {
                        Label("Hẹn chuỗi 3 thông báo sau 5 giây (Tắt màn hình để test)", systemImage: "lock.iphone")
                    }
                    
                    HStack {
                        Text("Quyền Vị trí nền")
                        Spacer()
                        Text(locationStatusText)
                            .foregroundColor(nav.locationStatus == .authorizedAlways ? .green : .orange)
                            .font(.system(size: 13, weight: .bold))
                    }
                    
                    Button("Mở Cài đặt iOS của ứng dụng") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                
                Section("Định dạng thông báo & Đồng hồ / BLE") {
                    Toggle("Thông báo Không dấu (ASCII sạch)", isOn: $nav.settings.asciiNotificationMode)
                    
                    Picker("Cập nhật thông báo mỗi", selection: $nav.settings.notifyDistanceStep) {
                        Text("5 mét").tag(5.0)
                        Text("10 mét").tag(10.0)
                        Text("20 mét").tag(20.0)
                        Text("50 mét").tag(50.0)
                    }
                    
                    Picker("Chu kỳ tối thiểu", selection: $nav.settings.notifyMinInterval) {
                        Text("2 giây").tag(2.0)
                        Text("2.5 giây").tag(2.5)
                        Text("5 giây").tag(5.0)
                    }
                    
                    Toggle("Âm báo thông báo tại khúc cua", isOn: $nav.settings.notificationSound)
                }
                
                Section("Dẫn đường, Giọng đọc & Cảnh báo tốc độ") {
                    Toggle("Giọng đọc chỉ đường Tiếng Việt", isOn: $nav.settings.voiceGuidance)
                    Toggle("Rung phản hồi trước khi rẽ", isOn: $nav.settings.hapticFeedback)
                    Toggle("Ưu tiên tránh cao tốc (Xe máy)", isOn: $nav.settings.avoidHighwaysForScooter)
                    Toggle("Tự động tìm lại đường khi đi chệch", isOn: $nav.settings.autoReroute)
                    
                    Picker("Cảnh báo giới hạn tốc độ", selection: $nav.settings.speedLimitKmh) {
                        Text("Tắt").tag(0)
                        Text("40 km/h").tag(40)
                        Text("50 km/h").tag(50)
                        Text("60 km/h").tag(60)
                        Text("80 km/h").tag(80)
                        Text("100 km/h").tag(100)
                    }
                }
                
                Section("Tọa độ GPS hiện tại") {
                    Text(nav.shareLocationText())
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    
                    Button("Sao chép tọa độ & liên kết bản đồ") {
                        UIPasteboard.general.string = nav.shareLocationText()
                        nav.showToast("Đã sao chép vị trí vào bộ nhớ tạm")
                    }
                }
            }
            .navigationTitle("Cài đặt & Tiện ích")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }
    
    private var locationStatusText: String {
        switch nav.locationStatus {
        case .authorizedAlways: return "Luôn luôn (Chuẩn)"
        case .authorizedWhenInUse: return "Khi dùng App (Nên đổi sang Luôn luôn)"
        case .denied, .restricted: return "Đang bị chặn"
        default: return "Chưa cấp quyền"
        }
    }
}
