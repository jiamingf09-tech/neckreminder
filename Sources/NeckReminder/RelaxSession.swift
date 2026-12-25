import AppKit
import AVFoundation
import NeckReminderCore

/// Runs a timed routine step by step. Before every exercise there is a short "get ready"
/// pause (Settings › 放松指南, default 8 s) showing what comes next and how to do it.
@MainActor
final class RelaxSession: NSObject, ObservableObject {
    enum Phase { case prepare, exercise }

    @Published private(set) var routine: Routine?
    @Published private(set) var phase: Phase = .prepare
    @Published private(set) var index = 0
    @Published private(set) var isPaused = false
    @Published private(set) var finished = false
    /// Deadline of the current phase while running (nil when paused or idle).
    @Published private(set) var stepEnd: Date?
    /// Frozen remaining seconds while paused (also used as initial duration).
    @Published private(set) var pausedRemaining: TimeInterval = 0

    var onStarted: (() -> Void)?
    /// `active` = time actually spent on the routine (pauses excluded), `total` = routine length.
    var onEnded: ((_ completed: Bool, _ active: TimeInterval, _ total: TimeInterval) -> Void)?
    var onPauseChanged: ((Bool) -> Void)?
    /// An exercise was done (its timer ran out or the user moved on after most of it).
    var onExerciseDone: ((String) -> Void)?

