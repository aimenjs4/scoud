import SwiftUI
import MediaPlayer
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Models
struct LocalSong: Identifiable {
    let id: String
    let title: String
    let artist: String
    let albumTitle: String
    let artwork: UIImage?
    let duration: TimeInterval
    let url: URL?
    let mediaItem: MPMediaItem?
    
    // Initialize from MPMediaItem
    init(mediaItem: MPMediaItem) {
        self.id = String(mediaItem.persistentID)
        self.title = mediaItem.title ?? "Unknown Title"
        self.artist = mediaItem.artist ?? "Unknown Artist"
        self.albumTitle = mediaItem.albumTitle ?? "Unknown Album"
        if let artwork = mediaItem.artwork {
            self.artwork = artwork.image(at: CGSize(width: 300, height: 300))
        } else {
            self.artwork = nil
        }
        self.duration = mediaItem.playbackDuration
        self.url = nil
        self.mediaItem = mediaItem
    }
    
    // Initialize from local file
    init(id: String, title: String, artist: String, albumTitle: String, artwork: UIImage?, duration: TimeInterval, url: URL) {
        self.id = id
        self.title = title
        self.artist = artist
        self.albumTitle = albumTitle
        self.artwork = artwork
        self.duration = duration
        self.url = url
        self.mediaItem = nil
    }
}

// MARK: - Audio Manager
class AudioManager: ObservableObject {
    private var player: AVAudioPlayer?
    private var mpMusicPlayerController = MPMusicPlayerController.applicationQueuePlayer
    private var avPlayer: AVPlayer?
    
    @Published var currentTrack: LocalSong?
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var localSongs: [LocalSong] = []
    @Published var importedSongs: [LocalSong] = []
    
    private var timer: Timer?
    private var timeObserver: Any?
    
    init() {
        setupAudioSession()
        loadLocalMusic()
        loadImportedSongs()
        setupNotifications()
    }
    
