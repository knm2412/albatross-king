// Cuts the golf hits and the swing out of the recordings: swiftc -O tools/hits.swift -o /tmp/hits && /tmp/hits <folder with freesound downloads, named by number> Sources/PinHigh/Resources/air
// All CC0 from freesound.org.
import AVFoundation
struct Cut { let name: String, id: Int, near: Double, long: Double, speed: Double, lead: Double, low: Double }    // near: the loud moment. speed: under 1 is deeper. lead: seconds kept before it
let cuts = [Cut(name: "woodPerfect", id: 593483, near: 0.72, long: 0.40, speed: 0.92, lead: 0.002, low: 60), Cut(name: "woodGood", id: 655867, near: 0.96, long: 0.40, speed: 1, lead: 0.002, low: 60),
            Cut(name: "woodLeft", id: 402994, near: 0.95, long: 0.32, speed: 0.85, lead: 0.002, low: 45), Cut(name: "woodRight", id: 622415, near: 3.95, long: 0.30, speed: 0.95, lead: 0.002, low: 900),
            Cut(name: "ironPerfect", id: 707022, near: 0.41, long: 0.08, speed: 1, lead: 0.002, low: 60), Cut(name: "ironGood", id: 622414, near: 1.77, long: 0.32, speed: 1, lead: 0.002, low: 60),
            Cut(name: "ironLeft", id: 402994, near: 7.46, long: 0.32, speed: 1, lead: 0.002, low: 45), Cut(name: "ironRight", id: 622415, near: 0.75, long: 0.28, speed: 1.2, lead: 0.002, low: 900),
            Cut(name: "putt", id: 408260, near: 1.20, long: 0.20, speed: 1, lead: 0.002, low: 150), Cut(name: "swing", id: 595067, near: 2.93, long: 0.42, speed: 1, lead: 0.02, low: 200)]
let sr = 44100.0
func cut(_ c: Cut) -> [Double] {
    let f = try! AVAudioFile(forReading: URL(fileURLWithPath: "\(CommandLine.arguments[1])/\(c.id).wav")), b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!; try! f.read(into: b)
    let n = Int(b.frameLength), L = b.floatChannelData![0], R = b.floatChannelData![1]; var x = [Double](repeating: 0, count: n); for i in 0..<n { x[i] = Double(L[i] + R[i]) / 2 }
    let k = 1 - exp(-2 * Double.pi * c.low / sr); var y = 0.0; for i in 0..<n { y += (x[i] - y) * k; x[i] -= y }
    // the loudest instant close to the place given; a hit starts where it first passes a fifth of that
    let a = max(0, Int((c.near - 0.06) * sr)), z = min(n - 1, Int((c.near + 0.06) * sr)); var at = a; for i in a...z where abs(x[i]) > abs(x[at]) { at = i }; if c.name != "swing" { for i in a...at where abs(x[i]) > abs(x[at]) * 0.2 { at = i; break } }
    let from = Double(at) - c.lead * sr, m = Int(c.long * sr); var o = [Double](repeating: 0, count: m), top = 0.0
    for i in 0..<m { let p = from + Double(i) * c.speed, j = Int(p.rounded(.down)); guard j >= 0, j + 1 < n else { continue }; let u = p - Double(j), t = Double(i) / sr, v = (x[j] * (1 - u) + x[j + 1] * u) * min(1, t / (c.name == "swing" ? 0.008 : 0.001)) * pow(min(1, (c.long - t) / (c.long * 0.6)), 1.5); o[i] = v; top = max(top, abs(v)) }
    return o.map { $0 / top }
}
for c in cuts {
    var o = cut(c); if c.name == "woodPerfect" { let deep = cut(cuts[1]); for i in o.indices where i < deep.count { o[i] += deep[i] * 0.9 } }     // the crack of one drive over the body of another
    let m = o.count, top = o.map { abs($0) }.max()!
    let w = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!, q = AVAudioPCMBuffer(pcmFormat: w, frameCapacity: AVAudioFrameCount(m))!; q.frameLength = q.frameCapacity; var e = 0.0, d = 0.0, was = 0.0; for i in 0..<m { let v = tanh(o[i] / top * 1.5) / tanh(1.5) * 0.9; q.floatChannelData![0][i] = Float(v); e += v * v; d += (v - was) * (v - was); was = v }
    let url = URL(fileURLWithPath: "\(CommandLine.arguments[2])/\(c.name).wav"); try! AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]).write(from: q)
    print(c.name, "energy \(Int(10 * log10(e / Double(m)))) dB, brightness \(Int(asin(min(1, (d / e).squareRoot() / 2)) * sr / Double.pi)) Hz")
}
