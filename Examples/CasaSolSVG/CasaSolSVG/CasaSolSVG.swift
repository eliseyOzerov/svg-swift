import SwiftUI
import SwiftSVG

@main
struct CasaSolSVGApp: App {
    var body: some Scene {
        WindowGroup {
            SVG("CasaSol")
                .preservingOriginalColors()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
    }
}
