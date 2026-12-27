import AVFoundation
import CoreHaptics
import GameController
import UIKit

// Native port of the web game's synthesized audio + haptics.
// Source of truth: sky-bounty-publish/index.html
//   audio section: CHORDS / playChord / updateMusic / audioInit / noiseBuf /
//                  sfxThrottled / sfx / env / engineSound
//   haptics:       HAPTIC_PATTERNS / haptic() (~line 5564)
// Every frequency, peak, duration, filter and gain below is copied from that
// JS. Nothing is sampled; all PCM is synthesized in code, like WebAudio did.
//
// WebAudio -> AVFoundation mapping:
//   OscillatorNode + GainNode(env)  -> rendered AVAudioPCMBuffer on a pooled
//                                      AVAudioPlayerNode (envelope baked in)
//   noiseBuf + BiquadFilterNode     -> white noise through an RBJ biquad in
//                                      the same rendered buffer (Q defaults
//                                      to 1 where JS leaves it unset, which
//                                      is WebAudio's BiquadFilterNode default)
//   engine saw + sub + wind loop    -> AVAudioSourceNode render callback,
//                                      the direct equivalent of the JS
//                                      always-running oscillators; params
//                                      smoothed with the same time constants
//                                      JS passes to setTargetAtTime
//   musicGain 0.85                  -> music player node volume
//
// Failure policy (JS: try/catch around AudioContext creation, AC = null):
// any audio-session or engine failure leaves the module silent and every
// public call a safe no-op; the next call retries the lazy start.

final class AudioEngine {
    static let shared = AudioEngine()

    /// JS `muted`. Setting it silences engine/wind and stops music,
    /// mirroring toggleMute() -> updateMusic() + engineSound(0,false,false).
    var muted: Bool = false {
        didSet {
            guard muted != oldValue else { return }
            onMain { [self] in
                if muted {
                    silenceEngineVoice()
                    stopMusicTimer()
                } else {
                    updateMusicInternal()
                }
            }
        }
    }

    /// JS `SET.music` (defaults on: `SET.music = SET.music !== false`).
    var musicEnabled: Bool = true {
        didSet {
            guard musicEnabled != oldValue else { return }
            onMain { [self] in updateMusicInternal() }
        }
    }

    // MARK: - Graph state (main-queue confined, except EngineVoice targets)

    private let sampleRate: Double = 44_100
    private lazy var format = AVAudioFormat(
        standardFormatWithSampleRate: sampleRate, channels: 1)!

    private var engine: AVAudioEngine?
    private var sfxNodes: [AVAudioPlayerNode] = []
    private var sfxNodeLastUsed: [TimeInterval] = []
    private var sfxNodeCursor = 0
    private var musicNodes: [AVAudioPlayerNode] = []
    private var musicNodeCursor = 0
    private let voice = EngineVoice()

    private var bufferCache: [String: AVAudioPCMBuffer] = [:]
    private var chordCache: [Int: AVAudioPCMBuffer] = [:]
    private var sfxLastPlayed: [String: TimeInterval] = [:]   // JS _sfxLast
    private var lastEngineUpdate: TimeInterval = 0             // JS _engineSndAt

    private var musicTimer: Timer?
    private var musicStep = 0                                  // JS musicStep
    private var lastFlying = false
    private var wantsRunning = false
    private var interruptionObserver: NSObjectProtocol?

    private init() {}

    // MARK: - Public API

    /// JS audioInit(): create/resume the context. Idempotent, never throws.
    func start() {
        onMain { [self] in _ = ensureStarted() }
    }

    /// JS sfx(kind, vol). Kinds in the JS: shot, eshot, hit, boom, bigboom,
    /// missile, dry, lock, locked, click, cash, ring, hurt, win.
    /// Aliases (not JS kinds): "explosion" -> bigboom; "flare" -> missile
    /// (deployFlares() plays sfx("missile") in JS). Unknown kinds are ignored,
    /// as in JS (no branch matches). `vol` scales playback volume; JS only
    /// applies it to boom/bigboom, the default of 1 is identical either way.
    func sfx(_ kind: String, vol: Double = 1) {
        onMain { [self] in
            guard !muted else { return }
            // JS throttles only these two, with these gaps (ms).
            if kind == "eshot", !throttled(kind, minGapMs: 90) { return }
            if kind == "hit", !throttled(kind, minGapMs: 45) { return }
            let resolved: String
            switch kind {
            case "explosion": resolved = "bigboom"
            case "flare": resolved = "missile"
            case "cannon": resolved = "shot"
            case "enemyCannon": resolved = "eshot"
            case "gate": resolved = "ring"
            case "pickup": resolved = "cash"
            case "warn": resolved = "locked"
            default: resolved = kind
            }
            guard let buffer = sfxBuffer(resolved) else { return }
            guard ensureStarted(), let node = nextSfxNode() else { return }
            node.volume = Float(min(1, max(0, vol)))
            node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
            if !node.isPlaying { node.play() }
        }
    }

