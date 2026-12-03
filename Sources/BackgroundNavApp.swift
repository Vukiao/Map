import SwiftUI

@main
struct BackgroundNavApp: App {
    @StateObject private var nav = NavigationManager()
    
    var body: some Scene {
        WindowGroup {
            ContentView(nav: nav)
        }
    }
}
