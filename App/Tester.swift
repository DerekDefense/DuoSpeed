import Darwin
import Foundation
import Network
import Observation
import UIKit

struct PCLink {
    var interface: String
    var speed: Int?
    var wireless: Bool

    init(_ message: [String: Any]) {
        interface = message["interface"] as? String ?? "unknown"
        speed = message["speed"] as? Int
        wireless = message["wireless"] as? Bool ?? false
    }

    var line: String {
        let kind = wireless ? "Wi-Fi" : "Ethernet"
        return "PC: \(kind), " + (speed.map { "\($0) Mbps" } ?? "speed unknown")
    }

    var warning: String? {
        guard !wireless, let speed, speed < 2500 else { return nil }
        return "This port carries about \(speed * 95 / 100) Mbps at most."
    }
}

struct Step: Identifiable {
    let asked: Int
    var arrived: Double = 0
    var lost: Double = 0
    var gap: Double = 0
    var done = false
    var pcSent: Double?
    var lostPackets = 0
    var lostPerSecond: Double = 0
    var elapsed: Double = 0
    var behind = false
    var endedEarly = false
    var detail = ""
    var seconds: [String] = []
    var id: Int { asked }
    var clean: Bool { lost < 0.1 }
    var passed: Bool { done && clean && (pcSent ?? Double(asked)) >= 0.95 * Double(asked) }
}

struct Failure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

@Observable
@MainActor
final class Tester {
    static let speeds = [400, 600, 800, 900, 1000, 1100, 1200, 1500]
    static let seconds = 4.0
    static let longSeconds = 60.0
    static let behindText = "The app itself fell behind, so this result isn't about the network."
    static let noAnswer = "No answer from the PC. Check the address, that the command is running, and that DuoSpeed may use the local network (Settings, Privacy & Security, Local Network)."