    /// JS engineSound(speedRatio, boosting, active), called per frame in
    /// flight with speedRatio = speed / (maxSpeed * boost). JS throttles
    /// active updates to ~30 Hz (33 ms); inactive calls always apply so the
    /// engine cuts out immediately on pause/death/menu.
    func engine(speedRatio: Double, boosting: Bool, active: Bool) {
        onMain { [self] in
            let now = ProcessInfo.processInfo.systemUptime
            if active, now - lastEngineUpdate < 0.033 { return }
            lastEngineUpdate = now
            // Don't spin up audio just to silence it.
            if engine == nil, !active { return }
            guard ensureStarted() else { return }
            let ratio = max(0, speedRatio)
            let on = active && !muted
            voice.targetGain = on
                ? Float(0.028 + ratio * 0.05 + (boosting ? 0.03 : 0)) : 0
            voice.targetFrequency = Float(48 + ratio * 95 + (boosting ? 38 : 0))
            voice.targetFilterFrequency =
                Float(280 + ratio * 900 + (boosting ? 700 : 0))
            voice.targetWindGain = on
                ? Float(0.008 + ratio * ratio * 0.095) : 0
        }
    }

    /// JS updateMusic(): music wants `SET.music && !muted`; it plays in menus
    /// as well as in flight, so `flying` is recorded but does not gate the
    /// pads — gating it would diverge from the web build.
    func updateMusic(flying: Bool) {
        onMain { [self] in
            lastFlying = flying
            updateMusicInternal()
        }
    }

    /// Silence everything now: sfx, music, engine, wind. Settings
    /// (muted/musicEnabled) are untouched; the next sfx/engine/updateMusic
    /// call lazily restarts, like a fresh audioInit().
    func stopAll() {
        onMain { [self] in
            stopMusicTimer()
            silenceEngineVoice()
            for node in sfxNodes + musicNodes { node.stop() }
            engine?.pause()
            wantsRunning = false
        }
    }

    // MARK: - Lazy start (JS audioInit)

