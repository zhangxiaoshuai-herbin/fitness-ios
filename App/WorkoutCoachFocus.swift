import SwiftUI

/// A clip is one piece of evidence, never a promise that a set was logged.
/// Rebuild from current results so edits, interruptions and re-analysis apply.
struct WorkoutCoachFocus {
    struct Moment: Identifiable {
        let clip: TrainingClip
        let number: Int
        let cue: RepCoaching
        let issue: SideViewCue.Issue
        var id: UUID { clip.id }
        var label: String { "第 \(number) 段 · 第 \(cue.index + 1) 次" }

        init?(_ item: WorkoutVideoReport.Item, in workout: UUID) {
            guard item.clip.workoutID == workout, item.number > 0,
                  item.clip.analysisFailure == nil, item.clip.pendingAnalysis == nil,
                  let issue = item.currentReview?.sideViewCue?.issue,
                  let cue = RepCoaching(item: item) else { return nil }
            self.clip = item.clip
            self.number = item.number
            self.issue = issue
            self.cue = cue
        }
    }

    let latest: Moment
    let first: Moment?
    let count: Int

    init?(report: WorkoutVideoReport, workout: UUID) {
        let items = report.items.filter { $0.clip.workoutID == workout }
        guard items.count > 1, Set(items.map(\.id)).count == items.count,
              Set(items.map(\.number)).count == items.count else { return nil }
        let evidence = items.compactMap { Moment($0, in: workout) }
        let groups = Dictionary(grouping: evidence, by: { $0.clip.station })
        var best: (last: Moment, first: Moment?, count: Int)?
        for group in groups.values {
            // Never recommend lowering the hips based on earlier clips when
            // the latest clear push-up observation found the opposite.
            guard let last = group.max(by: { $0.number < $1.number }) else { continue }
            let matching = group.filter { $0.issue == last.issue }
            if let best, best.count > matching.count ||
                (best.count == matching.count && best.last.number > last.number) { continue }
            let first = matching.count > 1 ? matching.min(by: { $0.number < $1.number }) : nil
            best = (last, first, matching.count)
        }
        guard let best else { return nil }
        latest = best.last
        first = best.first
        count = best.count
    }

    func shows(_ clip: UUID) -> Bool {
        latest.id == clip || first?.id == clip
    }
}

struct WorkoutFocusView: View {
    let focus: WorkoutCoachFocus
    let play: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    title.fixedSize()
                    Spacer(minLength: 0)
                    frequency.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) { title; frequency }
            }
            Text(focus.latest.issue.finding)
                .font(.headline).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("focus.finding")
            Text("下次试试　" + focus.latest.cue.next)
                .font(.subheadline).foregroundStyle(Ink.muted).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if let first = focus.first {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { jump(first); jump(focus.latest) }
                    VStack(alignment: .leading, spacing: 2) { jump(first); jump(focus.latest) }
                }
            } else {
                jump(focus.latest)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: 19))
    }

    private var title: some View {
        Text("先看这处 · " + focus.latest.cue.exercise)
            .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
            .accessibilityIdentifier("focus.exercise")
    }

    @ViewBuilder private var frequency: some View {
        if focus.count > 1 {
            Text("\(focus.count) 段有相同提示")
                .font(.footnote).foregroundStyle(Ink.muted)
                .accessibilityIdentifier("focus.frequency")
        }
    }

    private func jump(_ moment: WorkoutCoachFocus.Moment) -> some View {
        Button { play(moment.id) } label: {
            Label(moment.label, systemImage: "play.circle.fill")
                .font(.subheadline.weight(.medium)).fixedSize()
                .frame(minHeight: 44)
                .padding(.horizontal, 8)
                .background(Ink.accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain).foregroundStyle(Ink.accent)
        .accessibilityHint("回看" + moment.cue.exercise + "的提示位置")
        .accessibilityIdentifier("focus.jump.\(moment.number)")
    }
}
