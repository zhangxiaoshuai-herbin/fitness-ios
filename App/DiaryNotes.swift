import SwiftUI

/// The home shelf only contains bundled examples. Personal posts stay behind
/// an explicit navigation action, including immediately after saving a photo.
struct DiaryNotes: View {
    let openCommunity: () -> Void
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 156

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("训练手记")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                    .overlay(alignment: .bottom) {
                        DiaryUnderline()
                            .stroke(Ink.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .frame(height: 6).offset(y: 6)
                            .accessibilityHidden(true)
                    }
                Text("示例").font(.caption).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
                Button(action: openCommunity) {
                    HStack(spacing: 4) {
                        Text("去社区")
                        Image(systemName: "arrow.up.right").font(.caption)
                    }
                    .font(.subheadline).foregroundStyle(Ink.muted)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today.community")
            }

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 13) {
                    ForEach(DiaryExample.all) { entry in
                        NavigationLink {
                            DiaryNoteDetail(entry: entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                entry.cover
                                Text(entry.topic).font(.caption.weight(.medium)).foregroundStyle(entry.tint)
                                Text(entry.title).font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(width: min(222, max(142, tileWidth)), alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("示例手记，\(entry.topic)，\(entry.title)")
                        .accessibilityIdentifier("today.\(entry.id)")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            DiaryNoteActions()
        }
    }
}

private struct DiaryNoteActions: View {
    @State private var composing = false

    var body: some View {
        HStack(spacing: 16) {
            Button { composing = true } label: {
                Label("写手记", systemImage: "square.and.pencil")
                    .foregroundStyle(Ink.accent).frame(minHeight: 44)
            }
            .accessibilityIdentifier("today.writeNote")
            Spacer(minLength: 0)
            NavigationLink {
                CommunityView(showLocal: true)
            } label: {
                Label("本机手记", systemImage: "book.closed")
                    .foregroundStyle(Ink.muted).frame(minHeight: 44)
            }
            .accessibilityIdentifier("today.localNotes")
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .sheet(isPresented: $composing) { NavigationStack { PostEditor() } }
    }
}

private struct DiaryNoteDetail: View {
    let entry: DiaryExample

    var body: some View {
        Screen {
            entry.cover
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.topic).font(.subheadline).foregroundStyle(entry.tint)
                Text(entry.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(entry.text).lineSpacing(6).textSelection(.enabled)
            }
            if let url = URL(string: "https://www.pexels.com/photo/\(entry.photoID)/") {
                Link(destination: url) {
                    Label("摄影 · \(entry.credit)  /  Pexels", systemImage: "arrow.up.right")
                        .font(.footnote).foregroundStyle(Ink.muted).frame(minHeight: 44)
                }
            }
            Divider()
            DiaryNoteActions()
        }
        .navigationTitle("示例手记")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DiaryUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var line = Path()
        line.move(to: CGPoint(x: 1, y: 4))
        line.addQuadCurve(to: CGPoint(x: rect.width - 2, y: 2),
                          control: CGPoint(x: rect.width * 0.47, y: -1))
        line.move(to: CGPoint(x: rect.width * 0.28, y: 5))
        line.addQuadCurve(to: CGPoint(x: rect.width * 0.82, y: 4),
                          control: CGPoint(x: rect.width * 0.65, y: 3))
        return line
    }
}

private struct DiaryExample: Identifiable {
    let id: String
    let topic: String
    let title: String
    let text: String
    let alt: String
    let credit: String
    let photoID: Int
    let tint: Color

    @MainActor var cover: some View {
        Color.clear.aspectRatio(1.34, contentMode: .fit)
            .overlay { DiaryPhoto(name: id) }
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(alt)
    }

    static let all = [
        DiaryExample(id: "note-gym", topic: "动作笔记", title: "鞋尖终于没出画",
                     text: "上次看回放，杠铃倒是拍全了，脚只剩一半。今天把手机往后挪了半块地砖，先空手走了一遍，蹲下去也看得见鞋尖了。",
                     alt: "杠铃前的训练鞋和双手", credit: "Victor Freitas", photoID: 685531,
                     tint: Color(red: 0.66, green: 0.81, blue: 0.89)),
        DiaryExample(id: "note-food", topic: "饮食记录", title: "下班晚，还是想吃口热的",
                     text: "今天没备餐。楼下打包了一盒炒饭，开盖还有热气。练完慢慢吃，这顿就很舒服。",
                     alt: "摆在黄色桌面上的蔬菜炒饭", credit: "Usman Yousaf", photoID: 5720819,
                     tint: Color(red: 1, green: 0.67, blue: 0.55)),
        DiaryExample(id: "note-log", topic: "训练日常", title: "有人帮忙看着，最后一组踏实多了",
                     text: "和搭子约好，今天互相看最后一组。组间才发现，我俩每次都在问同一句：刚才是第七个还是第八个？",
                     alt: "一位训练搭子在卧推凳旁协助看护", credit: "Ketut Subiyanto", photoID: 4853666,
                     tint: Color(red: 0.88, green: 0.82, blue: 0.65)),
        DiaryExample(id: "note-track", topic: "训练日常", title: "休息日也去了操场",
                     text: "没开计时，也没数圈。沿着跑道外圈慢慢走，路灯亮的时候刚好回家。",
                     alt: "夕红色塑胶跑道上弯曲的白线", credit: "Giuseppe Cognata", photoID: 13637797,
                     tint: Color(red: 0.88, green: 0.82, blue: 0.65))
    ]
}