    @discardableResult
    private func ensureStarted() -> Bool {
        if let engine, engine.isRunning { return true }
        do {
            // .ambient: mixes with other audio and respects the silent
            // switch, matching a browser game's behaviour on iOS.
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default,
                                    options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // JS catches context-creation failure and stays silent; still
            // try the engine below, it may work with the existing session.
        }
        if engine == nil { buildGraph() }
        guard let engine else { return false }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            return false
        }
        wantsRunning = true
        observeInterruptions()
        return engine.isRunning
    }

    private func buildGraph() {
        let engine = AVAudioEngine()
        let mixer = engine.mainMixerNode

        // Engine + wind voice (JS: saw osc + triangle sub -> lowpass ->
        // engineGain; looped noise -> bandpass 620/Q0.55 -> windGain).
        voice.prepare(sampleRate: sampleRate)
        let voiceNode = AVAudioSourceNode(format: format) { [voice] isSilence, _, frameCount, outputData in
            voice.render(isSilence: isSilence, frameCount: frameCount,
                         outputData: outputData)
            return noErr
        }
        engine.attach(voiceNode)
        engine.connect(voiceNode, to: mixer, format: format)

        // SFX pool: JS creates a fresh oscillator/source per call; a pool of
        // player nodes is the AVFoundation equivalent. 16 is far beyond the
        // overlap the throttles + envelope lengths can produce.
        for _ in 0..<16 {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: mixer, format: format)
            sfxNodes.append(node)
            sfxNodeLastUsed.append(0)
        }
        // Music: chords last 4.8 s on a 4.2 s interval, so consecutive pads
        // overlap by 0.6 s — alternate nodes to let them ring over each
        // other exactly like the JS oscillators do.
        for _ in 0..<3 {
            let node = AVAudioPlayerNode()
            node.volume = 0.85   // JS musicGain.gain = 0.85
            engine.attach(node)
            engine.connect(node, to: mixer, format: format)
            musicNodes.append(node)
        }
        self.engine = engine
    }

    private func observeInterruptions() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: typeValue) == .ended,
                  let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                  AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    .contains(.shouldResume),
                  self.wantsRunning
            else { return }
            _ = self.ensureStarted()   // JS resumes on visibilitychange/tap
        }
    }

    private func silenceEngineVoice() {
        voice.targetGain = 0
        voice.targetWindGain = 0
    }

    private func nextSfxNode() -> AVAudioPlayerNode? {
        guard !sfxNodes.isEmpty else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        for offset in 0..<sfxNodes.count {
            let i = (sfxNodeCursor + offset) % sfxNodes.count
            if !sfxNodes[i].isPlaying {
                sfxNodeCursor = (i + 1) % sfxNodes.count
                sfxNodeLastUsed[i] = now
                return sfxNodes[i]
            }
        }
        // All busy: steal the least recently used (JS would just overlap).
        var oldest = 0
        for i in sfxNodes.indices where sfxNodeLastUsed[i] < sfxNodeLastUsed[oldest] {
            oldest = i
        }
        sfxNodes[oldest].stop()
        sfxNodeLastUsed[oldest] = now
        sfxNodeCursor = (oldest + 1) % sfxNodes.count
        return sfxNodes[oldest]
    }

    /// JS sfxThrottled(kind, minGap): true (and stamps) if the gap elapsed.
    private func throttled(_ kind: String, minGapMs: Double) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now - (sfxLastPlayed[kind] ?? 0) < minGapMs / 1000 { return false }
        sfxLastPlayed[kind] = now
        return true
    }

    // MARK: - Music (JS CHORDS / playChord / updateMusic)

    // Am – F – G – Em pads, exactly as JS.
    private static let chords: [[Double]] = [
        [110, 164.8, 261.6, 329.6],
        [87.3, 130.8, 220, 261.6],
        [98, 146.8, 246.9, 293.7],
        [82.4, 123.5, 196, 246.9],
    ]

    private func updateMusicInternal() {
        let want = musicEnabled && !muted
        if want, musicTimer == nil {
            guard ensureStarted() else { return }
            playChord()
            // JS: setInterval(playChord, 4200)
            musicTimer = Timer.scheduledTimer(withTimeInterval: 4.2,
                                              repeats: true) { [weak self] _ in
                self?.playChord()
            }
        } else if !want {
            stopMusicTimer()
        }
    }

    private func stopMusicTimer() {
        musicTimer?.invalidate()
        musicTimer = nil
    }

    private func playChord() {
        guard musicEnabled, !muted, ensureStarted(), !musicNodes.isEmpty,
              let buffer = chordBuffer(musicStep % Self.chords.count)
        else { return }
        musicStep += 1
        let node = musicNodes[musicNodeCursor % musicNodes.count]
        musicNodeCursor += 1
        node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !node.isPlaying { node.play() }
    }

    /// One JS playChord(): voices 0-1 sine peak 0.05, voices 2-3 triangle
    /// peak 0.028, detune (i-1.5)*4 cents, lowpass 900 Hz, exponential
    /// attack to peak at 1.4 s, exponential decay to 0.0001 at 4.6 s,
    /// oscillators stop at 4.8 s. (JS filters each voice; the filter is
    /// linear and identical per voice, so filtering the mix is equivalent.)
    private func chordBuffer(_ index: Int) -> AVAudioPCMBuffer? {
        if let cached = chordCache[index] { return cached }
        let chord = Self.chords[index]
        var phases = [Double](repeating: 0, count: chord.count)
        var filter = Biquad()
        let buffer = renderBuffer(duration: 4.8) { [self] t in
            var mix = 0.0
            for (i, freq) in chord.enumerated() {
                let detuned = freq * pow(2, (Double(i) - 1.5) * 4 / 1200)
                phases[i] += detuned / sampleRate
                let wave = i < 2 ? sin(2 * .pi * phases[i])
                                 : Self.triangle(phase: phases[i])
                mix += wave * Self.env(t: t, attack: 1.4,
                                       peak: i < 2 ? 0.05 : 0.028, duration: 4.6)
            }
            return filter.process(mix, type: .lowpass, freq: 900, q: 1,
                                  sampleRate: sampleRate)
        }
        if let buffer { chordCache[index] = buffer }
        return buffer
    }

    // MARK: - SFX synthesis (JS sfx)

    /// JS env(g, a, peak, dur): gain starts at 0.0001, exponential ramp to
    /// `peak` at `attack`, exponential ramp back to 0.0001 at `duration`.
    private static func env(t: Double, attack: Double, peak: Double,
                            duration: Double) -> Double {
        if t <= 0 { return 0.0001 }
        if t < attack {
            return 0.0001 * pow(peak / 0.0001, t / attack)
        }
        if t >= duration { return 0.0001 }
        return peak * pow(0.0001 / peak, (t - attack) / (duration - attack))
    }

    private static func triangle(phase: Double) -> Double {
        2 * abs(2 * (phase - floor(phase + 0.5))) - 1
    }

    private static func square(phase: Double) -> Double {
        phase - floor(phase) < 0.5 ? 1 : -1
    }

    /// Oscillator with an exponential frequency glide f0 -> f1 over
    /// `glideTime` (JS frequency.exponentialRampToValueAtTime), then held.
    private func toneBuffer(duration: Double, wave: @escaping (Double) -> Double,
                            f0: Double, f1: Double, glideTime: Double,
                            attack: Double, peak: Double,
                            envDuration: Double) -> AVAudioPCMBuffer? {
        var phase = 0.0
        return renderBuffer(duration: duration) { [self] t in
            let freq = f0 * pow(f1 / f0, min(1, t / glideTime))
            phase += freq / sampleRate
            return wave(phase) * Self.env(t: t, attack: attack, peak: peak,
                                          duration: envDuration)
        }
    }

    /// JS noiseBuf through a biquad whose frequency glides exponentially
    /// f0 -> f1 over `glideTime` (f1 == f0 for a fixed filter).
    private func noiseBuffer(duration: Double, type: Biquad.Kind,
                             f0: Double, f1: Double, glideTime: Double, q: Double,
                             attack: Double, peak: Double,
                             envDuration: Double) -> AVAudioPCMBuffer? {
        var filter = Biquad()
        return renderBuffer(duration: duration) { [self] t in
            let freq = f0 * pow(f1 / f0, min(1, t / glideTime))
            let noise = Double.random(in: -1...1)
            let filtered = filter.process(noise, type: type, freq: freq, q: q,
                                          sampleRate: sampleRate)
            return filtered * Self.env(t: t, attack: attack, peak: peak,
                                       duration: envDuration)
        }
    }

    /// Rendered once per kind and cached, like JS caching noiseBuf.
    private func sfxBuffer(_ kind: String) -> AVAudioPCMBuffer? {
        if let cached = bufferCache[kind] { return cached }
        let buffer: AVAudioPCMBuffer?
        switch kind {
        case "shot", "eshot":
            // square 880/520 -> 140 over .09, env(.005, .075/.025, .1), stop .11
            let shot = kind == "shot"
            buffer = toneBuffer(duration: 0.11, wave: Self.square,
                                f0: shot ? 880 : 520, f1: 140, glideTime: 0.09,
                                attack: 0.005, peak: shot ? 0.075 : 0.025,
                                envDuration: 0.1)
        case "hit":
            // square 1950 fixed, env(.003, .055, .05), stop .06
            buffer = toneBuffer(duration: 0.06, wave: Self.square,
                                f0: 1950, f1: 1950, glideTime: 0.05,
                                attack: 0.003, peak: 0.055, envDuration: 0.05)
        case "boom", "bigboom":
            // noise -> lowpass 600/900 -> 60 over .7,
            // env(.01, .3/.5 * vol, .8), stop .85 (vol applied at the node)
            let big = kind == "bigboom"
            buffer = noiseBuffer(duration: 0.85, type: .lowpass,
                                 f0: big ? 900 : 600, f1: 60, glideTime: 0.7, q: 1,
                                 attack: 0.01, peak: big ? 0.5 : 0.3,
                                 envDuration: 0.8)
        case "missile":
            // noise -> bandpass Q1.2, 400 -> 2400 over .5, env(.05, .16, .75),
            // stop .8
            buffer = noiseBuffer(duration: 0.8, type: .bandpass,
                                 f0: 400, f1: 2400, glideTime: 0.5, q: 1.2,
                                 attack: 0.05, peak: 0.16, envDuration: 0.75)
        case "dry":
            // square 2400 -> 900 over .04, env(.002, .06, .05), stop .06
            buffer = toneBuffer(duration: 0.06, wave: Self.square,
                                f0: 2400, f1: 900, glideTime: 0.04,
                                attack: 0.002, peak: 0.06, envDuration: 0.05)
        case "lock", "locked", "click", "cash", "ring":
            // sine; base locked 1560 / lock 1040 / ring 880 / cash 1320 /
            // click 660. cash & ring step to base*1.5 at .09 and ring out
            // env(.005, .09, .28); the rest env(.005, .09, .09). JS stops
            // all at .3; short kinds are trimmed to .12 of audible tail.
            let base: Double = switch kind {
            case "locked": 1560
            case "lock": 1040
            case "ring": 880
            case "cash": 1320
            default: 660
            }
            let twoTone = kind == "cash" || kind == "ring"
            var phase = 0.0
            buffer = renderBuffer(duration: twoTone ? 0.3 : 0.12) { [self] t in
                let freq = twoTone && t >= 0.09 ? base * 1.5 : base
                phase += freq / sampleRate
                return sin(2 * .pi * phase)
                    * Self.env(t: t, attack: 0.005, peak: 0.09,
                               duration: twoTone ? 0.28 : 0.09)
            }
        case "hurt":
            // noise -> lowpass 500 fixed, env(.005, .22, .25), stop .26
            buffer = noiseBuffer(duration: 0.26, type: .lowpass,
                                 f0: 500, f1: 500, glideTime: 0.25, q: 1,
                                 attack: 0.005, peak: 0.22, envDuration: 0.25)
        case "win":
            // triangle arpeggio [523, 659, 784, 1046], notes staggered .13,
            // each env attack .02 to .14, decay to 0.0001 at noteStart+.4,
            // stop noteStart+.45
            let notes: [Double] = [523, 659, 784, 1046]
            var phases = [Double](repeating: 0, count: notes.count)
            buffer = renderBuffer(duration: 0.45 + 3 * 0.13) { [self] t in
                var mix = 0.0
                for (i, freq) in notes.enumerated() {
                    let local = t - Double(i) * 0.13
                    guard local >= 0 else { continue }
                    phases[i] += freq / sampleRate
                    mix += Self.triangle(phase: phases[i])
                        * Self.env(t: local, attack: 0.02, peak: 0.14,
                                   duration: 0.4)
                }
                return mix
            }
        default:
            return nil
        }
        if let buffer { bufferCache[kind] = buffer }
        return buffer
    }

    private func renderBuffer(duration: Double,
                              sample: (Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: frames),
              let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            let value = sample(Double(frame) / sampleRate)
            channel[frame] = Float(min(1, max(-1, value)))
        }
        return buffer
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() }
        else { DispatchQueue.main.async(execute: work) }
    }
}

