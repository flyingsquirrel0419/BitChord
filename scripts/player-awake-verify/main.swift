import Foundation

let first = UUID(), second = UUID()
for previous in [false, true] {
    var requests = PlayerWakeRequests()
    precondition(requests.update(first, awake: false, current: previous) == nil)
    precondition(requests.update(first, awake: true, current: previous) == true)
    precondition(requests.update(first, awake: true, current: true) == nil)
    precondition(requests.update(second, awake: true, current: true) == nil)
    precondition(requests.update(first, awake: false, current: true) == nil)
    precondition(requests.update(first, awake: false, current: true) == nil)
    precondition(requests.update(second, awake: false, current: true) == previous)
    precondition(requests.update(first, awake: true, current: !previous) == true)
    precondition(requests.update(first, awake: false, current: true) == !previous)
}
print("Player idle timer ownership and restoration passed")
