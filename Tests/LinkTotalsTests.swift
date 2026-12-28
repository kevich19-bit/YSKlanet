import Darwin

@main @MainActor
struct LinkTotalsTests {
    static var checks = 0
    static let stride = MemoryLayout<ifmibdata>.stride
    static func check(_ passed: Bool, _ why: String) {
        guard passed else { fatalError(why) }
        checks += 1
    }

    static func row(_ name: String, _ down: UInt64 = 10, _ up: UInt64 = 20,
                    changed: Int32 = 1, flags: Int32 = IFF_UP) -> ifmibdata {
        var record = ifmibdata()
        withUnsafeMutableBytes(of: &record.ifmd_name) { chars in
            chars.copyBytes(from: name.utf8.prefix(chars.count))
        }
        record.ifmd_flags = UInt32(flags)
        record.ifmd_data.ifi_ibytes = down
        record.ifmd_data.ifi_obytes = up
        record.ifmd_data.ifi_lastchange.tv_sec = changed
        return record
    }

    static func table(_ rows: [ifmibdata]) -> LinkTotals {
        LinkTotals.snapshot { buffer, bytes in
            guard rows.count <= buffer.count else { return ENOMEM }
            for (i, row) in rows.enumerated() { buffer[i] = row }
            bytes = stride * rows.count
            return 0
        }
    }

    static func main() {
        check(table([]).interfaces.isEmpty, "Empty table")
        let valid = table([row("en0"), row("en12"), row("utun1"), row("lo0"), row("en"), row("en0x"),
                           row("en１"), row("en12345678901234"), row("en3", flags: 0),
                           row("en4", flags: IFF_UP | IFF_LOOPBACK), row("en5", flags: IFF_UP | IFF_RUNNING)])
        check(valid.interfaces.keys.sorted() == ["en0", "en12", "en5"], "Active enN names only, bounded ASCII")
        check(table([row("en0"), row("en0")]).interfaces.isEmpty, "Duplicate keys invalidate a snapshot")
        let maximum = table([row("en1234567890123", .max, .max)])
        check(maximum.interfaces["en1234567890123"] == .init(received: .max, sent: .max), "Max terminated name and counts")
        for size in [-1, 0, 1, stride - 1, stride + 1, stride * 65, Int.max] {
            let bad = LinkTotals.snapshot { buffer, bytes in
                buffer[0] = row("en0")
                bytes = size
                return 0
            }
            check(bad.interfaces.isEmpty, "Reject truncated or oversized output")
        }
        let bounded = LinkTotals.snapshot { buffer, bytes in
            buffer[0] = row("en1")
            buffer[1] = row("en2")
            bytes = stride
            return 0
        }
        check(Array(bounded.interfaces.keys) == ["en1"], "Respect returned length")
        var attempts = 0
        let denied = LinkTotals.snapshot { buffer, bytes in
            attempts += 1
            buffer[0] = row("en9")
            bytes = stride
            return EPERM
        }
        check(attempts == 1 && denied.interfaces.isEmpty, "No retry or partial result on access error")
        attempts = 0
        let missing = LinkTotals.snapshot { buffer, bytes in
            attempts += 1
            buffer[0] = row("en9")
            bytes = stride
            return ENOMEM
        }
        check(attempts == 2 && missing.interfaces.isEmpty, "Bounded retry and no prefix on exhaustion")
        for count in [64, 65, 1024, 1025] {
            let many = table((0..<count).map { row("en" + String($0)) })
            check(many.interfaces.count == (count > 1024 ? 0 : count), "Capacity boundary")
        }
        let limit = UInt64(1) << 32
        let old = table([row("en0", limit - 1, 9), row("en1", 1, 1)])
        let now = table([row("en0", limit + 9, limit + 9), row("en1", 11, 3), row("en2", .max, .max)])
        check(now.rates(since: old, seconds: 2) == [10, Double(limit / 2 + 1)], "Cross 4 GiB, sum existing links only")
        check(now.rates(since: now, seconds: 1) == [0,0], "Idle is a valid zero")
        let high = table([row("en0", .max - 1, .max - 2)])
        check(table([row("en0", .max, .max)]).rates(since: high, seconds: 1) == [1,2], "Subtract before Double conversion")
        check(old.rates(since: now, seconds: 2) == nil, "Both reset")
        check(table([row("en0", .max, 1)]).rates(since: old, seconds: 2) == nil, "One direction reset")
        check(table([row("en0", .max, .max, changed: 2)]).rates(since: old, seconds: 2) == nil, "Name reused")
        check(table([row("en0", 8, 8), row("en1", 9, 5)]).rates(since: old, seconds: 2) == [4,2],
              "Reset on one interface does not discard other valid deltas")
        check(missing.rates(since: now, seconds: 1) == nil && now.rates(since: missing, seconds: 1) == nil,
              "Missing data breaks the baseline")
        for interval in [-1.0, 0, 0.199, 30.001, .nan, .infinity] {
            check(now.rates(since: old, seconds: interval) == nil, "Reject unsafe or stale interval")
        }
        for interval in [0.2, 30] {
            check(now.rates(since: old, seconds: interval) != nil, "Accept valid interval boundary")
        }
        let synthetic = LinkTotals(interfaces: ["en0": .init(received: 101, sent: 80)])
        check(synthetic.rates(since: synthetic, seconds: 1) == [0,0], "Keep existing in-memory initializer")
        print("Link totals: \(checks) checks passed (synthetic ifmibdata only)")
    }
}
