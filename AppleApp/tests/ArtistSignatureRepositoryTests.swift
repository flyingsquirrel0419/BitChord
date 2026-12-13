import Foundation

/// Standalone executable checks so the repository's Swift project does not need
/// a separate XCTest target just to exercise the pure URL and response parsing.
@main
enum ArtistSignatureRepositoryTests {
    static func main() async throws {
        try testBlankOverrideBuildsCommonsSearchAt1600Pixels()
        try testSearchTermEncodesReservedCharacters()
        let loading = ArtistSignatureRequest(browseID: "UC1", loadedArtistTitle: nil, initialTitle: "Jin", enabled: true, endpoint: "")
        let loaded = ArtistSignatureRequest(browseID: "UC1", loadedArtistTitle: "Jin", initialTitle: "Jin", enabled: true, endpoint: "")
        try expect(loading == nil && loaded?.name == "Jin", "same title must start a task once the artist loads")
        try expect(ArtistSignatureRequest(browseID: "UC1", loadedArtistTitle: "Jin", initialTitle: "Jin", enabled: false, endpoint: "") == nil, "disabled")
        let fallback = ArtistSignatureRepository.requestURL(artistName: "Jin", endpointOverride: "", autograph: true)
        try expect(fallback?.absoluteString.contains("intitle%3Aautograph") == true, "scoped autograph fallback")
        let compact = #"{"query":{"pages":{"1":{"title":"File:TaylorSwift Signature.svg","imageinfo":[{"thumburl":"https://example.org/thumb.png"}]}}}}"#
        guard case .found = ArtistSignatureRepository.parseResponse(Data(compact.utf8), requestedArtist: "Taylor Swift") else {
            throw CheckFailure.failed("compact filename")
        }
        for other in ["Choi Jin-sil", "Park Jinyoung"] {
            let reply = compact.replacingOccurrences(of: "TaylorSwift", with: other)
            try expect(ArtistSignatureRepository.parseResponse(Data(reply.utf8), requestedArtist: "Jin") == .notFound, "unrelated artist")
        }
        try expect(ArtistSignatureRepository.parseResponse(Data(#"{"batchcomplete":""}"#.utf8), requestedArtist: "Jin") == .notFound, "empty Commons search")
        try expect(ArtistSignatureRepository.parseResponse(Data(#"{"batchcomplete":"","error":{}}"#.utf8), requestedArtist: "Jin") == .failed, "API errors remain retryable")
        let scan = #"{"query":{"pages":{"1":{"title":"File:Signature of Beyonce 2020.png","imageinfo":[{"url":"https://example.org/original.png"}]}}}}"#
        guard case .found = ArtistSignatureRepository.parseResponse(Data(scan.utf8), requestedArtist: "Beyoncé") else {
            throw CheckFailure.failed("dated raster without thumbnail")
        }
        try expect(ArtistSignatureRequest(browseID: "UC2", loadedArtistTitle: " Jin - Topic ", initialTitle: "", enabled: true, endpoint: "")?.name == "Jin", "topic suffix")
        try testParseSelectsMatchingSvgThumbnail()
        try testParseRejectsUnrelatedOrMalformedResults()
        try testMissingThumbnailIsNotFound()
        try await testInvalidLookupInputsAreNotFound()
        print("artist signature repository tests passed")
    }

    private static func testBlankOverrideBuildsCommonsSearchAt1600Pixels() throws {
        let url = ArtistSignatureRepository.requestURL(artistName: "Björk", endpointOverride: "")
        try expect(url?.host == "commons.wikimedia.org", "blank override must use Commons")
        let components = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        try expect(components?.queryItems?.first(where: { $0.name == "iiurlwidth" })?.value == "1600", "Commons request must request 1600px thumbnails")
        try expect(components?.queryItems?.first(where: { $0.name == "gsrsearch" })?.value == "intitle:\"Björk\" intitle:signature", "search term must be retained")
    }

    private static func testSearchTermEncodesReservedCharacters() throws {
        let url = ArtistSignatureRepository.requestURL(artistName: "A+B & C=2", endpointOverride: "")
        let encodedQuery = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.percentEncodedQuery } ?? ""
        try expect(encodedQuery.contains("A%2BB%20%26%20C%3D2%22%20intitle%3Asignature"), "+, & and = in artist names must be percent-encoded")
    }

    private static func testParseSelectsMatchingSvgThumbnail() throws {
        let response = #"{"query":{"pages":{"1":{"title":"File:Björk_signature.svg","imageinfo":[{"url":"https://upload.wikimedia.org/original.svg","thumburl":"https://upload.wikimedia.org/thumb.png","mime":"image/svg+xml"}]},"2":{"title":"File:Björk_photo.jpg","imageinfo":[{"url":"https://upload.wikimedia.org/photo.jpg","mime":"image/jpeg"}]}}}}"#
        guard case .found(let result) = ArtistSignatureRepository.parseResponse(Data(response.utf8), requestedArtist: "Björk") else {
            throw CheckFailure.failed("parser must find the matching SVG thumbnail")
        }
        try expect(result.artistName == "Björk", "result must retain the requested artist")
        try expect(result.imageURL.absoluteString == "https://upload.wikimedia.org/thumb.png", "parser must select the thumbnail URL")
        try expect(result.isSVG, "SVG signature format must be identified")
    }

    private static func testParseRejectsUnrelatedOrMalformedResults() throws {
        let response = #"{"query":{"pages":{"1":{"title":"File:Other Artist signature.svg","imageinfo":[{"url":"https://upload.wikimedia.org/signature.svg","mime":"image/svg+xml"}]}}}}"#
        try expect(ArtistSignatureRepository.parseResponse(Data(response.utf8), requestedArtist: "Björk") == .notFound, "unrelated artists must not be selected")
        try expect(ArtistSignatureRepository.parseResponse(Data("{}".utf8), requestedArtist: "Björk") == .failed, "malformed responses must be errors")
    }

    private static func testMissingThumbnailIsNotFound() throws {
        let response = #"{"query":{"pages":{"1":{"title":"File:Björk_signature.svg","imageinfo":[{"url":"https://upload.wikimedia.org/original.svg","mime":"image/svg+xml"}]}}}}"#
        try expect(ArtistSignatureRepository.parseResponse(Data(response.utf8), requestedArtist: "Björk") == .notFound, "raw SVGs without a bounded thumbnail must be skipped")
    }

    private static func testInvalidLookupInputsAreNotFound() async throws {
        let repository = ArtistSignatureRepository()
        let emptyName = await repository.signature(for: " \n ", endpointOverride: "")
        try expect(emptyName == .notFound, "empty artist names must be definitive misses")

        let invalidURL = await repository.signature(for: "Björk", endpointOverride: "not a URL")
        try expect(invalidURL == .notFound, "invalid endpoints must be definitive misses")

        let unsupportedScheme = await repository.signature(for: "Björk", endpointOverride: "ftp://example.com/api")
        try expect(unsupportedScheme == .notFound, "unsupported endpoint schemes must be definitive misses")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw CheckFailure.failed(message) }
    }
}

private enum CheckFailure: Error {
    case failed(String)
}
