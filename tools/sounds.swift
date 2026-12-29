// Cuts and levels the outdoor recordings: swiftc -O tools/sounds.swift -o /tmp/sounds && /tmp/sounds <folder with freesound downloads, named by number> <out>
// CC0 from freesound.org: 726349.
import AVFoundation
let dir = CommandLine.arguments[1], out = CommandLine.arguments[2]
struct Cut { let name: String, id: Int, from: Double, to: Double, low: Double, level: Double, even: Double }   // low: cut rumble below this. even: how much slow loudness changes are flattened
let cuts = [Cut(name: "birds", id: 726349, from: 2, to: 116, low: 1300, level: -30, even: 0.35)]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
DispatchQueue.concurrentPerform(iterations: cuts.count) { i in
    let c = cuts[i], f = try! AVAudioFile(forReading: URL(fileURLWithPath: "\(dir)/\(c.id).wav")), sr = f.processingFormat.sampleRate
    f.framePosition = Int64(c.from * sr); let n = Int((c.to - c.from) * sr), b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(n))!; try! f.read(into: b, frameCount: AVAudioFrameCount(n))
    var x = (0..<2).map { ch in (0..<n).map { Double(b.floatChannelData![ch][$0]) } }; let k = 1 - exp(-2 * Double.pi * c.low / sr)
    for ch in 0..<2 { for _ in 0..<2 { var y = 0.0; for i in 0..<n { y += (x[ch][i] - y) * k; x[ch][i] -= y } } }
    // Loudness in half-second steps, smoothed over about four seconds, then partly flattened.
    let step = Int(sr / 2), m = n / step; var e = [Double](repeating: 0, count: m); for s in 0..<m { var t = 0.0; for i in (s * step)..<((s + 1) * step) { let l = x[0][i], r = x[1][i]; t += l * l + r * r }; e[s] = t / Double(2 * step) }
    let all = e.reduce(0, +) / Double(m); var g = [Double](repeating: 1, count: m); for s in 0..<m { let r = max(0, s - 4)...min(m - 1, s + 4); let near = e[r].reduce(0, +) / Double(r.count); g[s] = pow(all / near, c.even / 2) }
    var sum = 0.0; for i in 0..<n { let p = Double(i) / Double(step) - 0.5, a = min(max(Int(p.rounded(.down)), 0), m - 1), z = min(a + 1, m - 1), t = min(max(p - Double(a), 0), 1), q = g[a] * (1 - t) + g[z] * t; for ch in 0..<2 { x[ch][i] *= q; sum += x[ch][i] * x[ch][i] } }
    let lift = pow(10, c.level / 20) / (sum / Double(2 * n)).squareRoot(); var top = 0.0
    for ch in 0..<2 { for i in 0..<n { let v = x[ch][i] * lift; top = max(top, abs(v)); let a = abs(v), soft = 0.4 + 0.4 * tanh((a - 0.4) / 0.4); b.floatChannelData![ch][i] = Float(a < 0.4 ? v : v < 0 ? -soft : soft) } }
    let url = URL(fileURLWithPath: "\(out)/\(c.name).m4a"); try? FileManager.default.removeItem(at: url)
    let w = try! AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sr, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 112_000]); try! w.write(from: b)
    print(c.name, "lift \(Int(20 * log10(lift))) dB, loudest \(String(format: "%.2f", top))")
}
