#if targetEnvironment(simulator)
import Foundation

/// Example results for the README's screenshots, without any network:   -stage results, or -stage running
extension Tester {
    func stage() -> Bool {
        guard let name = UserDefaults.standard.string(forKey: "stage") else { return false }
        link = PCLink(["interface": "enp5s0", "speed": 2500, "wireless": false])
        status = link?.line ?? ""
        let done = name != "running"
        let lost = [0, 0, 0, 0.01, 0.6, 7.4, 23, 41]
        steps = zip(Tester.speeds, lost).prefix(done ? lost.count : 4).enumerated().map { index, pair in
            var step = Step(asked: pair.0)
            step.arrived = Double(pair.0) * (1 - pair.1 / 100) * (!done && index == 3 ? 0.99 : 1)
            step.lost = pair.1
            step.lostPerSecond = Double(pair.0) * pair.1 / 100 * 1e6 / Double(Receiver.packetSize * 8)
            step.gap = [2, 2, 3, 4, 11, 38, 64, 90][index]
            step.done = done || index < 3
            return step
        }
        running = !done
        if done {
            download = 1043
            var long = Step(asked: 900)
            long.arrived = 900
            long.lost = 0.02
            long.lostPackets = 959
            long.lostPerSecond = 16
            long.elapsed = 60
            long.gap = 9
            long.done = true
            sustained = long
            verdict = "Clean up to 900 Mbps"
            sentence = "Likely the Wi-Fi is the limit."
        }
        return true
    }
}
#endif
