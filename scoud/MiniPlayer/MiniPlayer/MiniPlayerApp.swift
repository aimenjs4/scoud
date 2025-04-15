import SwiftUI
import MediaPlayer
import AVFoundation

@main
struct MiniPlayerApp: App {
    @StateObject private var audioManager = AudioManager()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(audioManager)
                .preferredColorScheme(.dark) // Default dark theme for aesthetic look
        }
    }
}
