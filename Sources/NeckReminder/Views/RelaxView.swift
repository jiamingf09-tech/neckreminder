import SwiftUI
import NeckReminderCore

struct RelaxView: View {
    @EnvironmentObject var session: RelaxSession

    var body: some View {
        if session.routine != nil {
            RoutinePlayerView()
        } else {
            RoutinePickerView()
        }
    }
}

// MARK: - Picking a routine

struct RoutinePickerView: View {
    @EnvironmentObject var session: RelaxSession
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var content: ContentStore
    @State private var minutes: Int?
    @State private var seed = UInt64.random(in: 1...(UInt64.max / 2))
    /// Exercises in the mix currently on screen. The next shuffle leaves them out.
    @State private var avoided: Set<String> = []
    @State private var editingCombo: CustomRoutine?
    @State private var comboToDelete: CustomRoutine?

    private var length: Int { minutes ?? prefs.defaultRoutineMinutes }

    private var selected: Routine {
        prefs.variedRoutines
            ? RoutineGenerator.generate(minutes: length, lastDone: content.lastDone, seed: seed,
                                        avoid: avoided, rare: Set(prefs.rareExerciseIDs))
            : ExerciseLibrary.routine(minutes: length)
    }

    var body: some View {
        let routine = selected
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: tr("颈椎舒缓指南", "Neck relief guide"),
                           subtitle: tr("你现在有多少时间？选一个时长，跟着计时一步步做。",
                                        "How much time do you have? Pick a length and follow the timer."))

                HStack(spacing: 10) {
                    ForEach(RoutineGenerator.lengths, id: \.self) { m in
                        durationButton(m)
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(routine.title.text).scaledFont(18, weight: .bold)
                                Text(routine.subtitle.text).foregroundColor(.secondary)
                                Text(durationSummary(routine)).scaledFont(11.5).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button {
                                session.start(routine)
                            } label: {
                                Label(tr("开始", "Start"), systemImage: "play.fill")
                                    .scaledFont(15, weight: .semibold)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Palette.accent)
                            .controlSize(.large)
                        }
                        HStack {
                            Picker("", selection: $prefs.variedRoutines) {
                                Text(tr("推荐组合（每次不同）", "Varied mix")).tag(true)
                                Text(tr("经典版", "Classic")).tag(false)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(maxWidth: 320)
                            if prefs.variedRoutines {
                                Button {
                                    avoided = Set(routine.steps.map(\.exercise.id))
                                    var next = UInt64.random(in: 1...(UInt64.max / 2))
                                    if next == seed { next &+= 1 }
                                    seed = next
                                } label: {
                                    Label(tr("换一组", "Shuffle"), systemImage: "shuffle")
                                }
                                .help(tr("换成另一批动作，尽量不重复现在这组",
                                         "Replace this set — avoid repeating the exercises on screen"))
                            }
                            Spacer()
                        }
                        if !prefs.rareExerciseIDs.isEmpty {
                            Text(tr("\(prefs.rareExerciseIDs.count) 个动作已设为较少出现，换一组时会少安排它们。",
                                    "\(prefs.rareExerciseIDs.count) exercises are set to appear less often, so shuffle picks them less."))
                                .scaledFont(11)
                                .foregroundColor(.secondary)
                        }
                        Divider()
                        RoutineStepList(routine: routine)
                    }
                }

                combosCard

