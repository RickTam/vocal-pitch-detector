import SwiftUI
import RevenueCat
import RevenueCatUI

@main
struct PitchDetectorApp: App {
    @AppStorage("appearancePreference") private var appearanceRaw = AppearancePreference.system.rawValue

    init() {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "RevenueCatAPIKey") as? String else { return }
        var enabled = key.hasPrefix("appl_")
        #if DEBUG
        enabled = enabled || key.hasPrefix("test_")
        #endif
        if enabled { Purchases.configure(withAPIKey: key) }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

enum PurchaseSource { case save, history, export }

@MainActor
final class LifetimeAccess: ObservableObject {
    var configured: Bool { Purchases.isConfigured }
    @Published private(set) var unlocked = false
    @Published var source: PurchaseSource?
    @Published var plan: Offering?
    @Published var message: String?
    @Published var busy = false
    private var pending: (() -> Void)?

    func refresh() async {
        guard Purchases.isConfigured, !busy,
              let info = try? await Purchases.shared.customerInfo(), !busy, plan == nil else { return }
        unlocked = info.entitlements["pro"]?.isActive == true
    }

    func request(_ origin: PurchaseSource, allowed: @escaping () -> Bool, action: @escaping () -> Void = {}) {
        guard allowed(), !busy, plan == nil else { return }
        if unlocked { action(); return }
        source = origin
        guard Purchases.isConfigured else {
            message = String(localized: "买断功能暂未开放。免费版可回放最近 3 条录音，更早的记录仍保存在本机。")
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let info = try await Purchases.shared.customerInfo()
                guard allowed() else { return }
                if info.entitlements["pro"]?.isActive == true {
                    unlocked = true
                    action()
                    return
                }
                let current = try await Purchases.shared.offerings().current
                guard allowed() else { return }
                guard let current, current.availablePackages.count == 1,
                      let lifetime = current.lifetime, lifetime.storeProduct.productType == .nonConsumable else {
                    message = String(localized: "暂无可用的买断方案，请稍后再试。")
                    return
                }
                pending = { if allowed() { action() } }
                plan = current
            } catch {
                if allowed() { message = String(localized: "暂时无法加载买断方案，请稍后重试。") }
            }
        }
    }

    func complete(_ info: CustomerInfo) {
        unlocked = info.entitlements["pro"]?.isActive == true
        plan = nil
        if !unlocked { message = String(localized: "未找到有效的买断权益，请核对商店账户。") }
    }

    func dismissed() {
        let action = pending
        pending = nil
        if unlocked { action?() }
    }

    func forcePresent(_ origin: PurchaseSource) async {
        guard Purchases.isConfigured,
              let current = try? await Purchases.shared.offerings().current else { return }
        source = origin
        plan = current
    }

    func restore() {
        guard Purchases.isConfigured, !busy else { return }
        source = .export
        busy = true
        Task {
            defer { busy = false }
            do {
                complete(try await Purchases.shared.restorePurchases())
                if unlocked { message = String(localized: "已恢复买断权益。") }
            } catch {
                message = String(localized: "恢复购买失败，请检查商店账户和网络后重试。")
            }
        }
    }
}

struct PurchasePresenter: ViewModifier {
    @ObservedObject var access: LifetimeAccess
    let source: PurchaseSource

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(
                get: { access.source == source ? access.plan : nil },
                set: { if access.source == source { access.plan = $0 } }
            ), onDismiss: access.dismissed) { plan in
                if let copy = LifetimeCopy.current, let package = plan.lifetime {
                    LocalLifetimeSheet(copy: copy, package: package, access: access)
                        .environment(\.layoutDirection, LifetimeCopy.language == "ur" ? .rightToLeft : .leftToRight)
                } else {
                    PaywallView(offering: plan, displayCloseButton: true)
                        .onPurchaseCompleted { info in access.complete(info) }
                        .onRestoreCompleted { info in access.complete(info) }
                }
            }
            .alert(String(localized: "一次买断"), isPresented: Binding(
                get: { access.source == source && access.message != nil && access.plan == nil },
                set: { if !$0 { access.message = nil } }
            )) { Button(String(localized: "知道了")) {} } message: { Text(access.message ?? "") }
    }
}

// Store localizations not available in the hosted paywall editor.
private struct LifetimeCopy: Decodable {
    let name, description, billing, buy, restore, terms, privacy, close, error: String

    static var language: String {
        Locale(identifier: Locale.preferredLanguages.first ?? "en").language.languageCode?.identifier ?? "en"
    }
    static let translations: [String: Self] = {
        guard let url = Bundle.main.url(forResource: "Lifetime", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: LifetimeCopy].self, from: data)) ?? [:]
    }()
    static var current: Self? { translations[language] }
}

private struct LocalLifetimeSheet: View {
    let copy: LifetimeCopy
    let package: RevenueCat.Package
    @ObservedObject var access: LifetimeAccess
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text(AppName.display).font(.headline)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title) }
                        .accessibilityLabel(copy.close)
                }
                Image(systemName: "waveform").font(.system(size: 58)).foregroundStyle(.cyan)
                Text(copy.name).font(.largeTitle.bold())
                Text(copy.description).font(.title3)
                if failed { Text(copy.error).foregroundStyle(.orange) }
                Button { submit(restore: false) } label: {
                    Text(copy.buy + " · " + package.localizedPriceString)
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent).foregroundStyle(.black)
                Text(copy.billing).font(.footnote)
                if working { ProgressView() }
                Button(copy.restore) { submit(restore: true) }
                HStack {
                    Link(copy.terms, destination: URL(string: "https://vocalpitchdetector.vocalfit.app/en/terms")!)
                    Spacer()
                    Link(copy.privacy, destination: URL(string: "https://vocalpitchdetector.vocalfit.app/en/privacy")!)
                }.font(.footnote)
            }.padding(24).disabled(working)
        }
        .background(Color(red: 0.043, green: 0.047, blue: 0.059))
        .environment(\.colorScheme, .dark).tint(.cyan)
        .interactiveDismissDisabled(working)
    }

    private func submit(restore: Bool) {
        guard !working else { return }
        working = true
        failed = false
        Task {
            defer { working = false }
            do {
                let info: CustomerInfo
                if restore {
                    info = try await Purchases.shared.restorePurchases()
                } else {
                    let result = try await Purchases.shared.purchase(package: package)
                    if result.userCancelled { return }
                    info = result.customerInfo
                }
                if info.entitlements["pro"]?.isActive == true { access.complete(info) }
                else { failed = true }
            } catch {
                failed = (error as NSError).code != RevenueCat.ErrorCode.purchaseCancelledError.rawValue
            }
        }
    }
}
