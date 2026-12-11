# scoud

A music player for iPhone, written in SwiftUI. It plays the songs that are already in your Apple Music library, plus songs you import yourself.

It has four tabs. Library lists all your songs, Search finds them by title, artist or album, Import pulls in MP3, M4A and MP4 files from the Files app or videos from Photos, and Settings lets you pick an accent colour. While a song is playing, a mini player stays at the bottom of the screen. Tap it to open the full Now Playing view with the cover, seeking, and next and previous buttons.

## Run it

Open `scoud/MiniPlayer/MiniPlayer.xcodeproj` in Xcode and run it on your iPhone. The simulator has no music library, so on a real device you'll see a lot more. The first time it starts, the app asks for permission to access your music.