    var link: PCLink?
    var status = "Enter the PC's address"
    var steps: [Step] = []
    var download: Double?
    var sustained: Step?
    var sustaining = false
    private var endLong = false
    var running = false
    var message: String?
    var verdict: String?
    var sentence: String?
    var way = "unknown"
    private(set) var pattern = "game"
    private var buffer = 0
    private var task: Task<Void, Never>?
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let way = path.usesInterfaceType(.wiredEthernet) ? "cable" : path.usesInterfaceType(.wifi) ? "Wi-Fi" : "other"
            Task { @MainActor in self?.way = way }
        }
        monitor.start(queue: DispatchQueue(label: "path"))
    }

    /// Asks the PC who it is, until it answers.
    func look(for host: String) async {
        link = nil
        guard !host.isEmpty else {
            status = "Enter the PC's address"
            return
        }
        status = "Looking for the PC…"
        try? await Task.sleep(for: .milliseconds(600))
        while !Task.isCancelled {
            if let receiver = Receiver(host: host) {
                for _ in 0..<4 where receiver.helloAnswer() == nil && !Task.isCancelled {
                    receiver.transmit(["hello": true])
                    try? await Task.sleep(for: .milliseconds(400))
                }
                let answer = receiver.helloAnswer()
                receiver.shutDown()
                if Task.isCancelled { return }
                if let answer {
                    link = PCLink(answer)
                    status = PCLink(answer).line
                    return
                }
                status = "No answer from the PC yet"
            } else {
                status = "That address can't be found"
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func start(host: String, pattern: String) {
        guard !running else { return }
        running = true
        self.pattern = pattern
        steps = []
        download = nil
        sustained = nil
        endLong = false
        message = nil
        verdict = nil
        sentence = nil
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            do {
                try await run(host: host)
                judge()
            } catch is CancellationError {
                message = "Cancelled"
            } catch let failure as Failure {
                message = failure.message
            } catch {
                message = error.localizedDescription
            }
            steps.removeAll { !$0.done }
            if sustained?.done == false { sustained = nil }
            sustaining = false
            running = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// During the long test this ends only that, and keeps what was measured.
    func cancel() {
        if sustaining {
            endLong = true
        } else {
            task?.cancel()
        }
    }

    private func run(host: String) async throws {
        guard let receiver = Receiver(host: host) else { throw Failure("That address can't be found") }
        defer { receiver.shutDown() }
        buffer = receiver.bufferGranted
        var heavy = 0
        for speed in Tester.speeds where heavy < 2 {
            try await measure(speed, seconds: Tester.seconds, long: false, with: receiver)
            if let last = steps.last, last.lost > 25 { heavy += 1 }
            try await Task.sleep(for: .milliseconds(700))
        }
        let flag = StopFlag()
        let seconds = 5.0
        let result = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { TCPDownload.run(host: host, seconds: seconds, stop: flag) }.value
        } onCancel: {
            flag.set()
        }
        try Task.checkCancellation()
        download = result
        if result == nil { message = "The TCP download didn't work" }
        if let best = steps.last(where: { $0.passed }) {
            sustaining = true
            defer { sustaining = false }
            do {
                try await measure(best.asked, seconds: Tester.longSeconds, long: true, with: receiver)
            } catch let failure as Failure {
                message = failure.message
            }
        }
    }

    private func measure(_ speed: Int, seconds: Double, long: Bool, with receiver: Receiver) async throws {
        let id = UInt32.random(in: 1...UInt32.max)
        let request: [String: Any] = ["id": Int(id), "mbps": speed, "seconds": seconds, "pattern": pattern, "size": Receiver.packetSize]
        receiver.begin(test: id)
        var step = Step(asked: speed)
        if !long { steps.append(step) }
        func publish() {
            if long {
                sustained = step
            } else {
                steps[steps.count - 1] = step
            }
        }
        publish()

        let keeper = StopFlag()
        let keepAlive = Thread {
            while !keeper.isSet {
                receiver.transmit(["keep": Int(id)])
                Thread.sleep(forTimeInterval: 0.4)
            }
        }
        receiver.transmit(request)
        keepAlive.start()
        defer { keeper.set() }

        let began = Date()
        var asked = began
        do {
            while true {
                try await Task.sleep(for: .milliseconds(200))
                let now = receiver.snapshot()
                if now.summary != nil { break }
                if long && endLong {
                    receiver.transmit(["stop": Int(id)])
                    step.endedEarly = true
                }
                let waited = Date().timeIntervalSince(began)
                if now.distinct == 0 {
                    if waited > 4 { throw Failure(Tester.noAnswer) }
                    if Date().timeIntervalSince(asked) > 0.6 {
                        receiver.transmit(request)
                        asked = Date()
                    }
                } else {
                    let span = max(Double(now.last - now.first) / 1e9, 0.1)
                    step.elapsed = span
                    step.arrived = Double(now.distinct * Receiver.packetSize) * 8 / span / 1e6
                    step.lostPackets = max(now.highest + 1 - now.distinct, 0)
                    step.lostPerSecond = Double(step.lostPackets) / span
                    step.lost = 100 * Double(step.lostPackets) / Double(now.highest + 1)
                    step.gap = Double(now.longestGap) / 1e6
                    step.behind = now.mostWaiting >= receiver.bufferGranted * 9 / 10
                    publish()
                }
                // Ended by hand, and no summary came: don't wait for the whole minute.
                if step.endedEarly && waited > step.elapsed + 3 { break }
                if waited > seconds + 4 {
                    if now.distinct == 0 { throw Failure(Tester.noAnswer) }
                    break
                }
            }
        } catch {
            receiver.transmit(["stop": Int(id)])
            throw error
        }
        try await Task.sleep(for: .milliseconds(300))

        let ran = receiver.snapshot().summary?["seconds"] as? Double ?? (step.endedEarly ? step.elapsed : seconds)
        let end = receiver.snapshot(seconds: ran)
        // Without the PC's summary, the highest number seen stands for what it sent.
        let sent = end.summary?["sent"] as? Int ?? end.highest + 1
        let span = max(ran, Double(end.last - end.first) / 1e9, 0.1)
        let gaps = receiver.gaps(sent: sent)
        step.elapsed = span
        step.pcSent = end.summary?["mbps"] as? Double
        step.arrived = Double(end.distinct * Receiver.packetSize) * 8 / span / 1e6
        step.lostPackets = max(sent - end.distinct, 0)
        step.lostPerSecond = Double(step.lostPackets) / span
        step.lost = sent > 0 ? 100 * Double(step.lostPackets) / Double(sent) : 100
        step.gap = Double(end.longestGap) / 1e6
        step.behind = end.mostWaiting >= receiver.bufferGranted * 9 / 10
        step.done = true
        let errors = end.summary?["errors"] as? Int ?? 0
        let pc = step.pcSent.map { String(format: "%.0f", $0) } ?? "?"
        var detail = "PC sent \(pc) Mbps, packets sent \(sent), received \(end.distinct), "
        detail += "duplicates \(end.duplicates), out of order \(end.outOfOrder), send errors \(errors)\n"
        detail += String(format: "  lost %.0f a second, ", step.lostPerSecond)
        detail += "separate gaps \(gaps.count), longest run lost \(gaps.longest)\n"
        let added = Double(end.longestAddedGap) / 1e6
        detail += String(format: "  longest gap %.1f ms, longest added pause %.1f ms, worst 100 ms %.0f Mbps\n", step.gap, added, end.worstWindow)
        let round = Double(end.longestRound) / 1e6
        detail += String(format: "  receiver: longest round %.1f ms, ", round)
        detail += "most waiting \(end.mostWaiting) of \(receiver.bufferGranted) bytes"
        if step.behind { detail += "\n  " + Tester.behindText }
        step.detail = detail
        if long {
            let each = receiver.perSecond(sent: sent, seconds: ran)
            step.seconds = each.enumerated().map { index, second in
                let mbps = Double(second.arrived * Receiver.packetSize) * 8 / 1e6
                return "  second \(index + 1): " + String(format: "%.0f Mbps, ", mbps) + "lost \(second.lost)"
            }
        }
        publish()
    }

    private func judge() {
        let trouble = steps.first { !$0.passed }
        let cleanUpTo = steps.prefix { $0.passed }.last?.asked
        var headline = cleanUpTo.map { "Clean up to \($0) Mbps" } ?? "Not clean even at \(Tester.speeds[0]) Mbps"
        let long = sustained
        let longFailed = long.map { !$0.clean } ?? false
        if let long, longFailed { headline = "Not clean for 60 s at \(long.asked) Mbps" }
        verdict = headline
        let full = (long.map { !$0.endedEarly && $0.clean } ?? false)
        if steps.contains(where: { $0.behind }) || long?.behind == true {
            sentence = Tester.behindText
        } else if let speed = link?.speed, speed <= 1000, let trouble, trouble.asked >= 900 {
            sentence = "Likely the PC's 1 Gbps port or a link behind it is the limit."
        } else if (cleanUpTo ?? 0) >= 1000 && full {
            let how = pattern == "game" ? "in bursts" : "evenly"
            sentence = "The network carries this rate \(how). Look next at DuoLight's receiving, decoding and packet timing."
        } else if (cleanUpTo ?? 0) >= 1000 && !longFailed {
            sentence = "The short runs were clean, but the 60 s test wasn't finished."
        } else if let trouble, let pc = trouble.pcSent, pc < 0.95 * Double(trouble.asked), !longFailed {
            sentence = "Likely the PC couldn't send that fast."
        } else {
            sentence = "Likely the Wi-Fi is the limit."
        }
    }

    var report: String {
        var name = utsname()
        uname(&name)
        let machine = withUnsafeBytes(of: &name.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        var lines: [String] = [
            "DuoSpeed \(appVersion) report",
            "Device: \(UIDevice.current.model) (\(machine)), iOS \(UIDevice.current.systemVersion)",
            "Way: \(way)",
            link.map { "\($0.line), interface \($0.interface)" } ?? "PC: unknown",
            "Pattern: \(pattern == "game" ? "like a game" : "steady")",
            "Socket buffer granted: \(buffer) bytes",
            "",
        ]
        for step in steps {
            lines.append(String(format: "%d Mbps: arrived %.0f, lost %.2f%%", step.asked, step.arrived, step.lost))
            lines.append("  " + step.detail)
        }
        lines.append(download.map { String(format: "TCP download: %.0f Mbps", $0) } ?? "TCP download: none")
        if let long = sustained {
            lines.append("")
            lines.append(String(format: "Long test, %d Mbps for %.0f s: arrived %.0f, lost %.2f%%", long.asked, long.elapsed, long.arrived, long.lost))
            if long.endedEarly { lines.append("  Ended early") }
            lines.append("  " + long.detail)
            lines += long.seconds
        }
        if let verdict, let sentence { lines += ["", verdict, sentence] }
        return lines.joined(separator: "\n")
    }
}

final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

enum TCPDownload {
    /// Returns Mbps, or nil if it didn't work. Blocks, so not for the main thread.
    static func run(host: String, seconds: Double, stop: StopFlag) -> Double? {
        guard var address = Receiver.resolve(host) else { return nil }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let started = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if started != 0 {
            var waiting = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard errno == EINPROGRESS, Darwin.poll(&waiting, 1, 3000) > 0 else { return nil }
            var error: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length)
            guard error == 0 else { return nil }
        }
        let line = "{\"tcp\":\(seconds)}\n"
        guard line.withCString({ Darwin.send(fd, $0, strlen($0), 0) }) > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        var total = 0
        var first: UInt64 = 0
        var last: UInt64 = 0
        let deadline = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + UInt64((seconds + 4) * 1e9)
        while !stop.isSet, clock_gettime_nsec_np(CLOCK_UPTIME_RAW) < deadline {
            var waiting = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard Darwin.poll(&waiting, 1, 100) > 0 else { continue }
            let length = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            if length == 0 { break }
            if length < 0 {
                if errno == EAGAIN { continue }
                break
            }
            last = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            if first == 0 { first = last }
            total += length
        }
        guard last > first else { return nil }
        return Double(total) * 8 / (Double(last - first) / 1e9) / 1e6
    }
}
