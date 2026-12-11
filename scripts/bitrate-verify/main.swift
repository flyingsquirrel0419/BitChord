import Foundation

@main struct VerifyAverageBitrate {
    static func main() {
        precondition(AverageBitrate.kbps(bytes: 27_562_500, duration: 210) == 1050)
        precondition(AverageBitrate.kbps(bytes: 0, duration: 210) == nil)
        precondition(AverageBitrate.kbps(bytes: 100, duration: 0) == nil)
        precondition(AverageBitrate.kbps(bytes: 100, duration: .nan) == nil)
        precondition(!AverageBitrate.isComplete(growing: true, completed: false, failed: false))
        precondition(AverageBitrate.isComplete(growing: true, completed: true, failed: false))
        precondition(!AverageBitrate.isComplete(growing: false, completed: true, failed: true))
        print("PASS: complete file average bitrate and invalid inputs")
    }
}
