import Darwin
import Foundation

struct Snapshot {
    var distinct = 0
    var duplicates = 0
    var outOfOrder = 0
    var highest = -1
    var first: UInt64 = 0
    var last: UInt64 = 0
    var longestGap: UInt64 = 0
    /// The longest pause beyond the one the sender made itself.
    var longestAddedGap: UInt64 = 0
    /// The arrival in the worst 100 ms of the test, in Mbps.
    var worstWindow: Double = 0
    /// The longest time between two rounds of the receive loop, and the most bytes found waiting in the socket.
    var longestRound: UInt64 = 0
    var mostWaiting = 0
    var summary: [String: Any]?
}

/// One UDP socket to the PC, read by a thread of its own that only counts.
final class Receiver: @unchecked Sendable {
    static let packetSize = 1408
    private static let words = 1 << 19
    private static let window: UInt64 = 100_000_000

    private(set) var bufferGranted = 0
    private let fd: Int32
    private var address: sockaddr_in
    private let lock = NSLock()
    private var stopped = false

    // Everything below is guarded by the lock.
    private var test: UInt32 = 0
    private var counts = Snapshot()
    private var lastSent: UInt64 = 0
    private var seen = [UInt64](repeating: 0, count: Receiver.words)
    private var windows = [Int](repeating: 0, count: 128)
    private var firstSent: UInt64 = 0
    private var arrivals = [Int](repeating: 0, count: 70)
    private var highestIn = [Int](repeating: -1, count: 70)
    private var lastRound: UInt64 = 0
    private var hello: [String: Any]?

