import AVFoundation
import CryptoKit
import Foundation

/// Key sounds and the ambient sound go through one engine; words come from Youdao or a voice of the system.
final class Audio: Sounds {
    private let engine = AVAudioEngine()
    private let mix = Mix()
    private var samples: [String: [Float]] = [:]
    private var idle: Timer?

    private let folder: URL
    private var player: AVAudioPlayer?
    private let voice = AVSpeechSynthesizer()
    private var downloads: [String: [(URL?) -> Void]] = [:]
    /// Counts what is said, so that a late download does not speak over the next word.
    private var turn = 0
    private let network: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4; c.timeoutIntervalForResource = 8
        return URLSession(configuration: c)
    }()

    init(folder: URL) {
        self.folder = folder
        let mix = self.mix
        let format = AVAudioFormat(standardFormatWithSampleRate: Mix.rate, channels: 1)!
        let source = AVAudioSourceNode(format: format) { _, _, count, list in
            if let p = UnsafeMutableAudioBufferListPointer(list).first?.mData?.assumingMemoryBound(to: Float.self) { mix.fill(p, Int(count)) }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
    }

    // MARK: Keys and ambient sound

    /// The device is open only while there is something to hear, and a little longer for the next key.
    private func wake() {
        // It also stops by itself when headphones are plugged in or out.
        if !engine.isRunning { try? engine.start() }
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if self.mix.isActive { if !self.engine.isRunning { try? self.engine.start() } } else { self.engine.stop(); t.invalidate() }
        }
    }

    var onSilent: () -> Void = {}

    func play(_ name: String, volume: Double) {
        if name == "" || volume <= 0 { return }
        if samples[name] == nil { samples[name] = Mix.samples(Resources.data("sounds/\(name).wav")) }
        mix.play(samples[name]!, volume: volume)
        wake()
    }

    func ambient(_ kind: String, volume: Double) {
        mix.setAmbient(kind, volume: volume)
        if kind != "" { wake() }
    }

    // MARK: Words

    /// Calls back on the main thread with the file of the recording, or nil. The files are named as in the Windows version.
    private func recording(_ query: String?, _ done: @escaping (URL?) -> Void) {
        guard let query, let address = URL(string: "https://dict.youdao.com/dictvoice?" + query) else { done(nil); return }
        let name = SHA256.hash(data: Data(query.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name + ".mp3")
        if FileManager.default.fileExists(atPath: file.path) { done(file); return }
        if downloads[name] != nil { downloads[name]!.append(done); return }
        downloads[name] = [done]
        network.dataTask(with: address) { data, response, _ in
            let r = response as? HTTPURLResponse
            var saved: URL?
            if let data, !data.isEmpty, r?.statusCode == 200, r?.mimeType?.hasPrefix("audio/") == true {
                try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
                if (try? data.write(to: file, options: .atomic)) != nil { saved = file }
            }
            let result = saved
            DispatchQueue.main.async { let waiting = self.downloads.removeValue(forKey: name) ?? []; for w in waiting { w(result) } }
        }.resume()
    }

    func prepare(_ word: Word, _ language: String, british: Bool) { recording(Voice.query(word, language, british: british)) { _ in } }

    func say(_ word: Word, _ language: String, british: Bool, volume: Double, isSentence: Bool) {
        stopSaying()
        let mine = turn, culture = Voice.culture(language, british: british)
        // Youdao has words, not sentences.
        if isSentence { read(word.name, culture, volume); return }
        recording(Voice.query(word, language, british: british)) { [weak self] file in
            guard let self, mine == self.turn else { return }
            if let file, let p = try? AVAudioPlayer(contentsOf: file) {
                p.volume = Float(volume); self.player = p
                if p.play() { return }
            }
            self.read(Voice.text(word, language), culture, volume)
        }
    }

    private func read(_ text: String, _ culture: String, _ volume: Double) {
        // A voice of another language would only spell the word out.
        guard text != "", let v = AVSpeechSynthesisVoice(language: culture) else { onSilent(); return }
        let u = AVSpeechUtterance(string: text)
        u.voice = v; u.volume = Float(volume)
        voice.speak(u)
    }

    func stopSaying() {
        turn += 1
        player?.stop(); player = nil
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
    }
}
