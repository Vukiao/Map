import SwiftUI
import MapKit
import UIKit

struct ContentView: View {
    @StateObject private var nav = NavigationManager()
    @State private var cameraPosition: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var searchText: String = ""
    @State private var is3DFollow: Bool = true
    @State private var isHybridMap: Bool = false
    @FocusState private var isSearchFocused: Bool
    
    var body: some View {
        ZStack {
            // Lá»p báº£n Äá» 3D kiá»u Apple Maps
            MapReader { proxy in
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    
                    if let dest = nav.destinationCoordinate {
                        Marker(nav.destinationName, systemImage: "mappin.circle.fill", coordinate: dest)
                            .tint(.red)
                    }
                    
                    if let route = nav.route {
                        MapPolyline(route.polyline)
                            .stroke(.blue, lineWidth: 8)
                    }
                }
                .mapStyle(isHybridMap ? .hybrid(elevation: .realistic, showsTraffic: true) : .standard(elevation: .realistic, showsTraffic: true))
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
                    withAnimation(.easeInOut(duration: 0.6)) {
                        cameraPosition = .camera(
                            MapCamera(
                                centerCoordinate: loc.coordinate,
                                distance: 420,
                                heading: nav.userHeading,
                                pitch: 58
                            )
                        )
                    }
                }
            }
            .onChange(of: nav.isPreviewingRoute) { _, previewing in
                if previewing {
                    isSearchFocused = false
                    withAnimation {
                        cameraPosition = .automatic
                    }
                }
            }
            .onChange(of: nav.isNavigating) { _, navigating in
                if navigating, let loc = nav.userLocation {
                    is3DFollow = true
                    withAnimation {
                        cameraPosition = .camera(
                            MapCamera(
                                centerCoordinate: loc.coordinate,
                                distance: 420,
                                heading: nav.userHeading,
                                pitch: 58
                            )
                        )
                    }
                }
            }
            
