import AVFoundation
import GolfCore

/// Every sound is made in code, once, when the game starts. There are no audio files.
final class Sound {
    enum Clip: CaseIterable { case drive, iron, putt, bounce, sand, splash, cup, leaves, wood, pin, tick, click, cheer, big, aww, whoosh }
    private let engine = AVAudioEngine(), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var clips: [Clip: AVAudioPCMBuffer] = [:], players: [AVAudioPlayerNode] = [], next = 0, air: AVAudioPlayerNode?, airs: [Theme: AVAudioPCMBuffer] = [:], theme: Theme?, ready = false
    var on = true { didSet { engine.mainMixerNode.outputVolume = on ? 1 : 0 } }

    func start() {
        guard !ready else { return }; ready = true
        for c in Clip.allCases { clips[c] = buffer(Self.make(c)) }; for t in [Theme.park, .desert, .islands, .links] { airs[t] = buffer(Self.outdoors(t)) }
        for _ in 0..<8 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format); players.append(p) }; let a = AVAudioPlayerNode(); engine.attach(a); engine.connect(a, to: engine.mainMixerNode, format: format); air = a; a.volume = 0.5
        do { try engine.start(); players.forEach { $0.play() } } catch { NSLog("No sound: \(error)"); ready = false }; engine.mainMixerNode.outputVolume = on ? 1 : 0; if let t = theme { theme = nil; outside(t) }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in guard let self else { return }; try? self.engine.start(); self.players.forEach { $0.play() }; if let t = self.theme { self.theme = nil; self.outside(t) } }
    }
    func play(_ c: Clip, _ volume: Double = 1) { guard ready, on, engine.isRunning, volume > 0.02, let b = clips[c] else { return }; let p = players[next]; next = (next + 1) % players.count; p.volume = Float(min(volume, 1)); p.scheduleBuffer(b, at: nil, options: .interrupts); p.play() }
    func outside(_ t: Theme) { guard t != theme else { return }; theme = t; guard ready, engine.isRunning, let a = air, let b = airs[t] else { return }; a.stop(); a.scheduleBuffer(b, at: nil, options: .loops); a.play() }
    private func buffer(_ s: [Float]) -> AVAudioPCMBuffer { let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!; b.frameLength = b.frameCapacity; s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }; return b }

    static let rate = 44100.0
    private struct Low { var y = 0.0; mutating func step(_ x: Double, _ hz: Double) -> Double { y += (x - y) * min(hz * 2 * .pi / rate, 1); return y } }
    static func make(_ c: Clip) -> [Float] {
        var r = RNG(17), a = Low(), b = Low(), d = Low(); let tau = 2 * Double.pi
        func fill(_ sec: Double, _ f: (Double) -> Double) -> [Float] { (0..<Int(sec * rate)).map { let t = Double($0) / rate; return Float(tanh(f(t)) * min(1, (sec - t) * 60)) } }
        func w() -> Double { r.next(-1, 1) }
        switch c {
        case .drive: return fill(0.35) { t in let n = w(); return (n - a.step(n, 1800)) * exp(-t * 190) * 1.7 + sin(tau * 1850 * t) * exp(-t * 42) * 0.32 + sin(tau * 2930 * t) * exp(-t * 60) * 0.18 + sin(tau * 190 * t) * exp(-t * 45) * 0.7 }
        case .iron: return fill(0.3) { t in let n = w(); return (n - a.step(n, 1200)) * exp(-t * 210) * 1.4 + sin(tau * 240 * t) * exp(-t * 60) * 0.7 + b.step(n, 900) * exp(-t * 26) * 1.5 + sin(tau * 3300 * t) * exp(-t * 90) * 0.12 }
        case .putt: return fill(0.12) { t in sin(tau * 1500 * t) * exp(-t * 110) * 0.45 + sin(tau * 620 * t) * exp(-t * 90) * 0.35 + w() * exp(-t * 500) * 0.3 }
        case .bounce: return fill(0.2) { t in sin(tau * (95 * t + 1.2 * (1 - exp(-t * 60)))) * exp(-t * 32) * 0.9 + a.step(w(), 700) * exp(-t * 45) * 1.2 }
        case .sand: return fill(0.35) { t in let n = w(); return (a.step(n, 3800) - b.step(n, 500)) * exp(-t * 15) * 1.1 + sin(tau * 80 * t) * exp(-t * 40) * 0.5 }
        case .splash: return fill(1.1) { t in let n = w(), k = min(t * 40, 1); var y = (a.step(n, 2600) - b.step(n, 300)) * k * exp(-t * 5) * 1.2; for (at, hz) in [(0.12, 420.0), (0.22, 610), (0.31, 380), (0.45, 720), (0.6, 540)] where t > at { let q = t - at; y += sin(tau * (hz * q + hz * 3 * q * q)) * exp(-q * 34) * 0.28 }; return y }
        case .cup: return fill(0.6) { t in var y = 0.0; for (at, g) in [(0.0, 1.0), (0.075, 0.6), (0.135, 0.42), (0.18, 0.3), (0.215, 0.2)] where t >= at { let q = t - at; y += g * (sin(tau * 510 * q) * exp(-q * 48) + sin(tau * 1240 * q) * exp(-q * 75) * 0.5 + sin(tau * 205 * q) * exp(-q * 34) * 0.6) }; return y * 0.8 }
        case .leaves: return fill(0.4) { t in let n = w(); return (n - a.step(n, 2500)) * (0.5 + 0.5 * sin(t * 90 + 4 * d.step(n, 30))) * sin(min(t / 0.4, 1) * .pi) * 0.45 }
        case .wood: return fill(0.25) { t in sin(tau * 330 * t) * exp(-t * 38) * 0.8 + sin(tau * 795 * t) * exp(-t * 55) * 0.5 + a.step(w(), 2000) * exp(-t * 120) }
        case .pin: return fill(0.7) { t in (sin(tau * 1130 * t) * 0.5 + sin(tau * 2710 * t) * 0.3 + sin(tau * 4100 * t) * 0.15) * exp(-t * 9) * 0.6 }
        case .tick: return fill(0.03) { t in sin(tau * 2100 * t) * exp(-t * 220) * 0.16 }
        case .click: return fill(0.09) { t in sin(tau * 880 * t) * exp(-t * 60) * 0.22 + sin(tau * 1320 * t) * exp(-t * 80) * 0.14 }
        case .whoosh: return fill(0.35) { t in let u = t / 0.35, n = w(), hz = 400 + 2200 * sin(u * .pi); return (a.step(n, hz) - b.step(n, hz * 0.35)) * sin(u * .pi) * 0.7 }
        case .cheer, .big:       // a crowd: hundreds of claps, and for the big moments voices as well
            let sec = c == .big ? 3.4 : 1.9, n = Int(sec * rate); var y = [Double](repeating: 0, count: n); let claps = c == .big ? 620 : 210
            for _ in 0..<claps { let at = r.next(0, 1), k = Int(at * at * 0.15 * rate + at * (sec - 0.25) * rate), g = r.next(0.04, 0.16) * (1 - 0.75 * at), hz = r.next(900, 2100); var l = Low(), h = Low(); for i in 0..<900 where k + i < n { let x = w(); y[k + i] += (l.step(x, hz * 1.6) - h.step(x, hz * 0.6)) * g * exp(-Double(i) / 160) * 3 } }
            if c == .big { for _ in 0..<26 { let f = r.next(170, 420), at = r.next(0, 0.35), long = r.next(1.2, 2.6), up = r.next(1.1, 1.5), g = r.next(0.010, 0.022); var ph = r.next(0, 6), l = Low(); for i in 0..<Int(long * rate) { let t = Double(i) / rate, k = Int(at * rate) + i; guard k < n else { break }; ph += tau * f * (1 + (up - 1) * smooth(0, 0.35, t) - 0.12 * t / long) * (1 + 0.012 * sin(t * 34)) / rate; let v = l.step(sin(ph) + 0.6 * sin(2 * ph) + 0.5 * sin(3 * ph) + 0.35 * sin(4 * ph) + 0.25 * sin(5 * ph), 1500); y[k] += v * g * sin(min(t / long, 1) * .pi) * 2.2 } } }
            return y.enumerated().map { Float(tanh($1) * min(1, Double(n - $0) / rate * 2)) }
        case .aww:
            let n = Int(1.2 * rate); var y = [Double](repeating: 0, count: n); for _ in 0..<18 { let f = r.next(140, 330), at = r.next(0, 0.12); var ph = r.next(0, 6), l = Low(); for i in 0..<Int(1.0 * rate) { let t = Double(i) / rate, k = Int(at * rate) + i; guard k < n else { break }; ph += tau * f * (1 - 0.22 * t) / rate; y[k] += l.step(sin(ph) + 0.5 * sin(2 * ph) + 0.3 * sin(3 * ph), 800) * 0.035 * sin(t * .pi) } }; return y.map { Float(tanh($0)) }
        }
    }
    /// A loop of the outdoors: birds in the trees, wind over the desert, or waves.
    static func outdoors(_ t: Theme) -> [Float] {
        let sec = 16.0, n = Int(sec * rate); var r = RNG(8), a = Low(), b = Low(), y = [Double](repeating: 0, count: n); let tau = 2 * Double.pi
        for i in 0..<n { let s = Double(i) / rate, w = r.next(-1, 1), slow = 0.5 + 0.5 * sin(tau * s / sec * 2) * sin(tau * s / sec * 3 + 1)
            switch t { case .park: y[i] = a.step(w, 500 + 300 * slow) * 0.055; case .desert: y[i] = (a.step(w, 300 + 420 * slow) - b.step(w, 120)) * (0.10 + 0.14 * slow)
            case .islands, .links: let k = pow(0.5 + 0.5 * sin(tau * s / 8 - 1), 2.2); y[i] = (a.step(w, 350 + 2100 * k) - b.step(w, 90)) * (0.05 + 0.22 * k) } }
        if t != .desert { for _ in 0..<(t == .park ? 15 : 4) { let at = r.next(0, sec - 1.4), f = t == .park ? r.next(2600, 4600) : r.next(900, 1300), k = Int(r.next(2, 6)), g = r.next(0.010, 0.035), up = r.next(-0.25, 0.35), gap = r.next(0.10, 0.19); for j in 0..<k { let s0 = Int((at + Double(j) * gap) * rate), long = gap * 0.7; var ph = 0.0; for i in 0..<Int(long * rate) where s0 + i < n { let u = Double(i) / rate / long; ph += tau * f * (1 + up * u + (t == .park ? 0.06 * sin(u * 25) : -0.3 * u)) / rate; y[s0 + i] += sin(ph) * g * sin(u * .pi) } } } }
        let f = Int(0.6 * rate); for i in 0..<f { let k = Double(i) / Double(f); y[i] = y[i] * k + y[n - f + i] * (1 - k) }; return y[0..<(n - f)].map { Float($0) }
    }
}