    private let prefs: Preferences
    private var stepTimer: Timer?
    private var runningSince: Date?
    private var activeTime: TimeInterval = 0
    private var speech: AVSpeechSynthesizer?
    private var cachedVoiceLang: String?
    private var cachedVoice: AVSpeechSynthesisVoice?
    private var cachedSounds: [String: NSSound] = [:]

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
    }

    var isRunning: Bool { routine != nil && !finished }

    var currentStep: RoutineStep? {
        guard let routine, routine.steps.indices.contains(index) else { return nil }
        return routine.steps[index]
    }

    var nextStep: RoutineStep? {
        guard let routine, routine.steps.indices.contains(index + 1) else { return nil }
        return routine.steps[index + 1]
    }

    private var prep: Int { max(0, prefs.prepSeconds) }

    /// Length of the current phase.
    var phaseLength: TimeInterval {
        guard let step = currentStep else { return 1 }
        return TimeInterval(phase == .prepare ? max(1, prep) : step.seconds)
    }

    func stepRemaining(at date: Date = Date()) -> TimeInterval {
        if isPaused { return max(0, pausedRemaining) }
        guard let stepEnd else { return max(0, pausedRemaining) }
        return max(0, stepEnd.timeIntervalSince(date))
    }

    func totalRemaining(at date: Date = Date()) -> TimeInterval {
        guard let routine, let step = currentStep else { return 0 }
        let later = routine.steps.dropFirst(index + 1).reduce(0) { $0 + $1.seconds + prep }
        let rest = phase == .prepare ? step.seconds : 0
        return stepRemaining(at: date) + TimeInterval(rest + later)
    }

    func overallProgress(at date: Date = Date()) -> Double {
        guard let routine else { return 0 }
        let total = TimeInterval(routine.totalSeconds(withPreparation: prep))
        return total > 0 ? max(0, min(1, 1 - totalRemaining(at: date) / total)) : 0
    }

    func start(_ routine: Routine) {
        if isRunning { end(completed: false) }
        self.routine = routine
        finished = false
        isPaused = false
        runningSince = Date()
        activeTime = 0
        onStarted?()
        go(to: 0)
    }

    func togglePause() {
        if isPaused { resume() } else { pause() }
    }

    func pause() {
        guard isRunning, !isPaused else { return }
        stepTimer?.invalidate()
        stepTimer = nil
        pausedRemaining = max(0, stepEnd?.timeIntervalSinceNow ?? pausedRemaining)
        stepEnd = nil
        isPaused = true
        if let pausedAt = runningSince { activeTime += Date().timeIntervalSince(pausedAt) }
        runningSince = nil
        onPauseChanged?(true)
    }

    func resume() {
        guard isRunning, isPaused else { return }
        stepEnd = Date().addingTimeInterval(pausedRemaining)
        isPaused = false
        runningSince = Date()
        scheduleStepTimer()
        onPauseChanged?(false)
    }

    /// During "get ready": start the exercise now. During an exercise: move on.
    func next() {
        guard let routine else { return }
        if phase == .prepare {
            beginExercise()
            return
        }
        if let step = currentStep, stepRemaining() <= TimeInterval(step.seconds) / 2 {
            onExerciseDone?(step.exercise.id)
        }
        if index + 1 < routine.steps.count { go(to: index + 1) } else { complete() }
    }

    func previous() {
        guard routine != nil else { return }
        go(to: max(0, index - 1))
    }

    /// Stop early.
    func stop() {
        guard routine != nil else { return }
        end(completed: false)
    }

    /// Leave the "finished" screen.
    func close() {
        routine = nil
        finished = false
    }

    /// Go to a step, starting with its "get ready" pause.
    private func go(to newIndex: Int) {
        guard let routine, routine.steps.indices.contains(newIndex) else { return }
        index = newIndex
        let step = routine.steps[newIndex]
        unpauseIfNeeded()
        guard prep > 0 else {
            beginExercise()
            return
        }
        phase = .prepare
        pausedRemaining = TimeInterval(prep)
        stepEnd = Date().addingTimeInterval(pausedRemaining)
        scheduleStepTimer()
        announcePrepare(step)
    }

    private func beginExercise() {
        guard let step = currentStep else { return }
        unpauseIfNeeded()
        phase = .exercise
        pausedRemaining = TimeInterval(step.seconds)
        stepEnd = Date().addingTimeInterval(pausedRemaining)
        scheduleStepTimer()
        announceStart(step)
    }

    private func unpauseIfNeeded() {
        if isPaused {
            isPaused = false
            runningSince = Date()
            onPauseChanged?(false)
        }
    }

    private func scheduleStepTimer() {
        stepTimer?.invalidate()
        stepTimer = nil
        guard isRunning, !isPaused, let stepEnd else { return }
        let delay = max(0.01, stepEnd.timeIntervalSinceNow)
        let t = Timer(timeInterval: delay, target: self, selector: #selector(stepTimerFired), userInfo: nil, repeats: false)
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        stepTimer = t
    }

    @objc private func stepTimerFired() {
        stepTimer = nil
        guard isRunning, !isPaused, let stepEnd else { return }
        let left = stepEnd.timeIntervalSinceNow
        if left > 0.05 {
            scheduleStepTimer()
            return
        }
        next()
    }

    /// Voice guidance switched off mid-session: stop talking right away.
    func voiceSettingChanged() {
        if !prefs.voiceGuidance { speech?.stopSpeaking(at: .immediate) }
    }

    private func complete() {
        if prefs.stepChime { playChime("Glass") }
        if prefs.voiceGuidance { say(tr("完成！做得很好。", "All done. Great job.")) }
        end(completed: true)
        finished = true
    }

    private func end(completed: Bool) {
        stepTimer?.invalidate()
        stepTimer = nil
        stepEnd = nil
        pausedRemaining = 0
        let total = TimeInterval(routine?.totalSeconds ?? 0)
        let elapsed = activeTime + (runningSince.map { Date().timeIntervalSince($0) } ?? 0)
        runningSince = nil
        activeTime = 0
        if !completed {
            routine = nil
            finished = false
            speech?.stopSpeaking(at: .immediate)
        }
        onEnded?(completed, elapsed, total)
    }

    private func playChime(_ name: String) {
        let sound: NSSound?
        if let existing = cachedSounds[name] {
            sound = existing
        } else if let loaded = NSSound(named: name) {
            cachedSounds[name] = loaded
            sound = loaded
        } else {
            sound = nil
        }
        sound?.stop()
        sound?.play()
    }

    private func announcePrepare(_ step: RoutineStep) {
        if prefs.stepChime { playChime("Tink") }
        if prefs.voiceGuidance {
            var text = tr("下一个：", "Next: ") + step.title
            if let first = step.exercise.howTo.first { text += tr("。", ". ") + first.text }
            say(text)
        }
    }

    private func announceStart(_ step: RoutineStep) {
        if prefs.stepChime { playChime("Pop") }
        if prefs.voiceGuidance && prep > 0 { say(tr("开始", "Go")) }
        if prefs.voiceGuidance && prep == 0 {
            var text = step.title
            if let first = step.exercise.howTo.first { text += tr("。", ". ") + first.text }
            say(text)
        }
    }

    private func say(_ text: String) {
        let lang = L10n.isChinese ? "zh-CN" : "en-US"
        // Defer TTS to the next run-loop turn so the step transition UI renders first.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.prefs.voiceGuidance else { return }
                let synth = self.speech ?? {
                    let s = AVSpeechSynthesizer()
                    self.speech = s
                    return s
                }()
                synth.stopSpeaking(at: .immediate)
                let utterance = AVSpeechUtterance(string: text)
                if self.cachedVoiceLang != lang {
                    self.cachedVoiceLang = lang
                    self.cachedVoice = AVSpeechSynthesisVoice(language: lang)
                }
                utterance.voice = self.cachedVoice
                synth.speak(utterance)
            }
        }
    }
}