                GuideExtrasView()
            }
            .padding(24)
        }
        .sheet(item: $editingCombo) { combo in
            ComboEditor(combo: combo)
        }
        .confirmationDialog(tr("删除这个组合？", "Delete this combo?"), isPresented: Binding(
            get: { comboToDelete != nil }, set: { if !$0 { comboToDelete = nil } })) {
            Button(tr("删除", "Delete"), role: .destructive) {
                if let c = comboToDelete { content.delete(c) }
                comboToDelete = nil
            }
        }
    }

    private func durationSummary(_ r: Routine) -> String {
        let prep = prefs.prepSeconds
        let total = r.totalSeconds(withPreparation: prep)
        return tr("\(r.steps.count) 个动作 · 动作 \(formatClock(TimeInterval(r.totalSeconds))) + 每个动作前 \(prep) 秒准备 ≈ \(formatClock(TimeInterval(total)))",
                  "\(r.steps.count) steps · \(formatClock(TimeInterval(r.totalSeconds))) of exercise + \(prep) s to get ready before each ≈ \(formatClock(TimeInterval(total)))")
    }

    private var combosCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(tr("我的组合", "My combos"), systemImage: "square.stack.3d.up").scaledFont(13, weight: .semibold)
                    Spacer()
                    Button {
                        editingCombo = CustomRoutine(name: tr("我的组合 \(content.customRoutines.count + 1)",
                                                             "My combo \(content.customRoutines.count + 1)"))
                    } label: {
                        Label(tr("新建组合", "New combo"), systemImage: "plus")
                    }
                }
                if content.customRoutines.isEmpty {
                    Text(tr("把动作库里喜欢的动作组合起来，按自己的节奏练。也可以在「动作库」里点「加入组合」。",
                            "Combine your favourite exercises and practise at your own pace — or use “Add to combo” in the exercise library."))
                        .scaledFont(12)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(content.customRoutines) { combo in
                    let r = content.routine(for: combo)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(combo.name.isEmpty ? tr("未命名组合", "Untitled combo") : combo.name)
                                .scaledFont(13, weight: .medium)
                            Text(tr("\(r.steps.count) 个动作 · \(formatClock(TimeInterval(r.totalSeconds)))",
                                    "\(r.steps.count) steps · \(formatClock(TimeInterval(r.totalSeconds)))"))
                                .scaledFont(11)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button { session.start(r) } label: { Label(tr("开始", "Start"), systemImage: "play.fill") }
                            .disabled(r.steps.isEmpty)
                        Button { editingCombo = combo } label: { Image(systemName: "pencil") }
                            .help(tr("编辑", "Edit"))
                        Button { comboToDelete = combo } label: { Image(systemName: "trash") }
                            .help(tr("删除", "Delete"))
                    }
                    .buttonStyle(.borderless)
                    if combo.id != content.customRoutines.last?.id { Divider() }
                }
            }
        }
    }

    private func durationButton(_ m: Int) -> some View {
        let isSelected = m == length
        return Button {
            if m != length { avoided = [] }
            minutes = m
        } label: {
            VStack(spacing: 2) {
                Text("\(m)")
                    .scaledFont(26, weight: .bold, design: .rounded)
                Text(tr("分钟", "min")).scaledFont(10.5)
                Text(ExerciseLibrary.routine(minutes: m).title.text).scaledFont(10).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundColor(isSelected ? .white : .primary)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(Palette.gradient) : AnyShapeStyle(Color.primary.opacity(0.06)))
            )
        }
        .buttonStyle(.plain)
    }
}

/// The steps of a routine with durations.
struct RoutineStepList: View {
    let routine: Routine
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        ForEach(routine.steps) { step in
            HStack(spacing: 10) {
                Image(systemName: step.exercise.symbol)
                    .frame(width: 22)
                    .foregroundColor(Palette.accent)
                Text(step.title)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if step.exercise.needsStanding {
                    Text(tr("站立", "standing"))
                        .scaledFont(10)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                }
                if step.exercise.isCustom {
                    Text(tr("我的", "mine"))
                        .scaledFont(10)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Palette.accent.opacity(0.15)))
                }
                if prefs.isRare(step.exercise.id) {
                    Text(tr("较少出现", "less often"))
                        .scaledFont(10)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                }
                Spacer(minLength: 4)
                Button {
                    prefs.setRare(step.exercise.id, !prefs.isRare(step.exercise.id))
                } label: {
                    Image(systemName: prefs.isRare(step.exercise.id) ? "eye.slash.fill" : "eye.slash")
                        .foregroundColor(prefs.isRare(step.exercise.id) ? .orange : .secondary)
                }
                .buttonStyle(.borderless)
                .help(prefs.isRare(step.exercise.id)
                      ? tr("恢复正常排次", "Show at the normal rate")
                      : tr("较少出现：推荐组合大约只排原来三分之一的次数",
                           "Show less often: suggested mixes pick this about a third as often"))
                Text(formatClock(TimeInterval(step.seconds)))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            .scaledFont(12)
        }
    }
}

