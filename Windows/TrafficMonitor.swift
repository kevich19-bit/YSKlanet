import Foundation
import Observation

struct TrafficCounts: Sendable, Equatable {
    let tcp4, tcp6, udp4, udp6: Int
    let links: [String]
    let partial: Bool
    var total: Int { tcp4 + tcp6 + udp4 + udp6 }
}

struct TrafficSnapshot: Sendable, Equatable {
    struct Row: Identifiable, Sendable, Equatable {
        let id: Int32
        let label: String
        let counts: TrafficCounts
        var title: String {label + (counts.partial ? " *" : "")}
        var interfaces: String {counts.links.joined(separator:" · ")}
        func spoken(_ ru:Bool) -> String {
            let missing = counts.partial ? (ru ? ", неполные данные" : ", partial data") : ""
            return "\(label), \(interfaces), TCP IPv4 \(counts.tcp4), TCP IPv6 \(counts.tcp6), UDP IPv4 \(counts.udp4), UDP IPv6 \(counts.udp6)\(missing)"
        }
    }

    static let maxApps = 48
    let measured: Date
    let rows: [Row]
    let complete: Int
    let limited: Int
    let skipped: Int

    // Roster order stays stable during refreshes. Missing results are never zeroes.
    init(roster: [(Int32, String)], readings: [Int32: TrafficCounts], measured: Date = Date()) {
        let candidates = roster.prefix(Self.maxApps)
        let visible = candidates.compactMap { id, label -> Row? in
            guard let counts = readings[id], counts.total > 0 else {return nil}
            return Row(id:id, label:label, counts:counts)
        }
        self.measured = measured
        rows = visible
        complete = candidates.filter {readings[$0.0]?.partial == false}.count
        limited = candidates.count - complete
        skipped = roster.count - candidates.count
    }
}

/// One foreground session. A cancelled sample must not repaint a subsequent session.
@MainActor @Observable
final class TrafficMonitor {
    private(set) var live = false
    private(set) var snapshot: TrafficSnapshot?
    @ObservationIgnored private var current = UUID()
    @ObservationIgnored private var reader: Task<Void, Never>?

    func start(sample: @escaping @MainActor () async -> TrafficSnapshot?) {
        guard !live else {return}
        let token = current
        live = true
        reader = Task { [weak self] in
            while !Task.isCancelled, self?.current == token {
                guard let next = await sample(), !Task.isCancelled, self?.current == token else {break}
                self?.snapshot = next
                do {try await Task.sleep(for:.seconds(3))} catch {break}
            }
            if self?.current == token {self?.stop()}
        }
    }

    func stop() {
        current = UUID()
        reader?.cancel()
        reader = nil
        snapshot = nil
        live = false
    }

    isolated deinit {reader?.cancel()}
}