    init?(host: String) {
        guard let address = Receiver.resolve(host) else { return nil }
        self.address = address
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        for size in [8 << 20, 6 << 20, 4 << 20, 3 << 20, 2 << 20, 1 << 20, 512 << 10] {
            var asked = Int32(size)
            if setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &asked, socklen_t(MemoryLayout<Int32>.size)) == 0 { break }
        }
        var granted: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_RCVBUF, &granted, &length)
        bufferGranted = Int(granted)
        let thread = Thread { self.readLoop() }
        thread.qualityOfService = .userInteractive
        thread.threadPriority = 1.0
        thread.start()
    }

    static func resolve(_ host: String) -> sockaddr_in? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        var list: UnsafeMutablePointer<addrinfo>?
        guard !host.isEmpty, getaddrinfo(host, "48123", &hints, &list) == 0, let found = list else { return nil }
        defer { freeaddrinfo(list) }
        guard let raw = found.pointee.ai_addr else { return nil }
        return raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
    }

    func shutDown() {
        lock.withLock { stopped = true }
    }

    func transmit(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        var target = address
        lock.withLock {
            guard !stopped else { return }
            data.withUnsafeBytes { bytes in
                withUnsafePointer(to: &target) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        _ = sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    func begin(test id: UInt32) {
        lock.withLock {
            test = id
            counts = Snapshot()
            lastSent = 0
            firstSent = 0
            lastRound = 0
            for i in seen.indices { seen[i] = 0 }
            for i in windows.indices { windows[i] = 0 }
            for i in arrivals.indices {
                arrivals[i] = 0
                highestIn[i] = -1
            }
        }
    }

    func helloAnswer() -> [String: Any]? {
        lock.withLock { hello }
    }

    /// `seconds` is how long the test ran, for the worst 100 ms. A silence at the end counts.
    func snapshot(seconds: Double = 0) -> Snapshot {
        lock.withLock {
            var result = counts
            let whole = min(Int(seconds * 10) - 1, windows.count)
            if whole > 0, let least = windows.prefix(whole).min() {
                result.worstWindow = Double(least) * Double(Receiver.packetSize) * 8 / 0.1 / 1e6
            }
            return result
        }
    }

    /// Of the `sent` packets: how many separate gaps there were, and the longest run that went missing.
    func gaps(sent: Int) -> (count: Int, longest: Int) {
        lock.withLock {
            var count = 0
            var longest = 0
            var run = 0
            var number = 0
            let total = min(sent, Receiver.words * 64)
            while number < total {
                let word = seen[number / 64]
                if number % 64 == 0, word == UInt64.max, number + 64 <= total {
                    run = 0
                    number += 64
                    continue
                }
                if word & (1 << UInt64(number % 64)) == 0 {
                    if run == 0 { count += 1 }
                    run += 1
                    longest = max(longest, run)
                } else {
                    run = 0
                }
                number += 1
            }
            return (count, longest)
        }
    }

    /// Arrived and lost packets for each second of sending. A silent second shares the next one's loss.
    func perSecond(sent: Int, seconds: Double) -> [(arrived: Int, lost: Int)] {
        lock.withLock {
            let whole = max(1, min(Int(seconds.rounded()), arrivals.count))
            var result: [(arrived: Int, lost: Int)] = []
            var before = -1
            var silent = 0
            for second in 0..<whole {
                let isLast = second == whole - 1
                let top = isLast ? max(sent - 1, highestIn[second]) : highestIn[second]
                if arrivals[second] == 0 && !isLast {
                    silent += 1
                    continue
                }
                let missing = max(top - before - arrivals[second], 0)
                let share = missing / (silent + 1)
                for _ in 0..<silent { result.append((0, share)) }
                result.append((arrivals[second], missing - share * silent))
                before = max(before, top)
                silent = 0
            }
            return result
        }
    }

    private func readLoop() {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 2048, alignment: 8)
        defer {
            buffer.deallocate()
            Darwin.close(fd)
        }
        while true {
            var waiting = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = Darwin.poll(&waiting, 1, 50)
            lock.lock()
            if stopped {
                lock.unlock()
                return
            }
            let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            if lastRound > 0 { counts.longestRound = max(counts.longestRound, now - lastRound) }
            lastRound = now
            var failed = false
            if ready > 0 {
                counts.mostWaiting = max(counts.mostWaiting, Int(bytesWaiting(fd)))
                // Bounded, so that the screen gets the lock even under a flood.
                for _ in 0..<256 {
                    let length = recv(fd, buffer.baseAddress, buffer.count, Int32(MSG_DONTWAIT))
                    if length <= 0 {
                        failed = length < 0 && errno != EAGAIN
                        break
                    }
                    count(buffer, length)
                }
            }
            lock.unlock()
            if failed { usleep(10_000) }
        }
    }

    private func count(_ buffer: UnsafeMutableRawBufferPointer, _ length: Int) {
        if length == Receiver.packetSize, UInt32(bigEndian: buffer.load(as: UInt32.self)) == 0x4453_5044 {
            guard UInt32(bigEndian: buffer.load(fromByteOffset: 4, as: UInt32.self)) == test else { return }
            let number = UInt64(bigEndian: buffer.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
            let sent = UInt64(bigEndian: buffer.loadUnaligned(fromByteOffset: 16, as: UInt64.self))
            guard number < UInt64(Receiver.words * 64) else { return }
            let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let word = Int(number / 64)
            let bit: UInt64 = 1 << (number % 64)
            if seen[word] & bit != 0 {
                counts.duplicates += 1
                return
            }
            seen[word] |= bit
            if Int(number) < counts.highest { counts.outOfOrder += 1 }
            counts.highest = max(counts.highest, Int(number))
            if counts.distinct == 0 {
                counts.first = now
            } else {
                let gap = now - counts.last
                counts.longestGap = max(counts.longestGap, gap)
                let planned = sent > lastSent ? sent - lastSent : 0
                if gap > planned { counts.longestAddedGap = max(counts.longestAddedGap, gap - planned) }
            }
            counts.distinct += 1
            counts.last = now
            lastSent = sent
            if firstSent == 0 { firstSent = sent }
            let second = sent > firstSent ? Int((sent - firstSent) / 1_000_000_000) : 0
            if second < arrivals.count {
                arrivals[second] += 1
                highestIn[second] = max(highestIn[second], Int(number))
            }
            let slot = Int((now - counts.first) / Receiver.window)
            if slot < windows.count { windows[slot] += 1 }
        } else if length > 1, buffer.load(as: UInt8.self) == UInt8(ascii: "{") {
            let data = Data(bytes: buffer.baseAddress!, count: length)
            guard let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            if message["hello"] != nil {
                hello = message
            } else if let id = message["summary"] as? Int, id == Int(test) {
                counts.summary = message
            }
        }
    }
}
