import SwiftUI

enum Ink {
    static let background = Color(red: 20/255, green: 21/255, blue: 19/255)
    static let surface = Color(red: 32/255, green: 33/255, blue: 30/255)
    static let border = Color(red: 55/255, green: 58/255, blue: 51/255)
    static let text = Color(red: 245/255, green: 244/255, blue: 239/255)
    static let muted = Color(red: 176/255, green: 179/255, blue: 169/255)
    static let accent = Color(red: 207/255, green: 245/255, blue: 105/255)
    static let warning = Color(red: 255/255, green: 202/255, blue: 106/255)
}

struct Panel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: 19))
    }
}

struct Screen<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) { content }
                .frame(maxWidth: 540)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Ink.background.ignoresSafeArea())
        .foregroundStyle(Ink.text)
    }
}

struct ActionButton: ButtonStyle {
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(prominent ? Ink.background : Ink.text)
            .background(prominent ? Ink.accent : Ink.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(prominent ? Color.clear : Ink.border) }
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct ChoiceRow: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack(alignment: .center, spacing: 13) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Ink.accent)
                .frame(width: 32, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Ink.text)
                if !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(Ink.muted) }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct WeekPicker: View {
    @Binding var days: Set<Weekday>

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Weekday.allCases) { day in
                Button {
                    if days.contains(day) { days.remove(day) } else { days.insert(day) }
                } label: {
                    Text(day.symbol)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(days.contains(day) ? Ink.background : Ink.text)
                        .background(days.contains(day) ? Ink.accent : Ink.surface, in: RoundedRectangle(cornerRadius: 10))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.border.opacity(0.75)) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.label)
                .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
            }
        }
    }
}

struct EmptyMessage: View {
    let title: String
    let message: String
    let icon: String

    var body: some View {
        Panel {
            Label(title, systemImage: icon).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(Ink.muted)
        }
    }
}
