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
        let display = CGRect(x: 0, y: 0, width: 1366, height: 1024)
        for screen in [display, CGRect(x: 0, y: 0, width: 744, height: 1133)] {
            precondition(PlayerPlacement.fillsDisplay(window: screen, screen: screen, scale: 2))
            for window in [screen.insetBy(dx: 0, dy: 16), screen.offsetBy(dx: 1, dy: 0),
                           screen.insetBy(dx: 80, dy: 0), .zero] {
                precondition(!PlayerPlacement.fillsDisplay(window: window, screen: screen, scale: 2))
            }
        }
        for canDock in [false, true] {
            for collapsed in [false, true] {
                precondition(PlayerPlacement.resolve(canDock: canDock, collapsed: collapsed, expanded: true) == .expanded)
                let normal = PlayerPlacement.resolve(canDock: canDock, collapsed: collapsed, expanded: false)
                precondition(normal == (canDock && !collapsed ? .dock : .bottom))
            }
        }
        print("Player gesture and placement checks passed")
    }
}
