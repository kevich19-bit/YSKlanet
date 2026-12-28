import Darwin

/// Only active enN interfaces. Changes to an interface invalidate its previous baseline.
struct LinkTotals: Equatable, Sendable {
    struct DataPoint: Equatable, Sendable {
        let received: UInt64
        let sent: UInt64
    }

    var interfaces: [String: DataPoint]
    private var lastChange = [String: Int64]()

    init(interfaces: [String: DataPoint] = [:]) {
        self.interfaces = interfaces
    }

    /// The caller fills typed records and returns errno, or zero on success.
    /// Bound both memory and retries. A short or failed read invalidates the
    /// entire baseline, even if some complete records have already arrived.
    static func snapshot(_ copy: (UnsafeMutableBufferPointer<ifmibdata>, inout Int) -> Int32) -> Self {
        let stride = MemoryLayout<ifmibdata>.stride
        guard stride == MemoryLayout<ifmibdata>.size else { return Self() }
        for capacity in [64, 1024] {
            var rows = Array(repeating: ifmibdata(), count: capacity)
            var bytes = capacity * stride
            let status = rows.withUnsafeMutableBufferPointer { copy($0, &bytes) }
            if status == ENOMEM { continue }
            guard status == 0, bytes > 0, bytes <= capacity * stride, bytes % stride == 0 else { return Self() }
            var totals = Self()
            for row in rows.prefix(bytes / stride) {
                guard row.ifmd_flags & UInt32(IFF_UP) != 0, row.ifmd_flags & UInt32(IFF_LOOPBACK) == 0,
                      let name = interfaceName(row) else { continue }
                guard totals.interfaces[name] == nil else { return Self() }
                let data = row.ifmd_data
                totals.interfaces[name] = DataPoint(received: data.ifi_ibytes, sent: data.ifi_obytes)
                let changed = data.ifi_lastchange
                totals.lastChange[name] = Int64(changed.tv_sec) * 1_000_000 + Int64(changed.tv_usec)
            }
            return totals
        }
        return Self()
    }

    private static func interfaceName(_ row: ifmibdata) -> String? {
        withUnsafeBytes(of: row.ifmd_name) { chars in
            guard let end = chars.firstIndex(of: 0), end > 2, chars.starts(with: "en".utf8),
                  chars[2..<end].allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else { return nil }
            return String(decoding: chars[..<end], as: UTF8.self)
        }
    }

    func deltas(since before: LinkTotals) -> [String: DataPoint] {
        var valid = [String: DataPoint]()
        for (port, n) in interfaces {
            guard let old = before.interfaces[port], lastChange[port] == before.lastChange[port],
                  n.received >= old.received, n.sent >= old.sent else { continue }
            valid[port] = DataPoint(received: n.received - old.received, sent: n.sent - old.sent)
        }
        return valid
    }

    func rates(since before: LinkTotals, seconds: Double) -> [Double]? {
        guard seconds.isFinite, (0.2...30).contains(seconds) else { return nil }
        let valid = deltas(since: before)
        guard !valid.isEmpty else { return nil }
        var incoming = 0.0, outgoing = 0.0
        for n in valid.values {
            incoming += Double(n.received)
            outgoing += Double(n.sent)
        }
        return [incoming / seconds, outgoing / seconds]
    }
}
