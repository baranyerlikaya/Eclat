import Foundation
import Network
import os

/// Whether the network the device is on right now costs the listener: mobile data or a
/// personal hotspot (expensive), or Low Data Mode (constrained). Read when a song's stream
/// is chosen, so the choice follows the listener from Wi‑Fi onto the street.
nonisolated public final class NetworkPath: Sendable {
    public static let shared = NetworkPath()
    /// One consumer, the application model. Buffer the initial callback for cold launches.
    public let connectivity: AsyncStream<Bool>

    private struct State {
        var online: Bool?
        var isExpensive = false
        var isConstrained = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let monitor = NWPathMonitor()

    private init() {
        let (events, output) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        connectivity = events
        monitor.pathUpdateHandler = { [state] path in
            let online = path.status == .satisfied
            state.withLock {
                $0.online = online
                $0.isExpensive = path.isExpensive
                $0.isConstrained = path.isConstrained
            }
            output.yield(online)
        }
        monitor.start(queue: DispatchQueue(label: "Koda.NetworkPath", qos: .utility))
    }

    var online: Bool? { state.withLock { $0.online } }
    var isExpensive: Bool { state.withLock { $0.isExpensive } }
    var isConstrained: Bool { state.withLock { $0.isConstrained } }
}
