import Foundation

let feed = ["Recents", "New releases", "  LiSTEN again\n"]
let off = HomeSpeedDial.layout(feed, enabled: false)
precondition(off.dial == nil && off.order == [0, 1, 2])
let on = HomeSpeedDial.layout(feed, enabled: true)
precondition(on.dial == 2 && on.order == [2, 0, 1])
for title in ["다시 듣기", "もう一度聴く", "Nghe lại", "Speed dial", "스피드 다이얼", "Putar ulang"] {
    let only = HomeSpeedDial.layout([title], enabled: true)
    precondition(only.dial == 0 && only.order == [0])
    let multiple = HomeSpeedDial.layout([nil, title, "Listen again"], enabled: true)
    precondition(multiple.dial == 1 && multiple.order == [1, 0, 2])
}
precondition(HomeSpeedDial.layout([], enabled: true).order.isEmpty)
let missing = HomeSpeedDial.layout(["Recents", nil, "Listen again this week"], enabled: true)
precondition(missing.dial == nil && missing.order == [0, 1, 2])
precondition(HomeSpeedDial.tileSide(width: 0) == 76)
precondition(HomeSpeedDial.tileSide(width: 340) == 108)
precondition(HomeSpeedDial.tileSide(width: 1024) == 136)
print("Speed Dial matching, promotion, fallbacks and sizing passed")
