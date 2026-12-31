import Foundation
@main struct Check {
 static func main() {
  precondition(AudioSettingsItem.allCases.allSatisfy { !$0.title.isEmpty && !$0.keywords.isEmpty })
  precondition(Set(AudioSettingsItem.allCases.map(\.id)).count == AudioSettingsItem.allCases.count)
  precondition(AudioSettingsItem.allCases.contains(.ytmCodec))
  precondition(AudioSettingsItem.ytmCodec.page == .source)
  precondition(AudioSettingsItem.ytmCodec.title == "YouTube Music Codec")
  precondition(AudioSettingsItem.ytmCodec.keywords.contains("opus") && AudioSettingsItem.ytmCodec.keywords.contains("aac"))
  precondition(AudioSettingsItem.karaoke.page == .processing)
  precondition(AudioSettingsItem.karaoke.keywords.contains("vocals"))
  precondition(KaraokePolicy.state(enabled: false, available: true, hot: true) == .off)
  precondition(KaraokePolicy.state(enabled: true, available: true, hot: true) == .cooling)
  precondition(KaraokePolicy.state(enabled: true, available: true, hot: false) == .prepare)
  precondition(KaraokePolicy.state(enabled: true, available: false, hot: true) == .unavailable)
  precondition(KaraokePolicy.initialReduction(0, four: true, backing: [1, 1, 1]) == 0.8)
  precondition(KaraokePolicy.initialReduction(0, four: true, backing: [1, 0.5, 1]) == 0)
  precondition(KaraokePolicy.initialReduction(0.4, four: false, backing: [1, 1, 1]) == 0.4)
  for mask in 0..<64 {
   let flags = (0..<6).map { mask & (1 << $0) != 0 }
   let state = KaraokePolicy.indicator(enabled: flags[0], bypass: flags[1], cooling: flags[2],
                                       failed: flags[3], ready: flags[4], limited: flags[5])
   if !flags[0] { precondition(state == .off) }
   else if flags[1] { precondition(state == .unavailable) }
   else if flags[2] { precondition(state == .cooling) }
   else if flags[3] { precondition(state == .failed) }
   else if !flags[4] { precondition(state == .preparing) }
   else { precondition(state == (flags[5] ? .limited : .ready)) }
  }
  var output = AudioSettingsReadout()
  precondition(!output.bitPerfectStatus(requested: true).contains("Active ·"))
  output.loaded = true; output.outputStarted = true; output.sourceRate = 44100; output.outputRate = 48000
  precondition(output.sampleRateStatus(requested: true).contains("44100 → 48000"))
  precondition(output.sampleRateStatus(requested: true).contains("Requested"))
  precondition(output.processingBypass == nil)
  output.bitPerfectActive = true
  precondition(output.processingBypass != nil && output.bitPerfectStatus(requested: true).contains("Active ·"))
  output.appleRenderer = true
  precondition(output.processingBypass!.contains("Apple") && !output.sampleRateStatus(requested: true).contains("Currently matched"))
  precondition(AudioSettingsReadout.pcmLabel("UNKNOWN") != "PCM 16")
  precondition(ReleaseIdentity(version: "1.0.3", build: 13).compared(to: .init(version:"1.0.3",build:12)) == .newer)
  precondition(ReleaseIdentity(version: "1.0.3", build: 7).compared(to: .init(version:"1.0.3",build:12)) == .older)
  precondition(ReleaseIdentity(version: "1.0.3", build: nil).compared(to: .init(version:"1.0.3",build:12)) == .unknownBuild)
  precondition(ReleaseIdentity(version: "1.0.10", build: 1).compared(to: .init(version:"1.0.3",build:12)) == .newer)
  precondition(ReleaseIdentity(version: "nightly", build: nil).compared(to: .init(version:"1.0.3",build:12)) == nil)
  let good = ReleaseAsset(name: "BitChord-1.0.4-build13-ios-unsigned.ipa", browser_download_url: "https://github.com/flyingsquirrel0419/BitChord/releases/download/v1.0.4/app.ipa", size: 10)
  let bad = ReleaseAsset(name: good.name, browser_download_url: "https://example.invalid/app.ipa", size: 10)
  precondition(bad.url == nil)
  precondition(AppReleaseUpdate.legacyAsset(platform: "ios", assets: [good])?.name == good.name)
  precondition(AppReleaseUpdate.legacyAsset(platform: "ios", assets: [good,good]) == nil)
  precondition(AppReleaseUpdate.legacyAsset(platform: "macos", assets: [good]) == nil)
  precondition(AppReleaseUpdate.legacyAsset(platform: "ios", assets: [good], version: "1.0.5") == nil)
  let artifact = ReleaseManifest.Artifact(platform: "ios", name: good.name, sha256: String(repeating: "a", count: 64), minimumOS: "iOS 18", installation: "sign-and-install")
  let manifest = ReleaseManifest(schema: 1, version: "1.0.4", build: 13, revision: "abc1234", artifacts: [artifact])
  precondition(manifest.artifact(for: "ios", assets: [good]) != nil)
  precondition(manifest.artifact(for: "ios", assets: [bad]) == nil)
  precondition(ReleaseManifest(schema: 2, version: "1.0.4", build: 13, revision: "abc1234", artifacts: [artifact]).artifact(for: "ios", assets: [good]) == nil)
  precondition(ReleaseIdentity(version: "1.0.4-rc1", build: 13).compared(to: .init(version:"1.0.3",build:12)) == nil)
  precondition(ReleaseIdentity(version: "1.0.4", build: 13).key != ReleaseIdentity(version: "1.0.4", build: 14).key)
  let upstream = ReleaseAsset(name: good.name, browser_download_url: good.browser_download_url.replacingOccurrences(of: "flyingsquirrel0419", with: "bagumamartin"), size: good.size)
  precondition(manifest.artifact(for: "ios", assets: [upstream]) == nil)
  print("PASS audio request/actual distinctions, bypass states, unknown formats and version/build comparison")
 }
}
