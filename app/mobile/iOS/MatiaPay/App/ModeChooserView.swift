import SwiftUI

// s01 Choose mode: the popup a shake opens over whatever screen is on (product decision 0010).

extension AppMode {
    var title: String {
        switch self {
        case .customer: "Pay with my face"
        case .merchant: "Take payments"
        }
    }

    var subtitle: String {
        switch self {
        case .customer: "Your card and payments"
        case .merchant: "Charge customers at the till"
        }
    }

    var icon: Image {
        switch self {
        case .customer: .faceScan
        case .merchant: .storefront
        }
    }
}

extension View {
    func modeChooser(isPresented: Binding<Bool>, mode: Binding<AppMode>) -> some View {
        popup(isPresented: isPresented) {
            IconCircle(icon: .shakePhone)
            VStack(spacing: 6) {
                Text("Choose a mode")
                    .appText(.title2, .ink)
                    .accessibilityIdentifier("s01.title")
                Text("Shake your phone any time to switch.")
                    .appText(.subhead, .inkSecondary)
            }
            .multilineTextAlignment(.center)
            ForEach(AppMode.allCases, id: \.self) { option in
                ModeOption(mode: option, isSelected: option == mode.wrappedValue) {
                    mode.wrappedValue = option
                    isPresented.wrappedValue = false
                }
            }
            Button("Cancel") { isPresented.wrappedValue = false }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("s01.cancel")
        }
    }
}

/// One of the two modes: the current one is ticked and outlined.
private struct ModeOption: View {
    let mode: AppMode
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        Button(action: choose) {
            HStack(spacing: 12) {
                IconTile(mode.icon, size: .medium)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title).appText(.headline, .ink)
                    Text(mode.subtitle).appText(.footnote, .inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                (isSelected ? Image.radioOn : Image.radioOff)
                    .iconBox(24)
                    .foregroundStyle(isSelected ? Color.accent : Color.inkSecondary)
            }
            .padding(14)
            .background(isSelected ? Color.surface : Color.appBackground, in: shape)
            .overlay { shape.strokeBorder(isSelected ? Color.accent : .clear, lineWidth: 2) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("s01.option.\(mode.rawValue)")
    }
}

#if DEBUG
#Preview {
    @Previewable @State var mode = AppMode.merchant
    Color.appBackground
        .modeChooser(isPresented: .constant(true), mode: $mode)
}
#endif