/// Ergonomics, video references and the safety note.
struct GuideExtrasView: View {
    @State private var video: VideoLink?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("工位小调整，效果常常比拉伸更持久", "Small desk changes often help more than any stretch"),
                          systemImage: "desktopcomputer")
                        .scaledFont(13, weight: .semibold)
                    ForEach(ExerciseLibrary.ergonomicTips, id: \.self) { tip in
                        HStack(alignment: .top, spacing: 8) {
                            Text("•")
                            Text(tip.text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("参考视频（YouTube）", "Video references (YouTube)"), systemImage: "play.rectangle")
                        .scaledFont(13, weight: .semibold)
                    Text(tr("本指南的动作参考了 YouTube 上常见的 “neck pain relief exercises” 系列，点击可搜索对应频道的示范视频。",
                            "These routines follow the popular “neck pain relief exercises” videos on YouTube. Click to search for demonstrations."))
                        .scaledFont(12)
                        .foregroundColor(.secondary)
                    ForEach(ExerciseLibrary.videoReferences, id: \.query) { ref in
                        Button {
                            video = .youtube(ref.title.text, query: ref.query)
                        } label: {
                            Label(ref.title.text, systemImage: "play.rectangle")
                        }
                        .buttonStyle(.link)
                    }
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "cross.case").foregroundColor(.red)
                Text(ExerciseLibrary.safetyNote.text)
                    .scaledFont(12)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(item: $video) { VideoSheet(video: $0) }
    }
}

// MARK: - Running a routine

struct RoutinePlayerView: View {
    @EnvironmentObject var session: RelaxSession
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var achievements: AchievementStore
    @EnvironmentObject var navigation: Navigation
    @State private var video: VideoLink?
    @State private var celebrate = 0

    var body: some View {
        if session.finished {
            finishedView
        } else if let step = session.currentStep, let routine = session.routine {
            VStack(spacing: 0) {
                header(routine)
                ScrollView {
                    stepView(step)
                        .padding(24)
                }
                controls
            }
            .sheet(item: $video) { VideoSheet(video: $0) }
        }
    }

    private func header(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(routine.minutes > 0 ? "\(routine.title.text) · \(routine.minutes) \(tr("分钟", "min"))" : routine.title.text)
                    .scaledFont(13, weight: .semibold)
                Spacer()
                voiceButton
                textSizeButtons
                TimelineView(.animation(minimumInterval: 0.25, paused: session.isPaused)) { context in
                    Text(tr("剩余 \(formatClock(session.totalRemaining(at: context.date)))",
                            "\(formatClock(session.totalRemaining(at: context.date))) left"))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
            }
            TimelineView(.animation(minimumInterval: 0.25, paused: session.isPaused)) { context in
                ProgressView(value: session.overallProgress(at: context.date))
                    .tint(Palette.accent)
            }
            Text(tr("第 \(session.index + 1) / \(routine.steps.count) 个动作", "Step \(session.index + 1) of \(routine.steps.count)"))
                .scaledFont(10.5)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    /// Voice guidance on / off (off by default).
    private var voiceButton: some View {
        Button {
            prefs.voiceGuidance.toggle()
            session.voiceSettingChanged()
        } label: {
            Label(prefs.voiceGuidance ? tr("语音播报：开", "Voice: on") : tr("语音播报：关", "Voice: off"),
                  systemImage: prefs.voiceGuidance ? "speaker.wave.2.fill" : "speaker.slash")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(prefs.voiceGuidance ? Palette.accent : .secondary)
        }
        .buttonStyle(.borderless)
        .help(tr("切换动作时是否朗读动作名称和要领", "Read out each exercise and its first instruction"))
        .padding(.trailing, 10)
    }

    /// Quick text size adjustment right where the guidance is read.
    private var textSizeButtons: some View {
        HStack(spacing: 2) {
            Button { prefs.textScale = TextScale.step(prefs.textScale, up: false) } label: {
                Text("A−").font(.system(size: 11, weight: .semibold))
            }
            .disabled(prefs.textScale <= TextScale.options.first! + 0.001)
            .help(tr("缩小文字", "Smaller text"))
            Text(TextScale.label(prefs.textScale))
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 40)
            Button { prefs.textScale = TextScale.step(prefs.textScale, up: true) } label: {
                Text("A+").font(.system(size: 14, weight: .semibold))
            }
            .disabled(prefs.textScale >= TextScale.options.last! - 0.001)
            .help(tr("放大文字", "Larger text"))
        }
        .buttonStyle(.borderless)
        .padding(.trailing, 12)
    }