    private func setupAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Failed to set up audio session: \(error)")
        }
    }
    
    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlaybackStateChanged),
            name: .MPMusicPlayerControllerPlaybackStateDidChange,
            object: mpMusicPlayerController
        )
        
        mpMusicPlayerController.beginGeneratingPlaybackNotifications()
    }
    
    @objc private func handlePlaybackStateChanged() {
        isPlaying = mpMusicPlayerController.playbackState == .playing
        
        if isPlaying {
            startTimer()
        } else {
            stopTimer()
        }
    }
    
    func loadLocalMusic() {
        // Request authorization to access media library
        MPMediaLibrary.requestAuthorization { [weak self] status in
            guard let self = self else { return }
            
            if status == .authorized {
                DispatchQueue.main.async {
                    let query = MPMediaQuery.songs()
                    if let items = query.items {
                        self.localSongs = items.map { LocalSong(mediaItem: $0) }
                    }
                }
            } else {
                print("Media library access denied")
            }
        }
    }
    
    // MARK: - Imported Songs Management
    
    private func getDocumentsDirectory() -> URL {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("ImportedSongs", isDirectory: true)
    }
    
    private func createSongsDirectoryIfNeeded() {
        let songsDirectory = getDocumentsDirectory()
        
        if !FileManager.default.fileExists(atPath: songsDirectory.path) {
            do {
                try FileManager.default.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
            } catch {
                print("Error creating songs directory: \(error)")
            }
        }
    }
    
    func loadImportedSongs() {
        createSongsDirectoryIfNeeded()
        let songsDirectory = getDocumentsDirectory()
        
        do {
            let fileURLs = try FileManager.default.contentsOfDirectory(at: songsDirectory, includingPropertiesForKeys: nil)
            
            // Get only audio files
            let audioFiles = fileURLs.filter { $0.pathExtension.lowercased() == "mp3" || $0.pathExtension.lowercased() == "mp4" || $0.pathExtension.lowercased() == "m4a" }
            
            importedSongs = []
            
            for url in audioFiles {
                // Get metadata if possible
                let asset = AVAsset(url: url)
                let metadata = asset.metadata
                
                var title = url.deletingPathExtension().lastPathComponent
                var artist = "Unknown Artist"
                var albumTitle = "Imported Songs"
                var artwork: UIImage? = nil
                
                // Extract metadata
                for item in metadata {
                    if let key = item.commonKey?.rawValue, let value = item.value {
                        switch key {
                        case "title":
                            if let stringValue = value as? String, !stringValue.isEmpty {
                                title = stringValue
                            }
                        case "artist":
                            if let stringValue = value as? String, !stringValue.isEmpty {
                                artist = stringValue
                            }
                        case "albumName":
                            if let stringValue = value as? String, !stringValue.isEmpty {
                                albumTitle = stringValue
                            }
                        case "artwork":
                            if let data = value as? Data, let image = UIImage(data: data) {
                                artwork = image
                            }
                        default:
                            break
                        }
                    }
                }
                
                // Get duration
                let playerItem = AVPlayerItem(url: url)
                let duration = CMTimeGetSeconds(playerItem.asset.duration)
                
                // Create LocalSong object
                let song = LocalSong(
                    id: url.lastPathComponent,
                    title: title,
                    artist: artist,
                    albumTitle: albumTitle,
                    artwork: artwork,
                    duration: duration.isNaN ? 0 : duration,
                    url: url
                )
                
                importedSongs.append(song)
            }
        } catch {
            print("Error loading imported songs: \(error)")
        }
    }
    
    func importSong(from sourceURL: URL, completion: @escaping (Bool) -> Void) {
        createSongsDirectoryIfNeeded()
        
        let fileName = sourceURL.lastPathComponent
        let destinationURL = getDocumentsDirectory().appendingPathComponent(fileName)
        
        // Check if file already exists
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            // File already exists, just reload the list
            self.loadImportedSongs()
            completion(true)
            return
        }
        
        do {
            // Copy the file to our app's documents directory
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            
            // Reload the imported songs list
            self.loadImportedSongs()
            completion(true)
        } catch {
            print("Error importing song: \(error)")
            completion(false)
        }
    }
    
    func deleteSong(song: LocalSong, completion: @escaping (Bool) -> Void) {
        guard let url = song.url else {
            completion(false)
            return
        }
        
        do {
            try FileManager.default.removeItem(at: url)
            
            // Reload the imported songs list
            self.loadImportedSongs()
            completion(true)
        } catch {
            print("Error deleting song: \(error)")
            completion(false)
        }
    }
    
    // MARK: - Playback
    
    func playLocalSong(_ song: LocalSong) {
        // Stop any current playback
        stopCurrentPlayback()
        
        if let mediaItem = song.mediaItem {
            // Play MediaPlayer song
            currentTrack = song
            let collection = MPMediaItemCollection(items: [mediaItem])
            mpMusicPlayerController.setQueue(with: collection)
            mpMusicPlayerController.play()
            isPlaying = true
            duration = song.duration
            startTimer()
        } else if let url = song.url {
            // Play local file with AVPlayer
            currentTrack = song
            
            avPlayer = AVPlayer(url: url)
            
            // Remove previous time observer if exists
            if let observer = timeObserver {
                avPlayer?.removeTimeObserver(observer)
                timeObserver = nil
            }
            
            // Create new time observer
            timeObserver = avPlayer?.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: DispatchQueue.main) { [weak self] time in
                guard let self = self else { return }
                self.currentTime = time.seconds
            }
            
            duration = song.duration
            avPlayer?.play()
            isPlaying = true
        }
    }
    
    private func stopCurrentPlayback() {
        // Stop AVPlayer if active
        if avPlayer != nil {
            avPlayer?.pause()
            if let observer = timeObserver {
                avPlayer?.removeTimeObserver(observer)
                timeObserver = nil
            }
            avPlayer = nil
        }
        
        // Stop MPMusicPlayerController if active
        mpMusicPlayerController.pause()
        stopTimer()
    }
    
    func playPause() {
        if let _ = currentTrack?.mediaItem {
            // Using MPMusicPlayerController
            if isPlaying {
                mpMusicPlayerController.pause()
            } else {
                mpMusicPlayerController.play()
            }
            isPlaying = !isPlaying
        } else if avPlayer != nil {
            // Using AVPlayer
            if isPlaying {
                avPlayer?.pause()
            } else {
                avPlayer?.play()
            }
            isPlaying = !isPlaying
        }
    }
    
    func skipToNext() {
        // Find next song based on current list
        guard let currentTrack = currentTrack else { return }
        
        if currentTrack.mediaItem != nil {
            // Using MPMusicPlayerController for music library songs
            mpMusicPlayerController.skipToNextItem()
        } else {
            // For imported songs, find the next in the list
            if let currentIndex = importedSongs.firstIndex(where: { $0.id == currentTrack.id }) {
                let nextIndex = (currentIndex + 1) % importedSongs.count
                playLocalSong(importedSongs[nextIndex])
            }
        }
    }
    
    func skipToPrevious() {
        guard let currentTrack = currentTrack else { return }
        
        if currentTrack.mediaItem != nil {
            // Using MPMusicPlayerController for music library songs
            mpMusicPlayerController.skipToPreviousItem()
        } else {
            // For imported songs, find the previous in the list
            if let currentIndex = importedSongs.firstIndex(where: { $0.id == currentTrack.id }) {
                let previousIndex = (currentIndex - 1 + importedSongs.count) % importedSongs.count
                playLocalSong(importedSongs[previousIndex])
            }
        }
    }
    
    func seek(to percentage: Double) {
        let targetTime = duration * percentage
        
        if currentTrack?.mediaItem != nil {
            // Using MPMusicPlayerController
            mpMusicPlayerController.currentPlaybackTime = targetTime
            currentTime = targetTime
        } else if let avPlayer = avPlayer {
            // Using AVPlayer
            let time = CMTime(seconds: targetTime, preferredTimescale: 600)
            avPlayer.seek(to: time)
        }
    }
    
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, self.currentTrack?.mediaItem != nil else { return }
            self.currentTime = self.mpMusicPlayerController.currentPlaybackTime
        }
    }
    
    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    deinit {
        mpMusicPlayerController.endGeneratingPlaybackNotifications()
        NotificationCenter.default.removeObserver(self)
        
        if let observer = timeObserver, let avPlayer = avPlayer {
            avPlayer.removeTimeObserver(observer)
        }
    }
}

