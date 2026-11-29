import SwiftUI

/// Every design-system component once, in every state. Used by previews and UI tests.
/// Each section is the accessibility container "ds.section.<name>"; controls carry "ds.<component>[.<state>]".
struct DesignSystemGallery: View {
    private struct SheetDemo: Identifiable { let id = 0 }

    private enum DemoTab: FloatingTabItem {
        case charge, transactions

        var title: String { self == .charge ? "Charge" : "Transactions" }
        var icon: Image { self == .charge ? .faceScan : .list }
    }

    @State private var tab = DemoTab.charge
    @State private var consentOn = true
    @State private var consentOff = false
    @State private var showsPopup = false
    @State private var sheet: SheetDemo?
    @State private var showsMenu = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppLayout.sectionGap) {
                colours
                textStyles
                buttons
                glassControls
                cameraControls
                cards
                indicators
                overlays
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.vertical, AppLayout.margin)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) {
            FloatingTabBar(selection: $tab)
                .accessibilityIdentifier("ds.tabBar")
        }
        .popup(isPresented: $showsPopup) {
            IconCircle(icon: .shakePhone)
            Text("Choose a mode").appText(.title2, .ink)
            Text("Shake your phone any time to switch.").appText(.subhead, .inkSecondary)
            Button("Cancel") { showsPopup = false }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("ds.popup.cancel")
        }
        .bottomSheet(item: $sheet) { _ in
            Text("€42.00").appText(.amountSheet, .ink)
            Text("Is this you paying now?").appText(.title3, .ink)
            Button("Confirm payment") { sheet = nil }
                .buttonStyle(.primary)
                .accessibilityIdentifier("ds.bottomSheet.confirm")
        }
        .menuCard(isPresented: $showsMenu) {
            MenuCardItem("Remove card", icon: .creditCard) {}
                .accessibilityIdentifier("ds.menuCard.item")
            MenuCardItem("Delete my face data", icon: .trash, role: .destructive) {}
                .accessibilityIdentifier("ds.menuCard.item.destructive")
        }
    }

    private var colours: some View {
        section("Colours", id: "colours") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .top)], alignment: .leading, spacing: 8) {
                ForEach(Self.colourTokens, id: \.name) { token in
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(token.color)
                            .stroke(Color.divider, lineWidth: 1)
                            .frame(height: 32)
                        Text(token.name).appText(.footnote, .inkSecondary)
                    }
                }
            }
        }
    }

    private var textStyles: some View {
        section("Text", id: "text") {
            ForEach(Self.textStyles, id: \.name) { style in
                Text(style.name)
                    .appText(style.text, .ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
    }

    private var buttons: some View {
        section("Buttons", id: "buttons") {
            Button("Get started") {}
                .buttonStyle(.primary)
                .accessibilityIdentifier("ds.primaryButton")
            Button {} label: {
                Label { Text("Charge €12.50") } icon: { Image.faceScan }
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("ds.primaryButton.icon")
            Button("Try again") {}
                .buttonStyle(.primary(.large))
                .accessibilityIdentifier("ds.primaryButton.large")
            Button("Continue") {}
                .buttonStyle(.primary)
                .disabled(true)
                .accessibilityIdentifier("ds.primaryButton.disabled")
            Button("Add card") {}
                .buttonStyle(.primary(isLoading: true))
                .accessibilityIdentifier("ds.primaryButton.loading")
            GlassEffectContainer(spacing: AppLayout.buttonGap) {
                VStack(spacing: AppLayout.buttonGap) {
                    Button("View receipt") {}
                        .buttonStyle(.secondary)
                        .accessibilityIdentifier("ds.secondaryButton")
                    Button("Refund", systemImage: "arrow.uturn.backward") {}
                        .buttonStyle(.secondary(.destructive))
                        .accessibilityIdentifier("ds.secondaryButton.destructive")
                    Button("Pay another way") {}
                        .buttonStyle(.secondary(.accent, size: .large))
                        .accessibilityIdentifier("ds.secondaryButton.large")
                }
            }
            HStack(spacing: 16) {
                Button("Cancel") {}
                    .buttonStyle(.textLink)
                    .accessibilityIdentifier("ds.textLink")
                Button("Delete") {}
                    .buttonStyle(.textLink(.destructive))
                    .accessibilityIdentifier("ds.textLink.destructive")
                Button("Learn more") {}
                    .buttonStyle(.textLink(.footnote))
                    .accessibilityIdentifier("ds.textLink.footnote")
            }
        }
    }

    private var glassControls: some View {
        section("Glass", id: "glass") {
            GlassEffectContainer(spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Button("Back", systemImage: "chevron.left") {}
                            .buttonStyle(.glassCircle)
                            .accessibilityIdentifier("ds.glassCircle")
                        GlassPill("Café Lemon", icon: .storefront)
                            .accessibilityIdentifier("ds.glassPill.icon")
                    }
                    GlassPill {
                        Text("Today").appText(.pillValue, .inkSecondary)
                        Text("€346.20").appText(.pillValue)
                    }
                    .accessibilityIdentifier("ds.glassPill")
                    HStack(spacing: 22) {
                        Button("1") {}
                            .buttonStyle(.keypadKey)
                            .accessibilityIdentifier("ds.keypadKey")
                        Button(".") {}
                            .buttonStyle(.keypadKeyPlain)
                            .accessibilityIdentifier("ds.keypadKey.plain")
                        Button("Delete", systemImage: "delete.left") {}
                            .buttonStyle(.keypadKeyPlain)
                            .accessibilityIdentifier("ds.keypadKey.backspace")
                    }
                }
            }
        }
    }

    private var cameraControls: some View {
        section("Camera", id: "camera") {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button("Close", systemImage: "xmark") {}
                        .buttonStyle(.glassCircle(.dark))
                        .accessibilityIdentifier("ds.glassCircle.dark")
                    GlassPill("Scan your ID", glass: .dark)
                        .accessibilityIdentifier("ds.glassPill.dark")
                    Spinner(size: 34, lineWidth: 4, tint: .white, track: .ringTrackOnDark)
                }
                HStack(spacing: 16) {
                    ProgressRing(progress: 0.4)
                        .frame(width: 132, height: 132)
                        .overlay {
                            Image.gestureVictory.iconBox(64)
                                .foregroundStyle(Color.white)
                                .frame(width: 108, height: 108)
                                .appGlass(.clear, in: .circle)
                        }
                        .accessibilityLabel("Time left")
                        .accessibilityIdentifier("ds.progressRing")
                    ForEach([Image.gestureThumbUp, .gestureOpenPalm, .gesturePointingUp].indices, id: \.self) { index in
                        [Image.gestureThumbUp, .gestureOpenPalm, .gesturePointingUp][index]
                            .iconBox(40)
                            .foregroundStyle(Color.white)
                    }
                }
                ProgressTicks(progress: 0.5)
                    .frame(width: 159, height: 199)
                    .accessibilityLabel("Selfie check")
                    .accessibilityIdentifier("ds.progressTicks")
                Button("Enter details manually") {}
                    .buttonStyle(.secondary(.onDark))
                    .accessibilityIdentifier("ds.secondaryButton.onDark")
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Color.cameraBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var cards: some View {
        section("Cards", id: "cards") {
            Card {
                HStack(spacing: 14) {
                    IconTile(.faceScan)
                    Toggle("Face data", isOn: $consentOn)
                        .toggleStyle(.consent)
                        .accessibilityIdentifier("ds.consentToggle.on")
                }
                HStack(spacing: 14) {
                    IconTile(.photo)
                    Toggle("Enrolment photo", isOn: $consentOff)
                        .toggleStyle(.consent)
                        .accessibilityIdentifier("ds.consentToggle.off")
                }
            }
            .accessibilityIdentifier("ds.card")
            SectionHeader("Today")
                .padding(.top, AppLayout.sectionGap - AppLayout.cardGap)
                .accessibilityIdentifier("ds.sectionHeader")
            ListCard(hasTiles: true) {
                IconTileRow(IconTile(.storefront), title: "Café Lemon", subtitle: "12:41 · face") {
                    Text("€42.00").appText(.headline, .ink)
                }
                .accessibilityIdentifier("ds.iconTileRow")
                IconTileRow(IconTile(.shieldCheck, tone: .success), title: "Live person", titleStyle: .body) {
                    Image.checkmark.iconBox(24).fontWeight(.semibold).foregroundStyle(Color.ink)
                }
                .accessibilityIdentifier("ds.iconTileRow.success")
                IconTileRow(IconTile(number: 1), title: "Look at the till's phone", titleStyle: .body)
                    .accessibilityIdentifier("ds.iconTileRow.number")
                IconTileRow(IconTile(.storefront, size: .medium), title: "Take payments", subtitle: "Charge customers at the till") {
                    Image.radioOn.iconBox(24).foregroundStyle(Color.accent)
                }
                .accessibilityIdentifier("ds.iconTileRow.medium")
            }
            .accessibilityIdentifier("ds.listCard")
            ListCard {
                ListRow {
                    Text("09:12").appText(.footnote, .inkSecondary)
                    Text("Anna K.").appText(.bodyEmphasis, .ink).frame(maxWidth: .infinity, alignment: .leading)
                    StatusChip("Paid", tone: .success).accessibilityIdentifier("ds.statusChip.success")
                    Text("€12.50").appText(.headline, .ink)
                }
                ListRow {
                    Text("09:05").appText(.footnote, .inkSecondary)
                    Text("—").appText(.bodyEmphasis, .inkSecondary).frame(maxWidth: .infinity, alignment: .leading)
                    StatusChip("Declined", tone: .error).accessibilityIdentifier("ds.statusChip.error")
                    Text("€8.30").appText(.headline, .inkSecondary)
                }
                ListRow {
                    Text("08:47").appText(.footnote, .inkSecondary)
                    Text("Maria P.").appText(.bodyEmphasis, .ink).frame(maxWidth: .infinity, alignment: .leading)
                    StatusChip("Refunded", tone: .neutral).accessibilityIdentifier("ds.statusChip.neutral")
                    Text("€24.90").appText(.headline, .ink)
                }
            }
            .accessibilityIdentifier("ds.listCard.plain")
        }
    }

    private var indicators: some View {
        section("Indicators", id: "indicators") {
            HStack(spacing: 20) {
                CheckmarkCircle()
                IconTile(.storefront, size: .large)
                IconCircle(icon: .turnPhone, diameter: 92, iconSize: 92)
                Spinner()
            }
        }
    }

    private var overlays: some View {
        section("Overlays", id: "overlays") {
            Button("Show popup") { showsPopup = true }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("ds.popup.open")
            Button("Show bottom sheet") { sheet = SheetDemo() }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("ds.bottomSheet.open")
            Button("Show menu") { showsMenu = true }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("ds.menuCard.open")
        }
    }

    private func section(_ title: String, id: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AppLayout.cardGap) {
            Text(title).appText(.title2, .ink)
            content()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ds.section.\(id)")
    }

    private static let colourTokens: [(name: String, color: Color)] = [
        ("accent", .accent), ("accentButton", .accentButton), ("accentText", .accentText),
        ("accentOnDark", .accentOnDark), ("accentTint", .accentTint), ("accentTrack", .accentTrack),
        ("appBackground", .appBackground), ("surface", .surface), ("cameraBackground", .cameraBackground),
        ("illustrationDark", .illustrationDark), ("ink", .ink), ("inkSecondary", .inkSecondary),
        ("onDarkSecondary", .onDarkSecondary), ("tabInactive", .tabInactive), ("disabledLabel", .disabledLabel),
        ("success", .success), ("successScreen", .successScreen), ("successText", .successText),
        ("successOnDark", .successOnDark), ("error", .error), ("errorText", .errorText),
        ("neutralChipText", .neutralChipText), ("divider", .divider), ("disabledFill", .disabledFill),
        ("ringTrackOnDark", .ringTrackOnDark), ("scrim", .scrim), ("cameraDimmer", .cameraDimmer),
    ]

    private static let textStyles: [(name: String, text: AppText)] = [
        ("amountKeypad", .amountKeypad), ("amountSheet", .amountSheet), ("amountDetail", .amountDetail),
        ("amountPaid", .amountPaid), ("amountCustomer", .amountCustomer), ("amountTotal", .amountTotal),
        ("largeTitle", .largeTitle), ("title1", .title1), ("statusTitle", .statusTitle), ("prompt", .prompt),
        ("promptSecondary", .promptSecondary), ("title2", .title2), ("title3", .title3),
        ("bodyLargeEmphasis", .bodyLargeEmphasis), ("bodyLarge", .bodyLarge), ("headline", .headline),
        ("bodyEmphasis", .bodyEmphasis), ("body", .body), ("subhead", .subhead),
        ("footnoteEmphasis", .footnoteEmphasis), ("footnoteLink", .footnoteLink), ("footnote", .footnote),
        ("buttonLarge", .buttonLarge), ("button", .button), ("link", .link), ("keypadDigit", .keypadDigit),
        ("pillTitle", .pillTitle), ("pillValue", .pillValue), ("sectionHeader", .sectionHeader), ("chip", .chip),
        ("tabLabel", .tabLabel),
    ]
}

#Preview {
    DesignSystemGallery()
}