    private static let prepGradient = LinearGradient(colors: [Color.orange, Color(red: 0.98, green: 0.75, blue: 0.2)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing)

    private func stepView(_ step: RoutineStep) -> some View {
        let preparing = session.phase == .prepare
        return HStack(alignment: .top, spacing: 28) {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: session.isPaused)) { context in
                let remaining = session.stepRemaining(at: context.date)
                ZStack {
                    ProgressRing(progress: 1 - remaining / session.phaseLength, lineWidth: 12,
                                 gradient: preparing ? Self.prepGradient : Palette.gradient,
                                 animate: false)
                    VStack(spacing: 4) {
                        if preparing {
                            Text(tr("准备", "Get ready"))
                                .scaledFont(14, weight: .semibold)
                                .foregroundColor(.orange)
                        } else {
                            Image(systemName: step.exercise.symbol)
                                .scaledFont(30)
                                .foregroundColor(Palette.accent)
                        }
                        Text(preparing ? "\(Int(remaining.rounded(.up)))" : formatClock(remaining))
                            .scaledFont(preparing ? 48 : 40, weight: .bold, design: .rounded)
                            .monospacedDigit()
                            .singleLineFitted(maxWidth: 148)
                        if preparing {
                            Text(tr("然后做 \(formatClock(TimeInterval(step.seconds)))", "then \(formatClock(TimeInterval(step.seconds)))"))
                                .scaledFont(11)
                                .foregroundColor(.secondary)
                                .singleLineFitted(maxWidth: 148)
                        }
                        if session.isPaused {
                            Text(tr("已暂停", "Paused")).scaledFont(10.5).foregroundColor(.orange)
                        }
                    }
                }
            }
            .frame(width: 190, height: 190)

            VStack(alignment: .leading, spacing: 12) {
                if preparing {
                    Label(tr("下一个动作 · 先看看怎么做", "Up next · have a look first"), systemImage: "eye")
                        .scaledFont(13, weight: .semibold)
                        .foregroundColor(.orange)
                }
                Text(step.exercise.name.text)
                    .scaledFont(34, weight: .bold, design: .rounded)
                if let side = step.side {
                    Text(side.label)
                        .scaledFont(16, weight: .semibold)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Capsule().fill(Palette.accent.opacity(0.18)))
                }
                Text(step.exercise.summary.text)
                    .scaledFont(16)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(step.exercise.howTo.enumerated()), id: \.offset) { i, line in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1).").monospacedDigit().foregroundColor(Palette.accent)
                            Text(line.text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .scaledFont(19)
                Label(step.exercise.dosage.text, systemImage: "repeat").scaledFont(16, weight: .medium)
                if let caution = step.exercise.caution {
                    Label(caution.text, systemImage: "exclamationmark.triangle")
                        .scaledFont(15)
                        .foregroundColor(.orange)
                }
                Button {
                    video = .youtube(step.exercise.name.text, query: step.exercise.youtubeQuery)
                } label: {
                    Label(tr("观看示范视频", "Watch a demo video"), systemImage: "play.rectangle")
                        .scaledFont(14)
                }
                .buttonStyle(.link)
                if let next = session.nextStep {
                    Text(tr("下一个：\(next.title)", "Up next: \(next.title)"))
                        .scaledFont(14)
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { session.previous() } label: { Label(tr("上一个", "Previous"), systemImage: "backward.fill") }
                .disabled(session.index == 0)
            Button { session.togglePause() } label: {
                Label(session.isPaused ? tr("继续", "Resume") : tr("暂停", "Pause"),
                      systemImage: session.isPaused ? "play.fill" : "pause.fill")
                    .frame(minWidth: 80)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accent)
            Button { session.next() } label: {
                session.phase == .prepare
                    ? Label(tr("现在开始", "Start now"), systemImage: "forward.end.fill")
                    : Label(tr("下一个", "Next"), systemImage: "forward.fill")
            }
            Spacer()
            Button(role: .destructive) { session.stop() } label: { Text(tr("结束", "End")) }
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.bar)
    }

