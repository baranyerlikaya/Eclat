import Foundation

@main
struct CheckPlayerPull {
    static func main() {
        var pull = PlayerPull()
        pull.update(x: 1, y: 4)
        precondition(pull.distance == 4)
        precondition(!pull.shouldClose(height: 800, projected: 300))
        pull.update(x: 2, y: 36)
        precondition(pull.shouldClose(height: 800, projected: 230))
        precondition(!pull.shouldClose(height: 800, projected: 60))
        pull.update(x: 0, y: 112)
        precondition(pull.shouldClose(height: 800, projected: 112))
        pull.update(x: 0, y: -10)
        precondition(pull.distance == 0)
        var skip = PlayerPull()
        skip.update(x: -12, y: 4)
        skip.update(x: -40, y: 150)
        precondition(!skip.shouldClose(height: 400, projected: 300))
        var flick = PlayerPull()
        flick.update(x: 1, y: 24)
        precondition(flick.shouldClose(height: 844, projected: 290))
        print("Player gesture checks passed")
    }
}
