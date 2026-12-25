import Foundation

/// Mixes the key sounds with the ambient sound. `fill` runs on the thread of the sound device.
final class Mix {
    static let rate = 44100.0
    private struct Playing { let data: [Float]; var at = 0; let volume: Float }
    private var playing: [Playing] = []
    private var noise = Noise()
    private var ambient = "", ambientVolume: Float = 0
    private let lock = NSLock()

    func play(_ data: [Float], volume: Double) {
        lock.lock(); defer { lock.unlock() }
        if playing.count > 12 { playing.removeFirst() }
        playing.append(Playing(data: data, volume: Float(volume)))
    }

    /// "" is silence. It fades in and out.
    func setAmbient(_ kind: String, volume: Double) {
        lock.lock(); defer { lock.unlock() }
        if kind != "" { ambient = kind }
        ambientVolume = kind == "" ? 0 : Float(volume)
    }

    /// False when nothing is left to play.
    var isActive: Bool { lock.lock(); defer { lock.unlock() }; return !playing.isEmpty || ambientVolume > 0 || !noise.isSilent }

    func fill(_ target: UnsafeMutablePointer<Float>, _ count: Int) {
        lock.lock(); defer { lock.unlock() }
        for i in 0..<count { target[i] = noise.next(ambient, ambientVolume) }
        for p in playing.indices {
            let n = min(count, playing[p].data.count - playing[p].at), at = playing[p].at, volume = playing[p].volume
            playing[p].data.withUnsafeBufferPointer { d in for i in 0..<n { target[i] += d[at + i] * volume } }
            playing[p].at += n
        }
        playing.removeAll { $0.at >= $0.data.count }
        for i in 0..<count { target[i] = max(-1, min(1, target[i])) }
    }

    /// The samples of one of our own files: after the header comes nothing but 16-bit mono.
    static func samples(_ wav: Data) -> [Float] {
        let b = [UInt8](wav)
        func int(_ at: Int) -> Int { Int(b[at]) | Int(b[at + 1]) << 8 | Int(b[at + 2]) << 16 | Int(b[at + 3]) << 24 }
        var at = 12
        while at + 8 <= b.count, String(decoding: b[at..<at + 4], as: UTF8.self) != "data" { at += 8 + int(at + 4) }
        guard at + 8 <= b.count else { return [] }
        let end = min(b.count, at + 8 + int(at + 4))
        return stride(from: at + 8, to: end - 1, by: 2).map { Float(Int16(bitPattern: UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8)) / 32768 }
    }
}

/// Rain, wind and waves, made of filtered noise.
struct Noise {
    private var seed: UInt32 = 2463534242
    private var volume: Float = 0, low: Float = 0, lower: Float = 0, high: Float = 0, drop: Float = 0, dropTone: Float = 0
    private var time = 0.0
    var isSilent: Bool { volume < 0.0005 }

    private mutating func white() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / 2147483648 - 1
    }

    mutating func next(_ kind: String, _ target: Float) -> Float {
        // About a second from silence to full.
        volume += (target - volume) * 0.00006
        if isSilent && target <= 0 { return 0 }
        time += 1 / Mix.rate
        let w = white()
        switch kind {
        case "rain":
            low += (w - low) * 0.35; high += (low - high) * 0.02
            if white() > 0.9996 { drop = 0.5 + white() * 0.4; dropTone = 0.25 + white() * 0.15 }
            drop *= 0.994
            lower += (w * drop - lower) * dropTone
            return ((low - high) * 0.22 + lower * 0.5) * volume
        case "wind":
            let gust = Float(0.55 + 0.3 * sin(time * 0.37) + 0.15 * sin(time * 0.91 + 1))
            low += (w - low) * (0.006 + 0.02 * gust); lower += (low - lower) * 0.03
            return lower * 5 * gust * volume
        case "waves":
            let half = Float(0.5 + 0.5 * sin(time * 2 * .pi / 9)), swell = half * half
            low += (w - low) * (0.02 + 0.2 * swell); lower += (w - lower) * 0.01
            return (low * (0.05 + 0.3 * swell) + lower * 1.2) * volume
        default: return 0
        }
    }
}