// MARK: - UI Components

// File Import Picker
struct FileImportView: View {
    @EnvironmentObject private var audioManager: AudioManager
    @State private var showFileImporter = false
    @State private var showPhotosPicker = false
    @State private var selectedPhotosItems: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var importMessage = ""
    @State private var showImportMessage = false
    
    var body: some View {
        VStack {
            List {
                Section(header: Text("Import Music")) {
                    Button(action: {
                        showFileImporter = true
                    }) {
                        HStack {
                            Image(systemName: "folder")
                                .foregroundColor(.blue)
                            Text("Import from Files")
                        }
                    }
                    
                    Button(action: {
                        showPhotosPicker = true
                    }) {
                        HStack {
                            Image(systemName: "photo")
                                .foregroundColor(.blue)
                            Text("Import from Photos")
                        }
                    }
                }
                
                if !audioManager.importedSongs.isEmpty {
                    Section(header: Text("Imported Songs")) {
                        ForEach(audioManager.importedSongs) { song in
                            SongRow(song: song)
                                .contextMenu {
                                    Button(role: .destructive, action: {
                                        audioManager.deleteSong(song: song) { _ in }
                                    }) {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .onTapGesture {
                                    audioManager.playLocalSong(song)
                                }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Import Music")
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .mpeg4Movie],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    isImporting = true
                    
                    // Process each file
                    for url in urls {
                        guard url.startAccessingSecurityScopedResource() else {
                            continue
                        }
                        
                        audioManager.importSong(from: url) { _ in
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    
                    isImporting = false
                    importMessage = "Files imported successfully"
                    showImportMessage = true
                    
                case .failure(let error):
                    isImporting = false
                    importMessage = "Error importing files: \(error.localizedDescription)"
                    showImportMessage = true
                }
            }
            .photosPicker(
                isPresented: $showPhotosPicker,
                selection: $selectedPhotosItems,
                matching: .videos
            )
            .onChange(of: selectedPhotosItems) { newItems in
                isImporting = true
                
                for item in newItems {
                    item.loadTransferable(type: URL.self) { result in
                        switch result {
                        case .success(let url):
                            if let url = url {
                                audioManager.importSong(from: url) { _ in }
                            }
                        case .failure:
                            break
                        }
                    }
                }
                
                isImporting = false
                if !newItems.isEmpty {
                    importMessage = "Files imported successfully"
                    showImportMessage = true
                }
                selectedPhotosItems = []
            }
            .alert(importMessage, isPresented: $showImportMessage) {
                Button("OK", role: .cancel) { }
            }
            
            if isImporting {
                ProgressView("Importing...")
                    .padding()
            }
        }
    }
}

// Content View - Main app container
struct ContentView: View {
    @StateObject private var audioManager = AudioManager()
    @State private var selectedTab = 0
    @State private var showNowPlaying = false
    
    var body: some View {
        ZStack {
            // Main content
            TabView(selection: $selectedTab) {
                LibraryView()
                    .tabItem {
                        Label("Library", systemImage: "music.note.list")
                    }
                    .tag(0)
                
                FileImportView()
                    .tabItem {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                    .tag(1)
                
                SearchView()
                    .tabItem {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    .tag(2)
                
                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: "gear")
                    }
                    .tag(3)
            }
            
            // Mini player at bottom
            VStack {
                Spacer()
                
                if audioManager.currentTrack != nil {
                    MiniPlayerView(showNowPlaying: $showNowPlaying)
                        .frame(height: 70)
                        .background(Color(UIColor.systemBackground).opacity(0.95))
                        .shadow(color: Color.black.opacity(0.2), radius: 5, x: 0, y: -2)
                }
            }
            .ignoresSafeArea(.keyboard)
            
            // Full-screen Now Playing view
            if showNowPlaying {
                NowPlayingView(isPresented: $showNowPlaying)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
        .preferredColorScheme(.dark)
        .environmentObject(audioManager)
    }
}

// Library View - Shows all local songs
struct LibraryView: View {
    @EnvironmentObject private var audioManager: AudioManager
    @State private var searchText = ""
    
    var filteredSongs: [LocalSong] {
        if searchText.isEmpty {
            return audioManager.localSongs
        } else {
            return audioManager.localSongs.filter { song in
                song.title.localizedCaseInsensitiveContains(searchText) ||
                song.artist.localizedCaseInsensitiveContains(searchText) ||
                song.albumTitle.localizedCaseInsensitiveContains(searchText)
            }
        }
    }
    
    var body: some View {
        NavigationView {
            List {
                ForEach(filteredSongs) { song in
                    SongRow(song: song)
                        .onTapGesture {
                            audioManager.playLocalSong(song)
                        }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Your Music")
            .searchable(text: $searchText, prompt: "Search your library")
        }
    }
}

// Search View - For searching local music
struct SearchView: View {
    @EnvironmentObject private var audioManager: AudioManager
    @State private var searchText = ""
    
    var filteredSongs: [LocalSong] {
        if searchText.isEmpty {
            return []
        } else {
            // Search both local library and imported songs
            let libraryResults = audioManager.localSongs.filter { song in
                song.title.localizedCaseInsensitiveContains(searchText) ||
                song.artist.localizedCaseInsensitiveContains(searchText) ||
                song.albumTitle.localizedCaseInsensitiveContains(searchText)
            }
            
            let importedResults = audioManager.importedSongs.filter { song in
                song.title.localizedCaseInsensitiveContains(searchText) ||
                song.artist.localizedCaseInsensitiveContains(searchText) ||
                song.albumTitle.localizedCaseInsensitiveContains(searchText)
            }
            
            return libraryResults + importedResults
        }
    }
    
    var body: some View {
        NavigationView {
            VStack {
                if searchText.isEmpty {
                    VStack(spacing: 20) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 60))
                            .foregroundColor(.gray)
                        
                        Text("Search your music")
                            .font(.title2)
                            .foregroundColor(.gray)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredSongs.isEmpty {
                    Text("No results found")
                        .foregroundColor(.gray)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(filteredSongs) { song in
                            SongRow(song: song)
                                .onTapGesture {
                                    audioManager.playLocalSong(song)
                                }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Search")
            .searchable(text: $searchText, prompt: "Search songs, artists, albums")
        }
    }
}

// Settings View
struct SettingsView: View {
    @AppStorage("darkModeEnabled") private var darkModeEnabled = true
    @AppStorage("accentColor") private var accentColor = "blue"
    @EnvironmentObject private var audioManager: AudioManager
    
    let accentColors = ["blue", "purple", "pink", "red", "orange", "yellow", "green"]
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Appearance")) {
                    Toggle("Dark Mode", isOn: $darkModeEnabled)
                    
                    VStack(alignment: .leading) {
                        Text("Accent Color")
                        
                        HStack {
                            ForEach(accentColors, id: \.self) { color in
                                Circle()
                                    .fill(Color(color))
                                    .frame(width: 30, height: 30)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white, lineWidth: accentColor == color ? 2 : 0)
                                    )
                                    .onTapGesture {
                                        accentColor = color
                                    }
                            }
                        }
                    }
                }
                
                Section(header: Text("Media")) {
                    Button("Reload Media Library") {
                        audioManager.loadLocalMusic()
                    }
                    
                    Button("Reload Imported Songs") {
                        audioManager.loadImportedSongs()
                    }
                }
                
                Section(header: Text("About")) {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.gray)
                    }
                    
                    HStack {
                        Text("Made with")
                        Spacer()
                        Text("♥ & SwiftUI")
                            .foregroundColor(.gray)
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

// Song Row - Used in lists
struct SongRow: View {
    let song: LocalSong
    
    var body: some View {
        HStack(spacing: 15) {
            // Album artwork
            ZStack {
                if let artwork = song.artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 50, height: 50)
                        .cornerRadius(8)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 50, height: 50)
                    
                    Image(systemName: "music.note")
                        .font(.system(size: 20))
                        .foregroundColor(.gray)
                }
            }
            
            // Song info
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.system(size: 16, weight: .medium))
                    .lineLimit(1)
                
                Text(song.artist)
                    .font(.system(size: 14))
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }
            
            Spacer()
            
            // Duration
            Text(formatDuration(song.duration))
                .font(.system(size: 14))
                .foregroundColor(.gray)
        }
        .padding(.vertical, 6)
    }
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// Mini Player View - Appears at bottom of screen
struct MiniPlayerView: View {
    @EnvironmentObject private var audioManager: AudioManager
    @Binding var showNowPlaying: Bool
    
    var body: some View {
        if let currentTrack = audioManager.currentTrack {
            HStack(spacing: 12) {
                // Album artwork
                ZStack {
                    if let artwork = currentTrack.artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 40, height: 40)
                            .cornerRadius(6)
                    } else {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: 40, height: 40)
                        
                        Image(systemName: "music.note")
                            .font(.system(size: 16))
                            .foregroundColor(.gray)
                    }
                }
                
                // Song info
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentTrack.title)
                        .font(.system(size: 15, weight: .medium))
                        .lineLimit(1)
                    
                    Text(currentTrack.artist)
                        .font(.system(size: 13))
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
                
                Spacer()
                
                // Controls
                HStack(spacing: 24) {
                    Button(action: {
                        audioManager.playPause()
                    }) {
                        Image(systemName: audioManager.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22))
                    }
                    
                    Button(action: {
                        audioManager.skipToNext()
                    }) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 22))
                    }
                }
                .foregroundColor(.primary)
                .padding(.trailing)
            }
            .padding(.leading)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring()) {
                    showNowPlaying = true
                }
            }
        }
    }
}

