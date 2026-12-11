import Foundation

@main struct VerifyArtistBrowseMatch {
    static func main() {
        precondition(ArtistCreditName.cleaned("Song • BLACKPINK") == "BLACKPINK")
        precondition(ArtistCreditName.cleaned("Video • Benson Boone") == "Benson Boone")
        precondition(ArtistCreditName.cleaned("Song") == "")
        precondition(ArtistBrowseMatch.accepts(name: "Beyoncé", title: "beyonce", browseId: "artist-page", browseType: "ARTIST"))
        precondition(ArtistBrowseMatch.accepts(name: "Coldplay", title: " Coldplay ", browseId: "UC123", browseType: nil))
        precondition(!ArtistBrowseMatch.accepts(name: "Coldplay", title: "Coldplay Tribute", browseId: "UC123", browseType: "ARTIST"))
        precondition(!ArtistBrowseMatch.accepts(name: "Coldplay", title: "Coldplay", browseId: "album-page", browseType: "ALBUM"))
        precondition(!ArtistBrowseMatch.accepts(name: "Coldplay", title: "Coldplay", browseId: "", browseType: "ARTIST"))
        print("PASS: artist browse matching")
    }
}
