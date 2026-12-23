# PocketShelf

An independent iOS 18 library browser for Spotify. Browse saved tracks and playlists, search tracks and pin entries to the top of each page. Tap a playlist to see items where the account has access. Play requests playback on the active Spotify device (Premium required). If remote playback fails, the app opens the track link. No audio is extracted, matched or processed by BitChord.

Run `bash check.sh` and `xcodegen generate` from this directory. Open PocketShelf.xcodeproj, select a signing team and run on iPhone or iPad. The separate CI build is unsigned.

Register a Web API app in the [Spotify dashboard](https://developer.spotify.com/dashboard) and add the exact redirect URI `pocketshelf://callback`. Enter that app's **public client ID** on the login screen. Never enter a secret. Check account eligibility and allowlisting in your dashboard. Authorization uses PKCE. Disconnect clears local credentials and pins. Remove access in [Spotify account settings](https://www.spotify.com/account/apps/) to revoke access remotely.

The separation of the service, models and SwiftUI views follows the organization of [SpotifyAPIExampleApp](https://github.com/Peter-Schorn/SpotifyAPIExampleApp/tree/837e5885a347385d8f15fabbac2bbbcc5e50c58b). This implementation uses Foundation directly and includes no third-party source or Spotify app binaries. Independent project, unaffiliated with Spotify. Review Spotify branding, distribution eligibility and platform requirements before public distribution.