// Now Playing View - Full screen player
struct NowPlayingView: View {
    @EnvironmentObject private var audioManager: AudioManager
    @Binding var isPresented: Bool
    @State private var dragOffset: CGFloat = 0
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Background
                Color(UIColor.systemBackground)
                    .ignoresSafeArea()
                
                // Content
                VStack(spacing: 30) {
                    // Header with close button
                    HStack {
                        Button(action: {
                            withAnimation(.spring()) {
                                isPresented = false
                            }
                        }) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundColor(.primary)
                        }
                        
                        Spacer()
                        
                        Text("Now Playing")
                            .font(.headline)
                        
                        Spacer()
                        
                        Button(action: {
                            // Additional options
                        }) {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundColor(.primary)
                        }
                    }
                    .padding(.horizontal)
                    
                    Spacer()
                    
                    // Album artwork
                    if let currentTrack = audioManager.currentTrack, let artwork = currentTrack.artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: min(geometry.size.width - 80, 300), height: min(geometry.size.width - 80, 300))
                            .cornerRadius(16)
                            .shadow(color: Color.black.opacity(0.2), radius: 20, x: 0, y: 10)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(Color.gray.opacity(0.3))
                                .frame(width: min(geometry.size.width - 80, 300), height: min(geometry.size.width - 80, 300))
                            
                            Image(systemName: "music.note")
                                .font(.system(size: 80))
                                .foregroundColor(.gray)
                        }
                    }
                    
                    Spacer()
                    
                    // Track info
                    if let currentTrack = audioManager.currentTrack {
                        VStack(spacing: 8) {
                            Text(currentTrack.title)
                                .font(.system(size: 24, weight: .bold))
                                .multilineTextAlignment(.center)
                            
                                                     Text(currentTrack.artist)
                                                         .font(.system(size: 18))
                                                         .foregroundColor(.gray)
                                                         .multilineTextAlignment(.center)
                                                     
                                                     Text(currentTrack.albumTitle)
                                                         .font(.system(size: 16))
                                                         .foregroundColor(.gray.opacity(0.8))
                                                         .multilineTextAlignment(.center)
                                                 }
                                                 .padding(.horizontal, 20)
                                             }
                                             
                                             // Playback progress
                                             VStack(spacing: 8) {
                                                 Slider(
                                                     value: Binding(
                                                         get: { audioManager.currentTime / max(audioManager.duration, 1) },
                                                         set: { audioManager.seek(to: $0) }
                                                     ),
                                                     in: 0...1,
                                                     step: 0.01
                                                 )
                                                 .accentColor(.primary)
                                                 
                                                 HStack {
                                                     Text(formatTime(audioManager.currentTime))
                                                         .font(.system(size: 12))
                                                         .foregroundColor(.gray)
                                                     
                                                     Spacer()
                                                     
                                                     Text(formatTime(audioManager.duration))
                                                         .font(.system(size: 12))
                                                         .foregroundColor(.gray)
                                                 }
                                             }
                                             .padding(.horizontal)
                                             
                                             // Playback controls
                                             HStack(spacing: 40) {
                                                 Button(action: {
                                                     audioManager.skipToPrevious()
                                                 }) {
                                                     Image(systemName: "backward.fill")
                                                         .font(.system(size: 28))
                                                         .foregroundColor(.primary)
                                                 }
                                                 
                                                 Button(action: {
                                                     audioManager.playPause()
                                                 }) {
                                                     Image(systemName: audioManager.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                                         .font(.system(size: 72))
                                                         .foregroundColor(.primary)
                                                 }
                                                 
                                                 Button(action: {
                                                     audioManager.skipToNext()
                                                 }) {
                                                     Image(systemName: "forward.fill")
                                                         .font(.system(size: 28))
                                                         .foregroundColor(.primary)
                                                 }
                                             }
                                             
                                             Spacer()
                                         }
                                         .padding(.vertical, 40)
                                     }
                                 }
                                 .gesture(
                                     DragGesture()
                                         .onChanged { value in
                                             if value.translation.height > 0 {
                                                 dragOffset = value.translation.height
                                             }
                                         }
                                         .onEnded { value in
                                             if dragOffset > 100 {
                                                 withAnimation(.spring()) {
                                                     isPresented = false
                                                 }
                                             }
                                             dragOffset = 0
                                         }
                                 )
                             }
                             
                             private func formatTime(_ time: TimeInterval) -> String {
                                 let minutes = Int(time) / 60
                                 let seconds = Int(time) % 60
                                 return String(format: "%d:%02d", minutes, seconds)
                             }
                         }

                         // Helper functions
                         func formatDuration(_ duration: TimeInterval) -> String {
                             let minutes = Int(duration) / 60
                             let seconds = Int(duration) % 60
                             return String(format: "%d:%02d", minutes, seconds)
                         }

                       

                         // Helper extensions
                         extension UTType {
                             static var audio: UTType {
                                 UTType(tag: "audio", tagClass: .mimeType, conformingTo: nil) ?? .audiovisualContent
                             }
                             
                             static var mp3: UTType {
                                 UTType(tag: "mp3", tagClass: .filenameExtension, conformingTo: .audio) ?? .audio
                             }
                             
                             static var mpeg4Audio: UTType {
                                 UTType(tag: "m4a", tagClass: .filenameExtension, conformingTo: .audio) ?? .audio
                             }
                             
                             static var mpeg4Movie: UTType {
                                 UTType(tag: "mp4", tagClass: .filenameExtension, conformingTo: .movie) ?? .movie
                             }
                         }
