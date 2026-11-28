import SwiftUI

/// The consent switch of c02: the system switch in the accent colour with a headline title.
/// `Toggle("Face data", isOn: $faceData).toggleStyle(.consent)`: the title is also the VoiceOver label.
struct ConsentToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) {
            configuration.label.appText(.headline, .ink)
        }
        .toggleStyle(.switch)
        .tint(Color.accent)
    }
}

extension ToggleStyle where Self == ConsentToggleStyle {
    static var consent: ConsentToggleStyle { ConsentToggleStyle() }
}