// MARK: - RBJ biquad (WebAudio BiquadFilterNode equivalent)

private struct Biquad {
    enum Kind { case lowpass, bandpass }
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    mutating func process(_ x: Double, type: Kind, freq: Double, q: Double,
                          sampleRate: Double) -> Double {
        let f = min(max(freq, 10), sampleRate * 0.45)
        let w = 2 * Double.pi * f / sampleRate
        let alpha = sin(w) / (2 * q)
        let cosW = cos(w)
        let b0: Double, b1: Double, b2: Double
        switch type {
        case .lowpass:
            b0 = (1 - cosW) / 2; b1 = 1 - cosW; b2 = (1 - cosW) / 2
        case .bandpass:   // WebAudio bandpass: constant 0 dB peak gain
            b0 = alpha; b1 = 0; b2 = -alpha
        }
        let a0 = 1 + alpha, a1 = -2 * cosW, a2 = 1 - alpha
        let y = (b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

// MARK: - Engine + wind voice (JS audioInit oscillators + engineSound)

/// Render-thread state. Targets are written on the main queue and read in
/// the render callback; they are plain Floats, smoothed per-sample with the
/// JS setTargetAtTime time constants (0.12 s engine, 0.18 s wind), so a
/// torn read can at worst bend one sample's target inaudibly.
private final class EngineVoice: @unchecked Sendable {
    // JS initial state: saw 55 Hz, triangle sub 28 Hz (never retuned by
    // engineSound — only the saw, filter and gains move), lowpass 320 Hz,
    // engineGain 0, windGain 0.
    var targetFrequency: Float = 55
    var targetFilterFrequency: Float = 320
    var targetGain: Float = 0
    var targetWindGain: Float = 0

    private var sampleRate: Float = 44_100
    private var frequency: Float = 55
    private var filterFrequency: Float = 320
    private var gain: Float = 0
    private var windGain: Float = 0
    private var phase: Float = 0
    private var subPhase: Float = 0
    private var lowpassState: Float = 0
    // Wind bandpass 620 Hz, Q 0.55: coefficients fixed, precomputed.
    private var windB0: Float = 0, windB2: Float = 0
    private var windA1: Float = 0, windA2: Float = 0
    private var windX1: Float = 0, windX2: Float = 0
    private var windY1: Float = 0, windY2: Float = 0
    private var noiseState: UInt64 = 0x9E37_79B9_7F4A_7C15

    func prepare(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        let w = 2 * Double.pi * 620 / sampleRate
        let alpha = sin(w) / (2 * 0.55)
        let a0 = 1 + alpha
        windB0 = Float(alpha / a0)
        windB2 = Float(-alpha / a0)
        windA1 = Float(-2 * cos(w) / a0)
        windA2 = Float((1 - alpha) / a0)
    }

    func render(isSilence: UnsafeMutablePointer<ObjCBool>,
                frameCount: AVAudioFrameCount,
                outputData: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(outputData)
        guard let data = buffers.first?.mData else {
            isSilence.pointee = true
            return
        }
        isSilence.pointee = false
        let out = data.assumingMemoryBound(to: Float.self)
        // setTargetAtTime tau -> per-sample one-pole coefficient.
        let engineCoeff = 1 - expf(-1 / (0.12 * sampleRate))
        let windCoeff = 1 - expf(-1 / (0.18 * sampleRate))

        for frame in 0..<Int(frameCount) {
            frequency += (targetFrequency - frequency) * engineCoeff
            filterFrequency += (targetFilterFrequency - filterFrequency) * engineCoeff
            gain += (targetGain - gain) * engineCoeff
            windGain += (targetWindGain - windGain) * windCoeff

            phase += frequency / sampleRate
            if phase >= 1 { phase -= floorf(phase) }
            subPhase += 28 / sampleRate
            if subPhase >= 1 { subPhase -= floorf(subPhase) }
            let saw = 2 * phase - 1
            let sub = 2 * fabsf(2 * (subPhase - floorf(subPhase + 0.5))) - 1

            // One-pole lowpass standing in for the JS biquad; cutoff is the
            // exact engineSound value, response shape is close at these
            // low frequencies/gains.
            let alpha = 1 - expf(-2 * .pi * filterFrequency / sampleRate)
            lowpassState += alpha * ((saw + sub) - lowpassState)

            // White noise (LCG; render thread must not allocate or lock).
            noiseState = noiseState &* 6364136223846793005 &+ 1442695040888963407
            let noise = Float(Int64(bitPattern: noiseState >> 11))
                / Float(1 << 53) * 2 - 1
            let wind = windB0 * noise + windB2 * windX2
                - windA1 * windY1 - windA2 * windY2
            windX2 = windX1; windX1 = noise
            windY2 = windY1; windY1 = wind

            out[frame] = lowpassState * gain + wind * windGain
        }
    }
}

// MARK: - Haptics (JS HAPTIC_PATTERNS / haptic)

/// JS gates every pattern behind SET.rumble; `enabled` is that toggle.
/// Each JS pulse is [strongMagnitude, weakMagnitude, durationMs] for the
/// gamepad's dual-rumble actuator, and JS simultaneously posts the pulse to
/// the native shell for phone haptics — so fire() drives both the connected
/// controller (GCDeviceHaptics/CoreHaptics) and the phone's feedback
/// generators, with pulses spaced duration + 55 ms apart, as JS does.
enum Haptics {
    static var enabled: Bool = true

    // Exact JS HAPTIC_PATTERNS table: [strong, weak, ms] per pulse.
    private static let patterns: [String: [(strong: Double, weak: Double, ms: Double)]] = [
        "confirm":   [(0.18, 0.28, 45)],
        "lock":      [(0.30, 0.55, 70), (0.30, 0.55, 70)],
        "cannon":    [(0.10, 0.26, 38)],
        "missile":   [(0.45, 0.30, 90), (0.20, 0.15, 80)],
        "flare":     [(0.22, 0.32, 80)],
        "damage":    [(0.75, 0.40, 170)],
        "explosion": [(0.90, 0.55, 260), (0.45, 0.30, 180)],
        "win":       [(0.35, 0.40, 110), (0.50, 0.45, 140)],
    ]

    /// Patterns: confirm, lock, cannon, missile, flare, damage, explosion,
    /// win. Aliases: "fire" -> cannon (the v2.7 native-shell vocabulary was
    /// fire|damage|lock|explosion), "hurt" -> damage, "locked" -> lock.
    /// Unknown patterns are ignored, as in JS. Focus movement deliberately
    /// has no haptic (JS comment) — there is no pattern for it.
    static func fire(_ pattern: String) {
        guard enabled else { return }
        let resolved: String
        switch pattern {
        case "fire": resolved = "cannon"
        case "hurt": resolved = "damage"
        case "locked": resolved = "lock"
        default: resolved = pattern
        }
        guard let pulses = patterns[resolved] else { return }
        let work = {
            var delay = 0.0
            for pulse in pulses {
                if delay == 0 {
                    playPulse(kind: resolved, pulse: pulse)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        guard enabled else { return }
                        playPulse(kind: resolved, pulse: pulse)
                    }
                }
                delay += (pulse.ms + 55) / 1000
            }
        }
        if Thread.isMainThread { work() }
        else { DispatchQueue.main.async(execute: work) }
    }

    // Phone generators are kept alive and re-prepared, per UIKit guidance.
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private static let notificationGenerator = UINotificationFeedbackGenerator()
    private static let selectionGenerator = UISelectionFeedbackGenerator()

    private static func playPulse(kind: String,
                                  pulse: (strong: Double, weak: Double, ms: Double)) {
        // Phone side: same mapping the v2.7 shell bridge used — damage and
        // explosion are notification errors, lock is a selection tick,
        // everything else is an impact scaled by max(strong, weak), which
        // is the intensity JS posted to the shell.
        let intensity = max(pulse.strong, pulse.weak)
        switch kind {
        case "damage", "explosion":
            notificationGenerator.prepare()
            notificationGenerator.notificationOccurred(.error)
        case "lock", "confirm":
            selectionGenerator.prepare()
            selectionGenerator.selectionChanged()
        default:
            let generator = intensity > 0.66 ? heavyGenerator
                : intensity > 0.33 ? mediumGenerator : lightGenerator
            generator.prepare()
            generator.impactOccurred(
                intensity: CGFloat(min(1, max(0.1, intensity))))
        }
        // Controller side: JS dual-rumble strong/weak/duration.
        rumbleController(strong: pulse.strong, weak: pulse.weak, ms: pulse.ms)
    }

    // Cached CoreHaptics engine for the current controller; creating one
    // per pulse would add latency and can fail under rapid fire.
    private static var cachedEngine: CHHapticEngine?
    private static var cachedControllerID: ObjectIdentifier?

    private static func rumbleController(strong: Double, weak: Double, ms: Double) {
        guard let controller = GCController.controllers()
                .first(where: { $0.haptics != nil }),
              let deviceHaptics = controller.haptics
        else { return }   // no actuator: degrade silently, as JS does

        let controllerID = ObjectIdentifier(controller)
        if cachedControllerID != controllerID || cachedEngine == nil {
            cachedEngine = deviceHaptics.createEngine(withLocality: .default)
            cachedControllerID = controllerID
            cachedEngine?.stoppedHandler = { _ in
                DispatchQueue.main.async {
                    cachedEngine = nil
                    cachedControllerID = nil
                }
            }
            if let engine = cachedEngine {
                engine.resetHandler = { [weak engine] in
                    try? engine?.start()
                }
            }
        }
        guard let engine = cachedEngine else { return }
        do {
            try engine.start()
            // strong -> intensity, weak -> sharpness, duration as given.
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity,
                                           value: Float(min(1, max(0, strong)))),
                    CHHapticEventParameter(parameterID: .hapticSharpness,
                                           value: Float(min(1, max(0, weak)))),
                ],
                relativeTime: 0,
                duration: ms / 1000)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // Rumble is best-effort; drop the cached engine so the next
            // pulse rebuilds it, and never let it take the game down.
            cachedEngine = nil
            cachedControllerID = nil
        }
    }
}
