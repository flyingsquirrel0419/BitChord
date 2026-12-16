var queue = DirectAudioBuffer()
precondition(queue.target == 5)
for _ in 0..<5 { precondition(queue.enqueue()) }
// 160 ms without input still leaves a packet in reserve.
for _ in 0..<4 { queue.rendered(expectingAudio: true) }
precondition(queue.queued == 1 && queue.drains == 0)
queue.rendered(expectingAudio: false)
precondition(queue.target == 5 && queue.drains == 0)
for n in 1...6 {
    for _ in 0..<12 { precondition(queue.enqueue()) }
    precondition(!queue.enqueue() && queue.drops == n)
    for _ in 0..<13 { queue.rendered(expectingAudio: true) }
    precondition(queue.queued == 0 && queue.target == min(5 + n, 8) && queue.drains == n)
}
var timing = DirectPacketTiming()
precondition(timing.observe(0) != nil)
precondition(timing.observe(0.04) == nil)
precondition(timing.observe(0.21) == nil)
timing.resetGap()
precondition(timing.observe(11) == "packets=3 maxGapMs=170 gaps120ms=1")
precondition(timing.flush() == nil)
print("Direct audio burst, pause, recovery, bounds and timing passed")
