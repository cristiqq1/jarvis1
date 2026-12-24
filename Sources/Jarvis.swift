import AVFoundation
import MediaPlayer
import UserNotifications
import Speech
import UIKit

final class Mic: @unchecked Sendable {
    var request: SFSpeechAudioBufferRecognitionRequest?
}

@MainActor
final class Jarvis: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var listening = false
    @Published var heard = ""
    @Published var reply = "Apasă cercul, apoi spune: Jarvis, ..."

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ro-RO"))
    private let engine = AVAudioEngine()
    private let voice = AVSpeechSynthesizer()
    private let mic = Mic()
    private var task: SFSpeechRecognitionTask?
    private var silence: Timer?
    private var history: [[String: Any]] = []
    private var session = 0

    override init() {
        super.init()
        voice.delegate = self
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in if self.listening && !self.engine.isRunning { self.startMic() } }
        }
    }

    func toggle() {
        if listening {
            listening = false
            stopMic()
            engine.stop()
            voice.stopSpeaking(at: .immediate)
            return
        }
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioSession.sharedInstance().requestRecordPermission { ok in
                Task { @MainActor in
                    guard status == .authorized, ok else {
                        self.reply = "Activează microfonul și recunoașterea vocală în Settings."
                        return
                    }
                    self.listening = true
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
                    MPMediaLibrary.requestAuthorization { _ in }
                    UIApplication.shared.isIdleTimerDisabled = true
                    self.startMic()
                }
            }
        }
    }

    private func startEngine() -> Bool {
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
            try audio.setActive(true)
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            let mic = self.mic
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                mic.request?.append(buffer)
            }
            engine.prepare()
            try engine.start()
            return true
        } catch {
            reply = "Microfon: \(error.localizedDescription)"
            return false
        }
    }

    private func startMic() {
        stopMic()
        guard listening, let recognizer else { return }
        if !engine.isRunning && !startEngine() { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        mic.request = req
        let id = session
        task = recognizer.recognitionTask(with: req) { result, error in
            let text = result?.bestTranscription.formattedString
            let done = error != nil || (result?.isFinal ?? false)
            Task { @MainActor in
                guard id == self.session else { return }
                if let text {
                    self.heard = text
                    self.silence?.invalidate()
                    self.silence = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { _ in
                        Task { @MainActor in self.finish() }
                    }
                }
                if done { self.restartSoon() }
            }
        }
    }

    private func stopMic() {
        session += 1
        silence?.invalidate()
        mic.request?.endAudio()
        mic.request = nil
        task?.cancel()
        task = nil
    }

    private func restartSoon() {
        finish()
    }

    private func finish() {
        let text = heard
        heard = ""
        stopMic()
        if let r = text.range(of: "jarvis", options: .caseInsensitive) {
            let command = String(text[r.upperBound...]).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
            if command.isEmpty { say("Da, te ascult.") } else { handle(command) }
        } else {
            resume()
        }
    }

    private func resume() {
        let id = session
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if self.listening && id == self.session && !self.voice.isSpeaking { self.startMic() }
        }
    }

    func handle(_ command: String) {
        stopMic()
        heard = command
        let c = command.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        func rest(_ prefix: String) -> String? {
            c.hasPrefix(prefix) ? String(c.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces) : nil
        }
        let player = MPMusicPlayerController.systemMusicPlayer
        let number = Int(c.split(separator: " ").compactMap { Int($0) }.first ?? 0)
        if c == "stop" || c == "taci" {
            say("Bine.")
        } else if c.contains("urmatoarea melodie") {
            player.skipToNextItem(); say("Următoarea.")
        } else if c.contains("melodia anterioara") {
            player.skipToPreviousItem(); say("Înapoi.")
        } else if c.contains("pauza") {
            player.pause(); say("Pauză.")
        } else if c.contains("porneste muzica") {
            player.play()
        } else if c.contains("timer") && number > 0 {
            let seconds = number * (c.contains("secund") ? 1 : 60)
            let note = UNMutableNotificationContent()
            note.title = "Jarvis"
            note.body = "Timpul a expirat!"
            note.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(seconds), repeats: false)
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: note, trigger: trigger))
            say("Timer pornit.")
        } else if let n = rest("noteaza ") {
            let all = (UserDefaults.standard.stringArray(forKey: "notes") ?? []) + [n]
            UserDefaults.standard.set(all, forKey: "notes")
            say("Am notat.")
        } else if c.contains("citeste notitele") {
            let all = UserDefaults.standard.stringArray(forKey: "notes") ?? []
            say(all.isEmpty ? "Nu ai notițe." : all.joined(separator: ". "))
        } else if c.contains("sterge notitele") {
            UserDefaults.standard.removeObject(forKey: "notes"); say("Șterse.")
        } else if c.contains("baterie") {
            UIDevice.current.isBatteryMonitoringEnabled = true
            say("Bateria este la \(Int(UIDevice.current.batteryLevel * 100)) la sută.")
        } else if c.contains("data de azi") || c.contains("ce zi") {
            say(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ro-RO"))))
        } else if c.contains("arunca un ban") {
            say(Bool.random() ? "Cap." : "Pajură.")
        } else if c.contains("zar") && c.contains("arunca") {
            say("\(Int.random(in: 1...6))")
        } else if let n = rest("suna la ") {
            open("tel://", n.filter { $0.isNumber })
        } else if let q = rest("cauta pe google ") {
            open("https://www.google.com/search?q=", q)
        } else if let q = rest("cauta pe youtube ") {
            open("https://www.youtube.com/results?search_query=", q)
        } else if c.contains("scurtatura noua") {
            open("shortcuts://create-shortcut", "")
        } else if let q = rest("ruleaza ") {
            open("shortcuts://run-shortcut?name=", q)
        } else if let q = rest("navigheaza la ") {
            open("http://maps.apple.com/?daddr=", q)
        } else if c.contains("lanterna") {
            torch(!c.contains("stinge") && !c.contains("opreste"))
        } else if c.contains("cat e ceasul") {
            say("Este " + Date().formatted(date: .omitted, time: .shortened))
        } else {
            Task { await ask(command) }
        }
    }

    private func open(_ base: String, _ query: String) {
        guard UIApplication.shared.applicationState == .active else { return say("Deschide întâi aplicația Jarvis.") }
        let q = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        if let url = URL(string: base + q) { UIApplication.shared.open(url) }
        say("Deschid.")
    }

    private func torch(_ on: Bool) {
        guard let d = AVCaptureDevice.default(for: .video), d.hasTorch,
              (try? d.lockForConfiguration()) != nil else { return say("Nu pot folosi lanterna.") }
        d.torchMode = on ? .on : .off
        d.unlockForConfiguration()
        say(on ? "Lanterna aprinsă." : "Lanterna stinsă.")
    }

    private func ask(_ question: String) async {
        let key = UserDefaults.standard.string(forKey: "apiKey") ?? ""
        let model = UserDefaults.standard.string(forKey: "model") ?? "gemini-3.5-flash-lite"
        guard !key.isEmpty else { return say("Pune cheia API în setări.") }
        reply = "Mă gândesc…"
        history.append(["role": "user", "parts": [["text": question]]])
        history = Array(history.suffix(11))
        do {
            var answer: String
            do { answer = try await call(key, model, search: true) }
            catch { answer = try await call(key, model, search: false) }
            history.append(["role": "model", "parts": [["text": answer]]])
            say(answer)
        } catch {
            history.removeLast()
            say("Eroare: \(error.localizedDescription)")
        }
    }

    private func call(_ key: String, _ model: String, search: Bool) async throws -> String {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        var body: [String: Any] = [
            "system_instruction": ["parts": [["text": "Ești Jarvis. Răspunde în română, scurt, fără formatare."]]],
            "contents": history
        ]
        if search { body["tools"] = [["google_search": [String: String]()]] }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let parts = ((json?["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]] {
            let text = parts.compactMap { $0["text"] as? String }.joined()
            if !text.isEmpty { return text }
        }
        let message = (json?["error"] as? [String: Any])?["message"] as? String ?? "Răspuns gol"
        throw NSError(domain: "Gemini", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func say(_ text: String) {
        stopMic()
        reply = text
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "ro-RO")
        voice.speak(u)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in self.resume() }
    }
}
