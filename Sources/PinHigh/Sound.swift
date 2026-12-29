import AVFoundation
import GolfCore

/// Bounces, splashes and the crowd are made in code when the game starts. The birds, the swing and the club on the ball are real recordings (see README), in Resources/air.
final class Sound {
    enum Clip: String, CaseIterable { case woodPerfect, woodGood, woodLeft, woodRight, ironPerfect, ironGood, ironLeft, ironRight, putt, swing, bounce, sand, splash, cup, leaves, wood, pin, tick, click, cheer, big, aww }
    /// The sound of a hit: pushed left is a dull thud, pushed right a thin click, and straight at the right power a clean crack.
    static func hit(wood: Bool, side: Int, perfect: Bool) -> Clip { side < 1 ? (wood ? .woodLeft : .ironLeft) : side > 1 ? (wood ? .woodRight : .ironRight) : perfect ? (wood ? .woodPerfect : .ironPerfect) : (wood ? .woodGood : .ironGood) }
    private let engine = AVAudioEngine(), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var clips: [Clip: AVAudioPCMBuffer] = [:], players: [AVAudioPlayerNode] = [], next = 0, ready = false
    private let bed = Layer(), files = DispatchQueue(label: "air", qos: .utility)
    var on = true { didSet { engine.mainMixerNode.outputVolume = on ? 1 : 0 } }

