import SwiftUI
import StoreKit

struct ProView: View {
    var context: ProContext = .plan
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedID = SubscriptionStore.annualID
    @State private var redeemingCode = false
    @State private var managingSubscriptions = false

    private var store: SubscriptionStore { model.subscriptions }
    private var selectedProduct: Product? {
        choices.first { $0.id == selectedID }
            ?? choices.first { $0.id == SubscriptionStore.annualID }
            ?? choices.first
    }
    private var choices: [Product] {
        let ids = store.hasPro && store.complimentaryExpiresAt == nil
            ? [SubscriptionStore.lifetimeID]
            : [SubscriptionStore.annualID, SubscriptionStore.lifetimeID, SubscriptionStore.monthlyID]
        return ids.compactMap { id in store.products.first { $0.id == id } }
    }
    private static let privacyURL = URL(string: "https://pulshealth.com/privacy/")!
    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        content
            .navigationTitle(store.hasPro ? "Your plan" : "PulsHealth Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .offerCodeRedemption(isPresented: $redeemingCode) { _ in
                // Completion is not proof of access: only verified StoreKit data
                // and the transaction listener can grant Pro.
                Task { await store.refreshEntitlements() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await store.refreshEntitlements() } }
            }
            .task(id: store.isLoaded && store.plan?.isLifetime != true) {
                if store.isLoaded && store.plan?.isLifetime != true {
                    await store.loadProducts()
                }
            }
            .task {
                await store.refreshEntitlements()
            }
    }

    @ViewBuilder private var content: some View {
        if store.isLoaded && !store.hasPro {
            paywall
        } else {
            List {
                if !store.isLoaded {
                    Section { ProgressView("Checking your plan") }
                } else {
                    activePlan
                    if store.plan?.isLifetime != true { purchaseOptions }
                }
                if let message = store.message {
                    Section { Text(message).accessibilityIdentifier("pro.purchaseMessage") }
                }
                accountActions
                Section {
                    Link("Privacy Policy", destination: Self.privacyURL)
                    Link("Terms of Use", destination: Self.termsURL)
                } footer: {
                    Text("Pro includes all current and future PulsHealth app features. PulsHealth server, hosting and other services are separate. Apple Health permissions determine what data you can read.")
                }
            }
        }
    }

    // MARK: - Paywall (not yet Pro)

    /// The roomiest layout that shows every plan with Continue pinned below
    /// them. When none fits, the page scrolls and Continue scrolls with it, so
    /// the bar never covers a plan.
    private var paywall: some View {
        ViewThatFits(in: .vertical) {
            if !dynamicTypeSize.isAccessibilitySize {
                pinnedPaywall { stackedPage(showsLogo: true) }
                if horizontalSizeClass == .regular {
                    pinnedPaywall { sideBySidePage(showsLogo: true) }
                } else {
                    pinnedPaywall { stackedPage(showsLogo: false) }
                }
            }
            ScrollView {
                VStack(spacing: 22) {
                    if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
                        sideBySidePage(showsLogo: false)
                    } else {
                        stackedPage(showsLogo: dynamicTypeSize.isAccessibilitySize)
                    }
                    purchaseBar.frame(maxWidth: 520)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private func pinnedPaywall(@ViewBuilder page: () -> some View) -> some View {
        VStack(spacing: 0) {
            page()
            Spacer(minLength: 12)
            purchaseBar.frame(maxWidth: 520)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }

    private func stackedPage(showsLogo: Bool) -> some View {
        VStack(spacing: 22) {
            hero(showsLogo: showsLogo)
            benefits
            planPicker
            purchaseMessage
        }
        .frame(maxWidth: 480)
    }

    private func sideBySidePage(showsLogo: Bool) -> some View {
        VStack(spacing: 22) {
            hero(showsLogo: showsLogo)
            HStack(alignment: .top, spacing: 28) {
                benefits
                planPicker
            }
            purchaseMessage
        }
        .frame(maxWidth: 760)
    }

    @ViewBuilder private var purchaseMessage: some View {
        if let message = store.message {
            Text(message)
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pro.purchaseMessage")
        }
    }

    private func hero(showsLogo: Bool) -> some View {
        VStack(spacing: 10) {
            if showsLogo {
                // The app's own mark, as on the first-run Welcome page.
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            Text(context.title)
                .font(.title.weight(.heavy))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(context.explanation)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 14) {
            paywallBenefit(String(localized: "Every year, not just 30 days"), detail: String(localized: "Export and sync your full history"), symbol: "clock.arrow.circlepath")
            paywallBenefit(String(localized: "Sync every data type"), detail: String(localized: "Free syncs 5. Pro syncs them all.", comment: "5 types of data; Free and Pro are the plans"), symbol: "arrow.triangle.2.circlepath")
            paywallBenefit(String(localized: "Every future app feature"), detail: String(localized: "Hosting is sold separately"), symbol: "sparkles")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func paywallBenefit(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var planPicker: some View {
        VStack(spacing: 8) {
            ForEach(choices) { product in planCard(product) }
            if choices.isEmpty {
                if store.isBusy {
                    ProgressView("Contacting the App Store")
                } else {
                    Text("Pro purchases are currently unavailable. You can keep using Free.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { Task { await store.loadProducts() } }
                }
            }
        }
    }

    private func planCard(_ product: Product) -> some View {
        let selected = selectedProduct?.id == product.id
        let savings = isAnnual(product) ? annualSavingsPercent(product) : nil
        let nameLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        let name = nameLayout {
            Text(planName(product)).font(.headline)
            if let savings {
                Text("Save \(savings.shown(.percent))", comment: "Badge on the yearly plan, short. %@ is a percentage: Save 40%")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.accentColor, in: Capsule())
            }
        }
        let price = Text(product.displayPrice).font(.headline)
        return Button { selectedID = product.id } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? Color.accentColor : Color(.tertiaryLabel))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    name
                    Text(planDetail(product)).font(.subheadline).foregroundStyle(.secondary)
                    if dynamicTypeSize.isAccessibilitySize { price }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if !dynamicTypeSize.isAccessibilitySize { price }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(store.isBusy)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(isLifetime(product) ? "pro.lifetime" : (isAnnual(product) ? "pro.annual" : "pro.monthly"))
    }

    private var purchaseBar: some View {
        VStack(spacing: 10) {
            if let selected = selectedProduct {
                Button {
                    Task { await store.purchase(selected) }
                } label: {
                    Group {
                        if store.isBusy { ProgressView().tint(.white) } else { Text("Continue") }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .filledButtonStyle()
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .controlSize(.large)
                .disabled(store.isBusy)
                .accessibilityIdentifier(isLifetime(selected) ? "pro.buyLifetime" : "pro.subscribe")
                // Room for the longest terms, so choosing a plan never changes
                // the bar's height and with it the layout under the finger.
                ZStack(alignment: .top) {
                    ForEach(choices) { product in
                        Text(purchaseTerms(product)).hidden().accessibilityHidden(true)
                    }
                    Text(purchaseTerms(selected))
                }
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legalLinks }
                VStack(spacing: 8) { legalLinks }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .tint(.secondary)
            .padding(.bottom, 4)
        }
    }

    private func purchaseTerms(_ product: Product) -> String {
        let price = product.displayPrice
        if isLifetime(product) {
            return String(localized: "\(price) once. No subscription.", comment: "%@ is a price")
        }
        return isAnnual(product)
            ? String(localized: "\(price)/year, renews automatically. Cancel anytime in the App Store.", comment: "%@ is a price")
            : String(localized: "\(price)/month, renews automatically. Cancel anytime in the App Store.", comment: "%@ is a price")
    }

    @ViewBuilder private var legalLinks: some View {
        Button("Restore") { Task { await store.restore() } }.disabled(store.isBusy)
        Button("Redeem Code") { redeemingCode = true }.disabled(store.isBusy)
        Link("Terms", destination: Self.termsURL)
        Link("Privacy", destination: Self.privacyURL)
    }

    private func planDetail(_ product: Product) -> String {
        if isLifetime(product) { return String(localized: "Pay once, yours forever") }
        if isAnnual(product) { return String(localized: "\((product.price / 12).formatted(product.priceFormatStyle))/month, billed yearly", comment: "%@ is a price") }
        return String(localized: "Cancel anytime")
    }

    /// Yearly against twelve months of Monthly, from live StoreKit prices.
    private func annualSavingsPercent(_ annual: Product) -> Int? {
        guard let monthly = store.products.first(where: { $0.id == SubscriptionStore.monthlyID }),
              monthly.price > 0 else { return nil }
        let full = monthly.price * 12
        let percent = NSDecimalNumber(decimal: (full - annual.price) / full * 100).doubleValue
        return percent >= 5 ? Int(percent.rounded(.down)) : nil
    }

    // MARK: - Your plan (Pro)

    @ViewBuilder private var purchaseOptions: some View {
        Section {
            ForEach(choices) { product in
                Button { selectedID = product.id } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: selectedProduct?.id == product.id ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selectedProduct?.id == product.id ? Color.accentColor : .secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(planName(product)).font(.headline)
                            Text(isLifetime(product) ? "Pay once, yours for life" : (isAnnual(product) ? "Billed once a year" : "Billed each month"))
                                .font(.caption).foregroundStyle(.secondary)
                            if dynamicTypeSize.isAccessibilitySize {
                                Text(product.displayPrice).font(.headline)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if !dynamicTypeSize.isAccessibilitySize {
                            Text(product.displayPrice).font(.headline)
                                .foregroundStyle(.primary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .disabled(store.isBusy)
                .accessibilityAddTraits(selectedProduct?.id == product.id ? [.isSelected] : [])
                .accessibilityIdentifier(isLifetime(product) ? "pro.lifetime" : (isAnnual(product) ? "pro.annual" : "pro.monthly"))
            }
            if store.isBusy { ProgressView("Contacting the App Store") }
            if choices.isEmpty && !store.isBusy {
                Text("Pro purchases are currently unavailable. You can keep using Free.")
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await store.loadProducts() } }
            }
        } header: {
            Text("Choose billing")
        } footer: {
            Text("Every option includes all current and future app features. Server, hosting and other services are separate.")
            if store.complimentaryExpiresAt != nil {
                Text("Optional. Your gift continues without a purchase. Buying starts paid access immediately; the gift does not delay subscription billing.")
            }
        }

        if let selected = selectedProduct {
            Section {
                Button {
                    Task { await store.purchase(selected) }
                } label: {
                    Text(isLifetime(selected) ? "Buy Lifetime for \(selected.displayPrice)"
                        : (isAnnual(selected) ? "Subscribe for \(selected.displayPrice) per year"
                            : "Subscribe for \(selected.displayPrice) per month"))
                        .frame(maxWidth: .infinity)
                }
                .filledButtonStyle()
                .controlSize(.large)
                .disabled(store.isBusy)
                .accessibilityIdentifier(isLifetime(selected) ? "pro.buyLifetime" : "pro.subscribe")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            } footer: {
                if isLifetime(selected) {
                    Text("Charged once to your Apple Account. No renewal. Lifetime unlocks all current and future PulsHealth app features; PulsHealth server, hosting and other services are excluded.")
                    if store.hasPro && store.complimentaryExpiresAt == nil {
                        Text("Buying Lifetime does not cancel an existing subscription. Manage it in your Apple Account to stop renewal.")
                    }
                } else {
                    // The price stays as the App Store writes it.
                    let price = "\u{FFFC}"
                    Text(isAnnual(selected)
                        ? String(localized: "Charged to your Apple Account. Renews at \(price) per year unless canceled at least 24 hours before the period ends. Manage or cancel in the App Store.").withLocalDigits.replacingOccurrences(of: price, with: selected.displayPrice)
                        : String(localized: "Charged to your Apple Account. Renews at \(price) per month unless canceled at least 24 hours before the period ends. Manage or cancel in the App Store.").withLocalDigits.replacingOccurrences(of: price, with: selected.displayPrice))
                }
            }
        }
    }

    @ViewBuilder private var activePlan: some View {
        Section {
            Label("PulsHealth Pro", systemImage: "checkmark.seal.fill")
                .font(.title2.bold())
                .foregroundStyle(Color.accentColor)
            Text(store.complimentaryExpiresAt != nil ? String(localized: "Complimentary Pro", comment: "Pro, given for free") : (store.plan?.status ?? String(localized: "Pro is active")))
            if let end = store.complimentaryExpiresAt {
                Text(String(localized: "Thanks for being an early PulsHealth user. Pro is free for you for 30 days. No subscription needed."))
                LabeledContent("Access ends", value: end.shown(date: .abbreviated, time: .omitted))
                Text("Your gift ends automatically and returns to Free. There is no automatic charge.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let plan = store.plan {
                LabeledContent("Plan", value: plan.name)
                if let date = plan.date {
                    LabeledContent(plan.dateLabel, value: date.shown(date: .abbreviated, time: .omitted))
                }
                Text(plan.explanation).font(.footnote).foregroundStyle(.secondary)
            } else if store.complimentaryExpiresAt == nil {
                Text("Pro access is verified. Check your Apple Account for renewal details.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        Section("Ready to use") {
            benefit(String(localized: "All permitted history"), detail: String(localized: "Export and sync older data."), symbol: "clock.arrow.circlepath")
            benefit(String(localized: "Unlimited automatic-sync types"), detail: String(localized: "Your full selection is available."), symbol: "arrow.triangle.2.circlepath")
        }
        if let title = context.returnTitle {
            Section {
                Button(title) { dismiss() }
                Text("Your selection is kept. Review it before exporting, sending or applying sync settings.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var accountActions: some View {
        Section {
            if store.hasPro && store.complimentaryExpiresAt == nil {
                if ProcessInfo.processInfo.isiOSAppOnMac {
                    Link("Manage Apple Subscriptions", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
                } else {
                    Button("Manage Apple Subscriptions") { managingSubscriptions = true }
                        .manageSubscriptionsSheet(isPresented: $managingSubscriptions)
                        .onChange(of: managingSubscriptions) { _, presented in
                            if !presented { Task { await store.refreshEntitlements() } }
                        }
                }
            }
            Button("Redeem Code") { redeemingCode = true }.disabled(store.isBusy)
            Button("Restore Purchases") { Task { await store.restore() } }.disabled(store.isBusy)
        }
    }

    private func isLifetime(_ product: Product) -> Bool { product.id == SubscriptionStore.lifetimeID }
    private func planName(_ product: Product) -> String {
        isLifetime(product) ? String(localized: "Lifetime", comment: "Name of the plan that is paid once")
            : (isAnnual(product) ? String(localized: LocalizedStringResource("plan.yearly", defaultValue: "Yearly", comment: "Name of the plan paid by the year"))
                : String(localized: LocalizedStringResource("plan.monthly", defaultValue: "Monthly", comment: "Name of the plan paid by the month")))
    }
    private func isAnnual(_ product: Product) -> Bool { product.id == SubscriptionStore.annualID }

    private func benefit(_ title: String, detail: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.accentColor)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// For a sheet that shows, or can push, `ProView`. iOS 18 gives iPad sheets
    /// a short form size, where the pinned Continue bar covers two of the three
    /// plans. Page size is what iOS 17 already used, and changes nothing on iPhone.
    @ViewBuilder func paywallSheetSize() -> some View {
        if #available(iOS 18.0, *) { presentationSizing(.page) } else { self }
    }
}