    private var finishedView: some View {
        ZStack {
            FireworksLayer(trigger: celebrate)
                .allowsHitTesting(false)
            VStack(spacing: 14) {
                Image(systemName: "party.popper.fill")
                    .scaledFont(64)
                    .foregroundStyle(LinearGradient(colors: [.pink, .orange, .yellow], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .scaleEffect(celebrate > 0 ? 1 : 0.4)
                    .animation(.spring(response: 0.5, dampingFraction: 0.55), value: celebrate)
                Text(tr("完成！你的颈椎会感谢你", "Done! Your neck says thanks"))
                    .scaledFont(28, weight: .bold, design: .rounded)
                if let routine = session.routine {
                    Text(tr("完成了「\(routine.title.text)」（\(routine.steps.count) 个动作，\(formatClock(TimeInterval(routine.totalSeconds)))），连续时长已清零。",
                            "You finished “\(routine.title.text)” (\(routine.steps.count) steps, \(formatClock(TimeInterval(routine.totalSeconds)))). The continuous count has restarted."))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                if let r = achievements.lastResult {
                    rewardRow(r)
                    levelBar
                    if !r.newAchievements.isEmpty {
                        VStack(spacing: 8) {
                            Text(tr("新解锁", "Unlocked")).scaledFont(12, weight: .semibold).foregroundColor(.secondary)
                            HStack(spacing: 10) {
                                ForEach(r.newAchievements) { a in
                                    HStack(spacing: 6) {
                                        Image(systemName: a.symbol)
                                            .foregroundColor(.white)
                                            .frame(width: 26, height: 26)
                                            .background(Circle().fill(TierStyle.gradient(a.tier)))
                                        Text(a.title.text).scaledFont(12, weight: .semibold)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                                }
                            }
                        }
                    }
                }
                HStack {
                    if let routine = session.routine {
                        Button(tr("再来一次", "Again")) { session.start(routine) }
                    }
                    Button(tr("查看成就", "Achievements")) {
                        session.close()
                        navigation.section = .achievements
                    }
                    Button(tr("返回", "Back")) { session.close() }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                }
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding(40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { celebrate += 1 }
    }

    private func rewardRow(_ r: AchievementStore.SessionResult) -> some View {
        HStack(spacing: 10) {
            rewardChip("sparkles", "+\(r.xp) XP", .purple)
            if r.timely { rewardChip("bolt.fill", tr("及时响应 +5", "On time +5"), .orange) }
            rewardChip("flame.fill", tr("连续 \(r.streak) 天", "\(r.streak)-day streak"), .red)
            if let level = r.leveledUpTo {
                rewardChip("arrow.up.circle.fill", tr("升到 Lv.\(level)", "Level \(level)!"), .green)
            }
        }
    }

    private func rewardChip(_ symbol: String, _ text: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol)
            .scaledFont(13, weight: .semibold)
            .foregroundColor(color)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private var levelBar: some View {
        let xp = achievements.log.xp
        let level = Achievements.level(forXP: xp)
        let floor = Achievements.threshold(level)
        let next = Achievements.threshold(level + 1)
        return VStack(spacing: 4) {
            HStack {
                Text("Lv.\(level) \(Achievements.levelTitle(level).text)").scaledFont(12, weight: .semibold)
                Spacer()
                Text("\(xp - floor) / \(next - floor) XP").scaledFont(11).monospacedDigit().foregroundColor(.secondary)
            }
            ProgressView(value: Double(xp - floor), total: Double(max(1, next - floor)))
                .tint(.purple)
        }
        .frame(maxWidth: 380)
    }
}