            // Lá»p giao diá»n ná»i kiá»u Apple Maps
            VStack(spacing: 0) {
                // 1. Tháº» chá» dáº«n ráº½ trÃªn cÃ¹ng (khi Äang dáº«n ÄÆ°á»ng)
                if nav.isNavigating {
                    appleMapsTopTurnBanner
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                } else if !nav.notificationAuthorized {
                    // Cáº£nh bÃ¡o náº¿u iOS Äang cháº·n quyá»n thÃ´ng bÃ¡o
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "bell.slash.fill")
                            Text("Quyá»n thÃ´ng bÃ¡o Äang táº¯t â¢ Cháº¡m Äá» má» CÃ i Äáº·t")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.orange.gradient)
                        .clipShape(Capsule())
                        .shadow(radius: 4)
                    }
                    .padding(.top, 8)
                }
                
                // 2. Cá»¥m nÃºt Äiá»u khiá»n ná»i bÃªn pháº£i (giá»ng Apple Maps)
                HStack {
                    Spacer()
                    VStack(spacing: 0) {
                        Button {
                            recenterCamera()
                        } label: {
                            Image(systemName: is3DFollow ? "location.north.line.fill" : "location.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                        
                        Divider().frame(width: 30)
                        
                        Button {
                            isHybridMap.toggle()
                        } label: {
                            Image(systemName: isHybridMap ? "map.fill" : "globe.asia.australia.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                        
                        Divider().frame(width: 30)
                        
                        Button {
                            nav.sendTestNotification()
                        } label: {
                            Image(systemName: "bell.badge.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.orange)
                                .frame(width: 44, height: 44)
                        }
                    }
                    .foregroundColor(.primary)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                    .padding(.trailing, 12)
                    .padding(.top, 12)
                }
                
                Spacer()
                
                // 3. Bottom Sheet kiá»u Apple Maps
                if nav.isNavigating {
                    appleMapsActiveBottomBar
                } else if nav.isPreviewingRoute {
                    appleMapsRoutePreviewSheet
                } else {
                    appleMapsSearchBottomSheet
                }
            }
        }
        .onAppear {
            nav.refreshNotificationStatus()
        }
    }
    
    // MARK: - ThÃ nh pháº§n giao diá»n Apple Maps
    
    private var appleMapsTopTurnBanner: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Image(systemName: nav.maneuverIconName(for: nav.currentInstruction))
                    .font(.system(size: 36, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 52)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(nav.formatDistance(nav.distanceToNextTurn))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    Text(nav.currentInstruction)
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(2)
                }
                Spacer()
            }
            .padding(16)
            .background(Color(red: 0.08, green: 0.38, blue: 0.24))
            
            if !nav.nextSubInstruction.isEmpty {
                HStack(spacing: 8) {
                    Text("Sau ÄÃ³")
                        .font(.caption.bold())
                        .foregroundColor(.white.opacity(0.75))
                    Image(systemName: nav.maneuverIconName(for: nav.nextSubInstruction))
                        .font(.caption.bold())
                        .foregroundColor(.white)
                    Text(nav.nextSubInstruction)
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(red: 0.05, green: 0.27, blue: 0.17))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
    }
    
    private var appleMapsSearchBottomSheet: some View {
        VStack(spacing: 12) {
            Capsule()
                .fill(Color.secondary.opacity(0.4))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
            
            // Thanh tÃ¬m kiáº¿m bo trÃ²n kiá»u Apple Maps
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.system(size: 16, weight: .semibold))
                
                TextField("TÃ¬m kiáº¿m trÃªn Báº£n Äá» hoáº·c cháº¡m báº£n Äá»", text: $searchText)
                    .focused($isSearchFocused)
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
            .padding(.horizontal, 16)
            
            // Danh sÃ¡ch gá»£i Ã½ Äá»a Äiá»m tá»± Äá»ng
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
                                        .font(.title2)
                                        .foregroundColor(.red)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 16)
                            }
                            Divider().padding(.leading, 50)
                        }
                    }
                }
                .frame(maxHeight: 240)
            } else {
                Text("Máº¹o: Cháº¡m báº¥t ká»³ ÄÃ¢u trÃªn báº£n Äá» Äá» ghim Äiá»m Äáº¿n")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.bottom, 6)
            }
        }
        .padding(.bottom, 14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: -2)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
    
    private var appleMapsRoutePreviewSheet: some View {
        VStack(spacing: 14) {
            Capsule()
                .fill(Color.secondary.opacity(0.4))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(nav.destinationName)
                        .font(.title3.bold())
                        .lineLimit(1)
                    
                    HStack(spacing: 8) {
                        Text(nav.formatDuration(nav.remainingTime))
                            .font(.subheadline.bold())
                            .foregroundColor(.green)
                        Text("â¢")
                            .foregroundColor(.secondary)
                        Text(nav.formatDistance(nav.remainingDistance))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Text("â¢ Äáº¿n lÃºc \(nav.arrivalTimeString())")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                
                Button {
                    nav.stopNavigation()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 18)
            
            Button {
                nav.startNavigation()
            } label: {
                HStack {
                    Image(systemName: "location.fill")
                    Text("Äi")
                        .font(.headline.bold())
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.green.gradient)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12, y: -2)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
    
    private var appleMapsActiveBottomBar: some View {
        HStack(spacing: 16) {
            VStack(spacing: 2) {
                Text(nav.arrivalTimeString())
                    .font(.title3.bold())
                Text("Giá» Äáº¿n")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            
            Divider().frame(height: 32)
            
            VStack(spacing: 2) {
                Text(nav.formatDuration(nav.remainingTime))
                    .font(.title3.bold())
                    .foregroundColor(.green)
                Text("Thá»i gian")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            
            Divider().frame(height: 32)
            
            VStack(spacing: 2) {
                Text(nav.formatDistance(nav.remainingDistance))
                    .font(.title3.bold())
                Text("CÃ²n láº¡i")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            
            Button {
                nav.stopNavigation()
                cameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
            } label: {
                Text("Káº¿t thÃºc")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.red)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: -2)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
    
    private func recenterCamera() {
        is3DFollow.toggle()
        if is3DFollow, let loc = nav.userLocation {
            withAnimation {
                cameraPosition = .camera(
                    MapCamera(
                        centerCoordinate: loc.coordinate,
                        distance: 420,
                        heading: nav.userHeading,
                        pitch: 58
                    )
                )
            }
        } else {
            withAnimation {
                cameraPosition = .automatic
            }
        }
    }
}