    /// silent: draws the sound into memory instead of the speakers, for checking.
    func start(silent: Bool = false) {
        guard !ready else { return }; ready = true; if silent { try? engine.enableManualRenderingMode(.offline, format: Self.stereo, maximumFrameCount: 4096) }
        for c in Clip.allCases { clips[c] = buffer(Self.recorded(c) ?? Self.make(c)) }
        for _ in 0..<8 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format); players.append(p) }; engine.attach(bed.node); engine.connect(bed.node, to: engine.mainMixerNode, format: Self.stereo); bed.node.volume = 0
        do { try engine.start(); players.forEach { $0.play() } } catch { NSLog("No sound: \(error)"); ready = false }; engine.mainMixerNode.outputVolume = on ? 1 : 0
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in guard let self else { return }; try? self.engine.start(); self.players.forEach { $0.play() }; self.bed.has = nil; self.bed.level = 0 }
    }
    func play(_ c: Clip, _ volume: Double = 1) { guard ready, on, engine.isRunning, volume > 0.02, let b = clips[c] else { return }; let p = players[next]; next = (next + 1) % players.count; p.volume = Float(min(volume, 1)); p.scheduleBuffer(b, at: nil, options: .interrupts); p.play() }

    // Birds, and nothing else: no wind and no waves.
    private final class Layer { let node = AVAudioPlayerNode(); var has: String?, loading: String?, level = 0.0 }
    static let stereo = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    static let folder = Bundle.main.url(forResource: "air", withExtension: nil) ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/air")
    /// Every frame. far: in a menu, where the birds sit further back.
    func step(_ dt: Double, far: Bool) { guard ready, engine.isRunning else { return }; ease(bed, "birds", far ? 0.09 : 0.2, dt) }
    private func ease(_ l: Layer, _ name: String, _ to: Double, _ dt: Double) {
        let right = l.has == name; l.level += ((right ? to : 0) - l.level) * (1 - exp(-dt * (right ? 1.1 : 4))); l.node.volume = Float(l.level)
        guard !right, l.level < 0.004, l.loading != name else { return }; l.loading = name; l.has = nil; l.node.stop()
        files.async { [weak self] in let b = Self.loop(name); DispatchQueue.main.async { guard let self, l.loading == name else { return }; l.loading = nil; l.has = name; if let b, self.engine.isRunning { l.node.scheduleBuffer(b, at: nil, options: .loops); l.node.play() } } }
    }
    /// A recording as an endless loop: its last three seconds melt into its first three.
    static func loop(_ name: String) -> AVAudioPCMBuffer? {
        guard let f = try? AVAudioFile(forReading: folder.appendingPathComponent(name + ".m4a")), f.processingFormat == stereo, let b = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { NSLog("No recording: \(name)"); return nil }
        let pad = 4096, m = Int(3 * rate), n = Int(b.frameLength) - 2 * pad - m; guard n > m else { return nil }   // pad: the soft edges the file format adds
        for c in 0..<2 { let p = b.floatChannelData![c]; for i in 0..<n { p[i] = p[i + pad] }; for i in 0..<m { let u = Float(i) / Float(m) * .pi / 2; p[i] = p[i] * sin(u) + p[n + pad + i] * cos(u) } }; b.frameLength = AVAudioFrameCount(n); return b
    }
    var singing: Bool { bed.has != nil }
    /// The next seconds of sound, when started silent.
    func listen(_ sec: Double, far: Bool = false) -> [[Float]] {
        let b = AVAudioPCMBuffer(pcmFormat: Self.stereo, frameCapacity: 735)!; var y: [[Float]] = [[], []]
        for _ in 0..<Int(sec * 60) { step(1 / 60, far: far); guard (try? engine.renderOffline(735, to: b)) == .success else { continue }; for c in 0..<2 { y[c] += UnsafeBufferPointer(start: b.floatChannelData![c], count: Int(b.frameLength)) } }; return y
    }
    private func buffer(_ s: [Float]) -> AVAudioPCMBuffer { let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!; b.frameLength = b.frameCapacity; s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }; return b }

    static let rate = 44100.0
    private struct Low { var y = 0.0; mutating func step(_ x: Double, _ hz: Double) -> Double { y += (x - y) * min(hz * 2 * .pi / rate, 1); return y } }
    static func recorded(_ c: Clip) -> [Float]? { guard let f = try? AVAudioFile(forReading: folder.appendingPathComponent(c.rawValue + ".wav")), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { return nil }; return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))) }
    static func make(_ c: Clip) -> [Float] {
        var r = RNG(17), a = Low(), b = Low(), d = Low(); let tau = 2 * Double.pi
        func fill(_ sec: Double, _ f: (Double) -> Double) -> [Float] { (0..<Int(sec * rate)).map { let t = Double($0) / rate; return Float(tanh(f(t)) * min(1, (sec - t) * 60)) } }
        func w() -> Double { r.next(-1, 1) }
        switch c {
        case .woodPerfect, .woodGood, .woodLeft, .woodRight, .ironPerfect, .ironGood, .ironLeft, .ironRight, .putt, .swing: NSLog("No recording: \(c.rawValue)"); return [0, 0]
        case .bounce: return fill(0.2) { t in sin(tau * (95 * t + 1.2 * (1 - exp(-t * 60)))) * exp(-t * 32) * 0.9 + a.step(w(), 700) * exp(-t * 45) * 1.2 }
        case .sand: return fill(0.35) { t in let n = w(); return (a.step(n, 3800) - b.step(n, 500)) * exp(-t * 15) * 1.1 + sin(tau * 80 * t) * exp(-t * 40) * 0.5 }
        case .splash: return fill(1.1) { t in let n = w(), k = min(t * 40, 1); var y = (a.step(n, 2600) - b.step(n, 300)) * k * exp(-t * 5) * 1.2; for (at, hz) in [(0.12, 420.0), (0.22, 610), (0.31, 380), (0.45, 720), (0.6, 540)] where t > at { let q = t - at; y += sin(tau * (hz * q + hz * 3 * q * q)) * exp(-q * 34) * 0.28 }; return y }
        case .cup: return fill(0.6) { t in var y = 0.0; for (at, g) in [(0.0, 1.0), (0.075, 0.6), (0.135, 0.42), (0.18, 0.3), (0.215, 0.2)] where t >= at { let q = t - at; y += g * (sin(tau * 510 * q) * exp(-q * 48) + sin(tau * 1240 * q) * exp(-q * 75) * 0.5 + sin(tau * 205 * q) * exp(-q * 34) * 0.6) }; return y * 0.8 }
        case .leaves: return fill(0.4) { t in let n = w(); return (n - a.step(n, 2500)) * (0.5 + 0.5 * sin(t * 90 + 4 * d.step(n, 30))) * sin(min(t / 0.4, 1) * .pi) * 0.45 }
        case .wood: return fill(0.25) { t in sin(tau * 330 * t) * exp(-t * 38) * 0.8 + sin(tau * 795 * t) * exp(-t * 55) * 0.5 + a.step(w(), 2000) * exp(-t * 120) }
        case .pin: return fill(0.7) { t in (sin(tau * 1130 * t) * 0.5 + sin(tau * 2710 * t) * 0.3 + sin(tau * 4100 * t) * 0.15) * exp(-t * 9) * 0.6 }
        case .tick: return fill(0.03) { t in sin(tau * 2100 * t) * exp(-t * 220) * 0.16 }
        case .click: return fill(0.09) { t in sin(tau * 880 * t) * exp(-t * 60) * 0.22 + sin(tau * 1320 * t) * exp(-t * 80) * 0.14 }
        case .cheer, .big:       // a crowd: hundreds of claps, and for the big moments voices as well
            let sec = c == .big ? 3.4 : 1.9, n = Int(sec * rate); var y = [Double](repeating: 0, count: n); let claps = c == .big ? 620 : 210
            for _ in 0..<claps { let at = r.next(0, 1), k = Int(at * at * 0.15 * rate + at * (sec - 0.25) * rate), g = r.next(0.04, 0.16) * (1 - 0.75 * at), hz = r.next(900, 2100); var l = Low(), h = Low(); for i in 0..<900 where k + i < n { let x = w(); y[k + i] += (l.step(x, hz * 1.6) - h.step(x, hz * 0.6)) * g * exp(-Double(i) / 160) * 3 } }
            if c == .big { for _ in 0..<26 { let f = r.next(170, 420), at = r.next(0, 0.35), long = r.next(1.2, 2.6), up = r.next(1.1, 1.5), g = r.next(0.010, 0.022); var ph = r.next(0, 6), l = Low(); for i in 0..<Int(long * rate) { let t = Double(i) / rate, k = Int(at * rate) + i; guard k < n else { break }; ph += tau * f * (1 + (up - 1) * smooth(0, 0.35, t) - 0.12 * t / long) * (1 + 0.012 * sin(t * 34)) / rate; let v = l.step(sin(ph) + 0.6 * sin(2 * ph) + 0.5 * sin(3 * ph) + 0.35 * sin(4 * ph) + 0.25 * sin(5 * ph), 1500); y[k] += v * g * sin(min(t / long, 1) * .pi) * 2.2 } } }
            return y.enumerated().map { Float(tanh($1) * min(1, Double(n - $0) / rate * 2)) }
        case .aww:
            let n = Int(1.2 * rate); var y = [Double](repeating: 0, count: n); for _ in 0..<18 { let f = r.next(140, 330), at = r.next(0, 0.12); var ph = r.next(0, 6), l = Low(); for i in 0..<Int(1.0 * rate) { let t = Double(i) / rate, k = Int(at * rate) + i; guard k < n else { break }; ph += tau * f * (1 - 0.22 * t) / rate; y[k] += l.step(sin(ph) + 0.5 * sin(2 * ph) + 0.3 * sin(3 * ph), 800) * 0.035 * sin(t * .pi) } }; return y.map { Float(tanh($0)) }
        }
    }
}
