import SwiftUI
import MapKit

struct ContentView: View {
    @StateObject private var nav = NavigationManager()
    @State private var cameraPosition: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var searchText: String = ""
    @State private var searchResults: [MKMapItem] = []
    
    var body: some View {
        ZStack(alignment: .top) {
            Map(position: $cameraPosition) {
                UserAnnotation()
                if let route = nav.route {
                    MapPolyline(route.polyline)
                        .stroke(.blue, lineWidth: 6)
                }
            }
            .ignoresSafeArea()
            
            VStack(spacing: 10) {
                // Thanh tìm kiếm địa điểm
                HStack {
                    TextField("Nhập điểm đến...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { searchPlaces() }
                    Button("Tìm") { searchPlaces() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)
                
                // Danh sách kết quả tìm kiếm
                if !searchResults.isEmpty {
                    List(searchResults, id: \.self) { item in
                        Button {
                            nav.startNavigation(to: item.placemark.coordinate)
                            searchResults = []
                            searchText = item.name ?? ""
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name ?? "Địa điểm").font(.headline)
                                Text(item.placemark.title ?? "").font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                    .cornerRadius(12)
                    .padding(.horizontal)
                }
                
                Spacer()
                
                // Thẻ trạng thái dẫn đường
                if nav.isNavigating {
                    VStack(spacing: 8) {
                        Text("\(Int(nav.distanceToNextTurn)) m")
                            .font(.largeTitle.bold())
                        Text(nav.currentInstruction)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                        Button("Dừng dẫn đường") {
                            nav.stopNavigation()
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.ultraThinMaterial)
                    .cornerRadius(16)
                    .padding()
                }
            }
        }
    }
    
    private func searchPlaces() {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = searchText
        MKLocalSearch(request: request).start { response, _ in
            searchResults = response?.mapItems ?? []
        }
    }
}
