import SwiftUI
import AVFoundation
internal import Speech
import Combine

final class MessageComposerViewModel: NSObject, ObservableObject {
    @Published var text: String = ""
    @Published var isRecording: Bool = false
    @Published var isSpeaking: Bool = false
    @Published var speechAuthorized: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    @Published var micAuthorized: Bool = false

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var textBeforeDictation: String = ""
    private var lastSetText: String = ""
    private var lastTranscript: String = ""

    private let synthesizer = AVSpeechSynthesizer()
    private var cancellables = Set<AnyCancellable>()

    override init() {
        super.init()
        synthesizer.delegate = self
        requestPermissions()
    }

    deinit {
        // Clean up audio resources
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionTask?.cancel()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    // MARK: - Text Management
    func clearText() {
        text = ""
        textBeforeDictation = ""
        lastSetText = ""
        lastTranscript = ""
        
        // If currently recording, restart dictation to capture only new input
        if isRecording {
            restartDictation()
        }
    }
    
    private func restartDictation() {
        stopDictation()
        // Small delay to ensure audio session is properly reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.startDictation()
        }
    }
    
    // MARK: - Permissions
    func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                self?.speechAuthorized = status
            }
        }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                self?.micAuthorized = granted
            }
        }
    }

    // MARK: - Dictation
    func toggleDictation() {
        isRecording ? stopDictation() : startDictation()
    }

    private func startDictation() {
        guard speechAuthorized == .authorized, micAuthorized else { return }
        // If speaking, stop TTS first
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }

        // Save current text so we can append dictation to it
        textBeforeDictation = text
        lastSetText = text
        lastTranscript = ""

        // Cancel any previous task
        recognitionTask?.cancel()
        recognitionTask = nil

        let audioSession = AVAudioSession.sharedInstance()
        do {
            // Combine play & record so system can duck others if needed
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("AudioSession error: \(error)")
            return
        }

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }
        request.shouldReportPartialResults = true

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
            DispatchQueue.main.async { self.isRecording = true }
        } catch {
            print("AudioEngine start error: \(error)")
            return
        }

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            
            // Only process results if we're still recording
            if self.isRecording {
                if let result = result {
                    let transcript = result.bestTranscription.formattedString
                    DispatchQueue.main.async {
                        // Check if user has manually edited the text since last update
                        if self.text != self.lastSetText {
                            // User typed something - restart dictation with new base
                            self.textBeforeDictation = self.text
                            self.restartDictation()
                            return
                        }
                        
                        // Append transcript to the base text
                        let baseText = self.textBeforeDictation.trimmingCharacters(in: .whitespaces)
                        let newText: String
                        if baseText.isEmpty {
                            newText = transcript
                        } else {
                            newText = baseText + " " + transcript
                        }
                        
                        self.text = newText
                        self.lastSetText = newText
                        self.lastTranscript = transcript
                    }
                }
                
                // Auto-stop only on error (not on isFinal, as user might still be speaking)
                if error != nil {
                    print("Recognition error: \(error?.localizedDescription ?? "unknown")")
                    DispatchQueue.main.async {
                        self.stopDictation()
                    }
                }
            }
        }
    }

    private func stopDictation() {
        // Stop audio engine first
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        
        DispatchQueue.main.async { 
            self.isRecording = false
        }
        
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch { /* ignore */ }
    }

    // MARK: - Read Aloud (TTS)
    func toggleSpeak() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        } else {
            speak(text: text)
        }
    }

    private func speak(text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // Set session to playback so others can duck
        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? audioSession.setActive(true, options: .notifyOthersOnDeactivation)

        let utterance = AVSpeechUtterance(string: text)
        
        // Select a female voice
        if let lang = Locale.preferredLanguages.first {
            let voices = AVSpeechSynthesisVoice.speechVoices()
            
            // Try to find a high-quality female voice for the user's language
            let femaleVoice = voices.first { voice in
                voice.language.hasPrefix(lang.prefix(2)) &&
                voice.gender == .female &&
                voice.quality == .enhanced
            } ?? voices.first { voice in
                voice.language.hasPrefix(lang.prefix(2)) &&
                voice.gender == .female
            } ?? AVSpeechSynthesisVoice(language: lang)
            
            utterance.voice = femaleVoice
        }
        
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.0
        synthesizer.speak(utterance)
        isSpeaking = true
    }
}

extension MessageComposerViewModel: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isSpeaking = false }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isSpeaking = false }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
