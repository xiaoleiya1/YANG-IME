import SwiftUI
import UIKit
import CoreLocation

/// Equatable gate for the home pager (perf): `pagePosition`
/// is @State on HomeView, so every drag frame re-evaluates
/// the whole home body. Subtrees wrapped here (header,
/// tools, each big card) skip their body entirely while
/// their snapshot key is unchanged — a drag frame then only
/// moves the two mounted cards' offsets instead of
/// re-laying-out two glass containers, the tool grid and
/// both cards' contents at touch rate. The key must list
/// everything the wrapped content displays; closures are
/// deliberately not compared (they only write @State /
/// call the stable open callbacks). TimelineViews inside
/// (clock, WeatherFX) keep ticking on their own schedule
/// while gated. drawingGroup is NOT used on the cards:
/// flattening would break the glass backdrop refraction.
private struct PagerGate<Key: Equatable,
                         Content: View>: View, Equatable {
    let key: Key
    @ViewBuilder let content: () -> Content
    // Read so a Dynamic Type / appearance change still
    // invalidates the gated subtree despite an equal key.
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key == rhs.key
    }
    var body: some View {
        _ = typeSize; _ = colorScheme
        return content()
    }
}

private struct HomeHeaderKey: Equatable {
    var text: String
    var taskID: String?
    var taskRoute: String?
    var progress: Double?
    var taskCount: Int
    var theme: String
    var notificationsOn: Bool
    var nearest: String
    var paging: Bool
}

private struct HomeToolKey: Equatable {
    var name: String
    var symbol: String
    var path: String
    var description: String?
}

private struct HomeToolsKey: Equatable {
    var columns: Int
    var tools: [HomeToolKey]
}

/// Snapshot of everything one big card displays.
private struct HomeCardKey: Equatable {
    var card: String
    var active = false
    var weatherCode: Int?
    var weatherTemp: Int?
    var weatherWord: String?
    var weatherSymbol: String?
    var place = ""
    var rainProb: Int?
    /// Minute bucket: the inactive greeting card shows a
    /// static clock; this refreshes it at most once a
    /// minute (on the next body pass, e.g. swipe start)
    /// instead of freezing at mount time.
    var minute = 0
    var unread = 0
    var historyFailed = false
    var history: [HomeStore.NotifyItem] = []
    var channel = ""
    var server: HomeStore.ServerState?
    var serverOnline: Bool?
    var networkText = ""
}

/// Native home screen: capsule + reminder on top, swipeable
/// glass card, tools below — every tool opens a native page.
/// No permanent card label strip: the card name appears briefly
/// under the card while swiping, then hides again.
struct HomeView: View {
    @ObservedObject var store: HomeStore
    var onOpenRemote: () -> Void
    var onOpenCloud: (CloudTab) -> Void
    var onOpenHonor: () -> Void
    var onOpenAccounting: () -> Void
    var onOpenSettings: () -> Void

    @State private var currentCard = 0
    /// Pager-only spring: snappier than the shared layout
    /// spring, so the settle spends fewer frames moving
    /// two large glass surfaces.
    private static let pagerSpring =
        Animation.spring(response: 0.34,
                         dampingFraction: 0.92)
    /// Ongoing tasks feed the top-left live capsule directly
    /// (no separate floating capsule on home).
    @ObservedObject private var ongoing = OngoingStore.shared
    /// Fractional page position of the custom pager below
    /// (integer at rest). The pager is hand-rolled on purpose:
    /// `TabView`'s page container clipped the glass card's
    /// shadow/backdrop into a flat gray rectangle under the
    /// card, and no padding or `scrollClipDisabled` on the
    /// TabView reaches its internal scroll view to stop that.
    @State private var pagePosition: CGFloat = 0
    @State private var dragStartPosition: CGFloat?
    @State private var dragLockTranslation: CGSize?
    /// nil = axis not decided yet, true = horizontal paging,
    /// false = vertical (let the page scroll, ignore the drag).
    @State private var dragIsHorizontal: Bool?
    @State private var isPaging = false
    /// Transient card name shown under the card while swiping.
    /// Card a widget tap asked for; weather may not exist
    /// until location data lands, so keep it pending and retry.
    @State private var pendingCard: String?
    @State private var pendingCardAt = Date.distantPast
    /// Morph identity: header capsules blend in their container.
    @State private var browserURL: BrowserURL?
    @State private var expandedCard: Card?
    @State private var showSearch = false
    @State private var expandedSelection: Card?
    @State private var placeQuery = ""
    @State private var placeResults: [HomeStore.PlaceResult] = []
    @State private var searchingPlace = false
    /// 1.0 fresh install: no paired token yet -> the
    /// first-use pairing row under the card pager.
    @State private var showPairing = false
    @State private var districtText = ""
    @State private var powerAction: String?
    @State private var powerMessage = ""
    @Namespace private var headerGlass
    /// Day/night preference (自动/浅色/深色), cycled by the
    /// header theme button; ContentView applies it app-wide.
    /// There is deliberately no matching row in settings.
    @AppStorage(YangThemeMode.storageKey)
    private var themeModeRaw = YangThemeMode.auto.rawValue

    private var themeMode: YangThemeMode {
        YangThemeMode(rawValue: themeModeRaw) ?? .auto
    }

    private enum Card: String, CaseIterable, Identifiable {
        var id: String { rawValue }
        case greeting, notifications, server
        var label: String {
            switch self {
            case .greeting: return "时间天气"
            case .notifications: return "通知"
            case .server: return "服务器"
            }
        }
    }

    private var cards: [Card] {
        // Order + visibility from 后台 → 首页设置.
        let ordered = store.cardsOrder.compactMap {
            Card(rawValue: $0) }
            + Card.allCases.filter {
                !store.cardsOrder.contains($0.rawValue) }
        let visible = ordered.filter { card in
            switch card {
            case .greeting:
                return store.cardEnabled("greeting")
            case .notifications:
                return store.cardEnabled("notifications")
            case .server:
                return store.cardEnabled("server")
            }
        }
        // Never an empty pager (all off).
        return visible.isEmpty ? [.greeting] : visible
    }

    private var selectedCard: Card {
        cards[min(currentCard, max(cards.count - 1, 0))]
    }

    /// Card nearest the fractional pager position — the
    /// live capsule follows this while swiping.
    private var nearestCard: Card {
        let index = min(max(Int(pagePosition.rounded()), 0),
                        max(cards.count - 1, 0))
        return cards[index]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: YangLayout.gap) {
                PagerGate(key: headerKey) { header }
                cardPager
                if YangAPI.deviceToken == nil {
                    firstPairingRow
                }
                PagerGate(key: toolsKey) { tools }
            }
            .padding(.horizontal, YangLayout.margin)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .inAppBrowser($browserURL)
        .sheet(item: $expandedCard) { card in
            expandedPager(starting: card)
        }
        .sheet(isPresented: $showPairing) {
            ZStack {
                YangBackground()
                AuthGateView(title: "配对本机") {
                    showPairing = false
                    store.refreshAll()
                }
            }
            .yangThemeScheme()
        }
        .sheet(isPresented: $showSearch) {
            GlobalSearchView(store: store,
                             onOpenRemote: onOpenRemote,
                             onOpenCloud: onOpenCloud,
                             onOpenHonor: onOpenHonor,
                             onOpenAccounting: onOpenAccounting)
                .yangThemeScheme()
        }
        .alert(powerAction == "restart" ? "重启服务器？" : "关机服务器？",
                            isPresented: Binding(get: { powerAction != nil },
                                                 set: { if !$0 { powerAction = nil } })) {
            Button(powerAction == "restart" ? "重启" : "关机", role: .destructive) {
                if let action = powerAction { Task { await runPower(action) } }
            }
            Button("取消", role: .cancel) { powerAction = nil }
        } message: { Text("60 秒后执行，期间服务会中断。") }
        .alert("服务器", isPresented: Binding(get: { !powerMessage.isEmpty },
                                              set: { if !$0 { powerMessage = "" } })) {
            Button("好", role: .cancel) {}
        } message: { Text(powerMessage) }
        // A horizontal card swipe must not also scroll the page.
        .scrollDisabled(isPaging)
        .refreshable { store.refreshAll() }
        .onAppear {
            store.homeVisible = true
            store.start()
            // 1.0: no Android card, so no LAN browsing (and
            // no local-network prompt) on home; discovery
            // starts on the remote page where it is used.
        }
        .onDisappear {
            store.homeVisible = false
            store.homePaging = false
            // Never leave the page scroll locked or the label
            // up if a swipe is interrupted by navigation.
            isPaging = false
            dragIsHorizontal = nil
        }
        .onChange(of: cards.count) { count in
            if currentCard >= count { currentCard = max(count - 1, 0) }
            if !isPaging {
                pagePosition = CGFloat(currentCard)
            }
            applyPendingCard()
        }
        .onChange(of: currentCard) { index in
            haptic()
            // While swiping the drag owns pagePosition; only
            // programmatic changes (widget tap) animate it here.
            guard !isPaging else { return }
            withAnimation(Self.pagerSpring) {
                pagePosition = CGFloat(index)
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .yangHomeCard)) { note in
            pendingCard = note.object as? String
            pendingCardAt = Date()
            applyPendingCard()
        }
    }

    private func applyPendingCard() {
        // A card that never appears (permission denied, card
        // disabled) must not hijack the pager hours later
        // when it finally does.
        if Date().timeIntervalSince(pendingCardAt) > 30 {
            pendingCard = nil
            return
        }
        guard let pendingCard else { return }
        if pendingCard == "notifications" {
            self.pendingCard = nil
            expandedCard = .notifications
            return
        }
        guard let index = cards.firstIndex(where: {
                  $0.rawValue == (pendingCard == "weather" || pendingCard == "sunset"
                      ? "greeting" : pendingCard)
              }) else { return }
        currentCard = index
        let target = cards[index]
        self.pendingCard = nil
        // Widget tap = open that card expanded (same as
        // tapping the home card), not just paging to it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            expandedCard = target
            if target == .greeting { loadDistrict() }
        }
    }

    private var headerKey: HomeHeaderKey {
        HomeHeaderKey(
            text: capsuleText,
            taskID: ongoing.top?.id,
            taskRoute: ongoing.top?.route,
            progress: ongoing.top?.progress,
            taskCount: ongoing.tasks.count,
            theme: themeModeRaw,
            notificationsOn: store.notificationsOn,
            nearest: nearestCard.rawValue,
            paging: isPaging)
    }

    private var toolsKey: HomeToolsKey {
        HomeToolsKey(
            columns: store.navColumns,
            tools: homeTools.map {
                HomeToolKey(name: $0.name, symbol: $0.symbol,
                            path: $0.path,
                            description: $0.description)
            })
    }

    private func cardKey(_ card: Card) -> HomeCardKey {
        switch card {
        case .greeting:
            return HomeCardKey(
                card: card.rawValue,
                active: selectedCard == .greeting && !isPaging,
                weatherCode: store.weather?.code,
                weatherTemp: store.weather.map {
                    Int($0.temp.rounded()) },
                weatherWord: store.weather?.word,
                weatherSymbol: store.weather?.symbol,
                place: store.place,
                rainProb: store.weather?.rainProbNext,
                minute: Int(Date().timeIntervalSince1970 / 60))
        case .notifications:
            return HomeCardKey(
                card: card.rawValue,
                unread: store.unreadCount,
                historyFailed: store.historyFailed,
                history: Array(store.history.prefix(3)))
        case .server:
            return HomeCardKey(
                card: card.rawValue,
                server: store.server,
                serverOnline: store.serverOnline,
                networkText: networkText)
        }
    }

    /// Fresh install (1.0): one quiet row until this
    /// iPhone is paired with the admin password; data
    /// (cloud / honor / ledger / notify settings) then
    /// restores from the server by itself.
    private var firstPairingRow: some View {
        Button { showPairing = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "link")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                Text("首次使用 · 输入后台密码配对本机")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(.horizontal, YangLayout.cardHorizontal)
            .padding(.vertical, 14)
            .glassCard(radius: YangLayout.radiusCard,
                       interactive: true)
            .contentShape(RoundedRectangle(
                cornerRadius: YangLayout.radiusCard))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Header

    /// Top-left live capsule = the one real-time surface:
    /// ongoing task status/progress first, then transient
    /// notices, then the card being swiped to (nearest page,
    /// so it syncs during the swipe, not after it lands).
    private var capsuleText: String {
        if let task = ongoing.top {
            var text = task.title
            if !task.detail.isEmpty { text += " · " + task.detail }
            if let progress = task.progress {
                text += " \(Int((progress * 100).rounded()))%"
            }
            if ongoing.tasks.count > 1 {
                text += " +\(ongoing.tasks.count - 1)"
            }
            return text
        }
        if let transient = store.transient { return transient }
        switch nearestCard {
        case .greeting:
            let parts = [Self.greeting(), store.place,
                         store.weather?.word ?? "",
                         store.weather.map { "\(Int($0.temp.rounded()))°" }
                            ?? ""].filter { !$0.isEmpty }
            return parts.joined(separator: " · ")
        case .notifications:
            return "通知记录"
        case .server:
            return store.reminders.first { $0.scene == "server" }?.text
                ?? (store.serverOnline == nil ? "服务器"
                    : store.serverOnline == true
                        ? "服务器在线" : "服务器离线")
        }
    }

    private var header: some View {
        YangGlassContainer(spacing: 16) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    YangMark(size: 28)
                    if ongoing.top != nil {
                        Circle()
                            .fill(YangTheme.accent)
                            .frame(width: 8, height: 8)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(capsuleText)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(YangTheme.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .contentTransition(.opacity)
                        if let progress = ongoing.top?.progress {
                            ProgressView(value: min(max(progress, 0), 1))
                                .progressViewStyle(.linear)
                                .tint(YangTheme.accent)
                                .frame(width: 120)
                        }
                    }
                }
                // Capsule takes only the space left by the
                // action buttons and truncates its text:
                // a long greeting+place+weather string used
                // to force the whole home column wider than
                // the screen, clipping both edges (5.2).
                .padding(.leading, 5)
                .padding(.trailing, 15)
                .padding(.vertical, 5)
                .glassCapsule()
                .contentShape(Capsule())
                .onTapGesture {
                    if let task = ongoing.top {
                        if task.route == "drive" {
                            onOpenCloud(.files)
                        } else if task.route == "album" {
                            onOpenCloud(.album)
                        }
                        else { onOpenRemote() }
                    } else if nearestCard == .notifications {
                        expandedCard = .notifications
                    }
                }
                .yangGlassID("headerCapsule", in: headerGlass)
                // No capsule spring mid-swipe: it would
                // animate a glass surface while the cards
                // are already moving (text still swaps).
                .animation(isPaging ? nil : YangMotion.spring,
                           value: capsuleText)
                .layoutPriority(0)

                Spacer(minLength: 0)

                HStack(spacing: 2) {
                    headerButton("magnifyingglass") {
                        showSearch = true
                    }
                    .accessibilityLabel("全局搜索")
                    // Day/night: tap cycles 自动 → 浅色 → 深色.
                    headerButton(themeMode.symbol) {
                        themeModeRaw = themeMode.next.rawValue
                        haptic()
                    }
                    .accessibilityLabel("主题：\(themeMode.label)")
                    headerButton(store.notificationsOn
                                 ? "bell.fill" : "bell.slash") {
                        store.toggleNotifications()
                    }
                    .accessibilityLabel(store.notificationsOn
                        ? "通知接收：开" : "通知接收：关")
                    // Gear opens the one-page settings.
                    headerButton("gearshape") { onOpenSettings() }
                        .accessibilityLabel("设置")
                }
                .padding(.horizontal, 3)
                .glassCapsule()
                .fixedSize(horizontal: true, vertical: false)
                .yangGlassID("headerActions", in: headerGlass)
                .layoutPriority(1)
        }
        }
    }

    private func headerButton(_ symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(YangTheme.text)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Cards

    /// Hand-rolled pager sized to the page column: the
    /// neighbouring card rests fully outside the clipped
    /// pager bounds. (The old negative-padding full-bleed
    /// made this child wider than the column, which widened
    /// the whole home VStack past the screen and clipped
    /// both edges.)
    private var cardPager: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(cards.enumerated()),
                        id: \.element) { index, card in
                    if abs(CGFloat(index) - pagePosition) < 1.01 {
                        cardView(card)
                            .frame(width: geo.size.width, height: 200)
                            .offset(x: (CGFloat(index) - pagePosition)
                                    * geo.size.width)
                    }
                }
            }
            .frame(width: geo.size.width, height: 200)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(pagerDrag(width: geo.size.width))
        }
        .frame(height: 200)
    }

    private func pagerDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if dragIsHorizontal == nil {
                    let horizontal = abs(value.translation.width)
                        > abs(value.translation.height)
                    dragIsHorizontal = horizontal
                    guard horizontal else { return }
                    dragStartPosition = pagePosition
                    dragLockTranslation = value.translation
                    isPaging = true
                    store.homePaging = true
                }
                guard dragIsHorizontal == true,
                      let start = dragStartPosition,
                      let lock = dragLockTranslation,
                      width > 0 else { return }
                let delta = value.translation.width - lock.width
                pagePosition = rubberBanded(start - delta / width)
                // currentCard flips only on landing (below):
                // flipping it mid-drag fired the haptic,
                // swapped the header capsule and started /
                // stopped the greeting clock + WeatherFX
                // in the middle of the swipe. The capsule
                // still follows the swipe via nearestCard.
            }
            .onEnded { value in
                defer {
                    dragIsHorizontal = nil
                    dragStartPosition = nil
                    dragLockTranslation = nil
                }
                guard dragIsHorizontal == true,
                      let start = dragStartPosition, width > 0
                else { return }
                // Land where the flick was heading, not just
                // where the finger lifted.
                let predicted = start
                    - value.predictedEndTranslation.width / width
                let target = min(max(Int(predicted.rounded()), 0),
                                 max(cards.count - 1, 0))
                withAnimation(Self.pagerSpring) {
                    pagePosition = CGFloat(target)
                }
                if target != currentCard { currentCard = target }
                isPaging = false
                store.homePaging = false
            }
    }

    /// Resistance past the first/last card instead of a hard stop.
    private func rubberBanded(_ position: CGFloat) -> CGFloat {
        let last = CGFloat(max(cards.count - 1, 0))
        if position < 0 { return position * 0.35 }
        if position > last { return last + (position - last) * 0.35 }
        return position
    }

    @ViewBuilder
    private func cardView(_ card: Card) -> some View {
        PagerGate(key: cardKey(card)) {
            Group {
            switch card {
            case .greeting: greetingCard
            case .notifications: notificationsCard
            case .server: serverCard
            }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: YangLayout.radiusHero))
        .onTapGesture {
            // Every card opens as a bottom sheet (half, then
            // swipe up for full) — notifications included,
            // no separate page jump.
            haptic(); expandedCard = card
            if card == .greeting { loadDistrict() }
        }
    }

    /// Hero cards use non-interactive glass: interactive
    /// Liquid Glass deforms/samples under the finger, and
    /// two ~350x200 interactive surfaces sliding over the
    /// gradient backdrop is the pager's main GPU cost.
    /// The look at rest is unchanged; taps are handled by
    /// cardView's onTapGesture. (Below iOS 26 this also
    /// keeps the material+shadow surface static-shaped.)
    private func cardShell<Content: View>(
        interactive: Bool = false,
        @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .topLeading)
            .glassCard(radius: YangLayout.radiusHero, interactive: interactive)
    }

    private var greetingCard: some View {
        // Off-screen neighbour in the pager: no rain canvas,
        // no per-second clock redraws (5.2). Also paused
        // while paging: a 10-24fps canvas + 1s clock under
        // two moving glass cards is pure competition; both
        // resume on landing.
        let active = selectedCard == .greeting && !isPaging
        return ZStack {
            WeatherFX(code: store.weather?.code,
                      animated: active)
                .clipShape(RoundedRectangle(
                    cornerRadius: YangLayout.radiusHero,
                    style: .continuous))
            greetingCardContent(active: active)
        }
    }

    @ViewBuilder
    private func greetingCardContent(active: Bool) -> some View {
        cardShell() {
            if active {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    greetingClock(context.date)
                }
            } else {
                greetingClock(Date())
            }
        }
    }

    private func greetingClock(_ now: Date) -> some View {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.greeting(now))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Self.timeText(now))
                            .font(.system(size: 52, weight: .semibold,
                                          design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(Self.secondsText(now))
                            .font(.headline.weight(.medium))
                            .foregroundStyle(YangTheme.secondary)
                            .monospacedDigit()
                    }
                    .foregroundStyle(YangTheme.text)
                    HStack(alignment: .center, spacing: 12) {
                        Text(Self.dateText(now))
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(0)
                        Spacer(minLength: 0)
                        if let weather = store.weather {
                            Image(systemName: weather.symbol)
                                .font(.system(size: 30))
                                .symbolRenderingMode(.multicolor)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Int(weather.temp.rounded()))° \(weather.word)")
                                    .font(.headline)
                                    .foregroundStyle(YangTheme.text)
                                    .lineLimit(1)
                                Text(store.place
                                     + (weather.rainProbNext.map {
                                         " · 降雨 \($0)%"
                                       } ?? ""))
                                    .font(.footnote)
                                    .foregroundStyle(YangTheme.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                    }
            Spacer()
            dayProgress(now)
        }
    }

    private func dayProgress(_ now: Date) -> some View {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        // DST days are not 86400s; clamp so the bar cannot
        // overshoot its track.
        let progress = min(1, max(0,
            now.timeIntervalSince(start) / 86400))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(YangTheme.secondary.opacity(0.25))
                Capsule().fill(YangTheme.accent)
                    .frame(width: max(10, geo.size.width * progress))
            }
        }
        .frame(height: 4)
    }

    private var notificationsCard: some View {
        cardShell() {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("通知")
                        .font(.system(size: 16, weight: .semibold))
                    if store.unreadCount > 0 {
                        Text("\(store.unreadCount) 未读")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YangTheme.onAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(YangTheme.accent,
                                        in: Capsule())
                    }
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.secondary)
                }
                .foregroundStyle(YangTheme.text)
                if store.history.isEmpty {
                    Spacer()
                    Text(store.historyFailed ? "读取失败" : "暂无通知")
                        .foregroundStyle(YangTheme.secondary)
                    Spacer()
                } else {
                    ForEach(store.history.prefix(3)) { item in
                        NotifyRow(item: item, compact: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var serverCard: some View {
        cardShell() {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(store.serverOnline == nil
                              ? YangTheme.secondary.opacity(0.5)
                              : store.serverOnline == true
                                  ? YangTheme.accent : Color.red)
                        .frame(width: 9, height: 9)
                    Text(store.serverOnline == nil ? "服务器检测中"
                         : store.serverOnline == true
                             ? "服务器在线" : "服务器离线")
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Spacer()
                    Text(Self.uptimeText(store.server?.uptimeSeconds))
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                metric("CPU", store.server?.cpuPercent)
                metric("内存", store.server?.memoryUsedPercent)
                metric("磁盘", store.server?.diskUsedPercent)
                Spacer(minLength: 0)
                Text(networkText)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private func metric(_ name: String, _ percent: Double?) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                Spacer()
                Text(percent.map { "\(Int($0.rounded()))%" } ?? "--")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(YangTheme.secondary.opacity(0.22))
                    Capsule().fill(YangTheme.accent)
                        .frame(width: geo.size.width
                               * min(1, max(0, (percent ?? 0) / 100)))
                }
            }
            .frame(height: 4)
            .animation(YangMotion.page, value: percent)
        }
    }

    private var networkText: String {
        guard let interfaces = store.network?.interfaces,
              !interfaces.isEmpty else { return "" }
        let rx = interfaces.values.reduce(0) { $0 + ($1.rxBytes ?? 0) }
        let tx = interfaces.values.reduce(0) { $0 + ($1.txBytes ?? 0) }
        var text = (store.network?.online == true ? "网络正常" : "网络异常")
            + " · ↓ \(Self.rateText(store.network?.rxBps)) · ↑ \(Self.rateText(store.network?.txBps))"
        if let load = store.server?.load1 {
            text += " · 负载 \(String(format: "%.2f", load))"
        }
        return text
    }


    // MARK: - Expanded cards

    private func loadDistrict() {
        guard let coordinate = store.coordinate else { return }
        CLGeocoder().reverseGeocodeLocation(
            CLLocation(latitude: coordinate.latitude,
                       longitude: coordinate.longitude)) { placemarks, _ in
            let mark = placemarks?.first
            let parts = [mark?.administrativeArea, mark?.locality,
                         mark?.subLocality, mark?.thoroughfare]
                .compactMap { $0 }.filter { !$0.isEmpty }
            DispatchQueue.main.async {
                districtText = parts.joined(separator: " · ")
            }
        }
    }

    private func runPower(_ action: String) async {
        powerAction = nil
        guard await FaceAuth.authenticate(
            reason: action == "restart" ? "重启服务器" : "关机服务器")
        else { powerMessage = "Face ID 验证未通过"; return }
        do {
            _ = try await YangAPI.json("/api/server/power", method: "POST",
                body: ["action": action, "confirm": true], authorized: true)
            powerMessage = action == "restart"
                ? "已安排重启，60 秒后执行" : "已安排关机，60 秒后执行"
        } catch { powerMessage = YangAPI.friendly(error) }
    }

    /// Expanded big cards page left/right through all four
    /// （时间天气/通知/安卓/服务器）, dots + label at the
    /// bottom; half-sheet first, swipe up for full.
    private func expandedPager(starting card: Card) -> some View {
        ZStack(alignment: .bottom) {
            TabView(selection: Binding(
                get: { expandedSelection ?? card },
                set: { expandedSelection = $0 })) {
                ForEach(Array(cards.enumerated()),
                        id: \.element) { index, item in
                    // TabView builds every page: the other
                    // sheets (weather grid, notification
                    // list) cost real layout off-screen.
                    // Build selected ±1 only (5.2).
                    let selected = cards.firstIndex(
                        of: expandedSelection ?? card) ?? 0
                    if abs(index - selected) <= 1 {
                        expandedSheet(item,
                                      active: index == selected)
                            .tag(item as Card?)
                    } else {
                        Color.clear
                            .tag(item as Card?)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 6) {
                ForEach(cards) { item in
                    Capsule()
                        .fill((expandedSelection ?? card) == item
                              ? YangTheme.accent
                              : YangTheme.secondary.opacity(0.35))
                        .frame(width: (expandedSelection ?? card)
                               == item ? 18 : 7, height: 7)
                }
                Text((expandedSelection ?? card).label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(YangTheme.secondary)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassCapsule(interactive: false)
            .padding(.bottom, 10)
            .animation(YangMotion.spring,
                       value: expandedSelection)
        }
        .background(YangBackground())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { expandedSelection = card }
        .onChange(of: expandedSelection) { value in
            if value == .greeting { loadDistrict() }
            if let value,
               let index = cards.firstIndex(of: value) {
                currentCard = index
            }
        }
    }

    @ViewBuilder
    private func expandedSheet(_ card: Card,
                               active: Bool = true) -> some View {
        if card == .notifications {
            // Bottom half-sheet first; swipe up expands to
            // full screen (large detent), swipe down closes.
            NotificationsView(
                store: store, embedded: true,
                onBack: { expandedCard = nil },
                onOpenRemote: {
                    expandedCard = nil
                    onOpenRemote()
                })
        } else {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(card.label).font(.title2.weight(.semibold))
                    Spacer()
                    Button { expandedCard = nil } label: {
                        Image(systemName: "xmark")
                            .frame(width: 36, height: 36).glassCapsule()
                    }.buttonStyle(.plain)
                }.foregroundStyle(YangTheme.text)
                switch card {
                case .greeting:
                    // Neighbour sheet in the TabView: static
                    // clock + weather (below), no 1s redraws
                    // or canvas running off-screen.
                    if active {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            expandedClock(context.date)
                        }
                    } else {
                        expandedClock(Date())
                    }
                    ZStack {
                        WeatherFX(code: store.weather?.code,
                                  animated: active)
                            .clipShape(RoundedRectangle(
                                cornerRadius: YangLayout.radiusCard,
                                style: .continuous))
                        HStack(spacing: 14) {
                            Image(systemName: store.weather?.symbol ?? "cloud.fill")
                                .font(.system(size: 44)).symbolRenderingMode(.multicolor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.weather.map { "\(Int($0.temp.rounded()))° \($0.word)" } ?? "天气暂无")
                                    .font(.title3.weight(.semibold))
                                Text(districtText.isEmpty ? store.place : districtText)
                                    .font(.subheadline).foregroundStyle(YangTheme.secondary)
                                if let w = store.weather {
                                    Text([w.feelsLike.map {
                                              "体感 \(Int($0.rounded()))°" },
                                          w.rainProbNext.map {
                                              "降雨概率 \($0)%" },
                                          w.precipitation.flatMap {
                                              $0 > 0 ? String(
                                                  format: "降水 %.1fmm",
                                                  $0) : nil }]
                                        .compactMap { $0 }
                                        .joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(YangTheme.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }.foregroundStyle(YangTheme.text)
                            .padding(18)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(radius: YangLayout.radiusCard)
                    weatherDetailGrid
                    hourlyStrip
                    dailyList
                    placePicker
                    if let w = store.weather,
                       let rise = w.sunrise, let set = w.sunset {
                        detailRow("sunrise.fill", "日出", Self.timeText(rise))
                        detailRow("sunset.fill", "日落", Self.timeText(set))
                    } else if let times = store.sunTimes {
                        detailRow("sunrise.fill", "日出", Self.timeText(times.sunrise))
                        detailRow("sunset.fill", "日落", Self.timeText(times.sunset))
                    }
                case .server:
                    detailRow("server.rack", store.serverOnline == true ? "服务器在线" : "服务器离线",
                              Self.uptimeText(store.server?.uptimeSeconds))
                    metric("CPU", store.server?.cpuPercent)
                    metric("内存", store.server?.memoryUsedPercent)
                    metric("磁盘", store.server?.diskUsedPercent)
                    detailRow("arrow.down.circle.fill", "下载速率",
                              Self.rateText(store.network?.rxBps))
                    detailRow("arrow.up.circle.fill", "上传速率",
                              Self.rateText(store.network?.txBps))
                    detailRow("gauge.with.dots.needle.33percent", "负载",
                              store.server?.load1.map { String(format: "%.2f", $0) } ?? "--")
                    HStack(spacing: 12) {
                        powerButton("重启", "arrow.clockwise", "restart")
                        powerButton("关机", "power", "shutdown")
                    }
                case .notifications:
                    EmptyView()
                }
            }
            .padding(22)
        }
        }
    }

    private func expandedClock(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.greeting(now))
                .foregroundStyle(YangTheme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Self.timeText(now))
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(Self.secondsText(now))
                    .font(.title3).foregroundStyle(YangTheme.secondary)
            }.foregroundStyle(YangTheme.text)
            Text(Self.dateText(now))
                .foregroundStyle(YangTheme.secondary)
            dayProgress(now)
        }
    }

    @ViewBuilder
    private var weatherDetailGrid: some View {
        if let w = store.weather {
            LazyVGrid(columns: [GridItem(.flexible()),
                                GridItem(.flexible())],
                      spacing: 10) {
                weatherMetric("thermometer.medium", "体感",
                    w.feelsLike.map { "\(Int($0.rounded()))°" })
                weatherMetric("humidity.fill", "湿度",
                    w.humidity.map { "\($0)%" })
                weatherMetric("wind", "风",
                    w.windText.isEmpty ? nil : w.windText)
                weatherMetric("gauge.with.dots.needle.50percent",
                    "气压",
                    w.pressure.map {
                        String(format: "%.0f hPa", $0) })
            }
        }
    }

    private func weatherMetric(_ symbol: String,
                               _ title: String,
                               _ value: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(YangTheme.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                Text(value ?? "--")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .glassCard(radius: YangLayout.radiusCard)
    }

    @ViewBuilder
    private var hourlyStrip: some View {
        if let hours = store.weather?.hourly,
           !hours.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("逐小时").font(.headline)
                    .foregroundStyle(YangTheme.text)
                ScrollView(.horizontal,
                           showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(hours) { hour in
                            VStack(spacing: 5) {
                                Text(Self.hourText(hour.at))
                                    .font(.caption)
                                    .foregroundStyle(
                                        YangTheme.secondary)
                                Image(systemName:
                                    HomeStore.Weather(
                                        temp: hour.temp,
                                        code: hour.code).symbol)
                                    .symbolRenderingMode(
                                        .multicolor)
                                Text("\(Int(hour.temp.rounded()))°")
                                    .font(.subheadline
                                        .weight(.semibold))
                                    .foregroundStyle(
                                        YangTheme.text)
                                Text(hour.rainProb.map {
                                        "\($0)%"
                                     } ?? " ")
                                    .font(.caption2)
                                    .foregroundStyle(
                                        YangTheme.accentSky)
                            }
                            .padding(.vertical, 10)
                            .frame(width: 56)
                            .glassCard(
                                radius: YangLayout.radiusRow)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var dailyList: some View {
        if let days = store.weather?.daily, !days.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("未来 7 天").font(.headline)
                    .foregroundStyle(YangTheme.text)
                VStack(spacing: 0) {
                    ForEach(Array(days.enumerated()),
                            id: \.element.id) { index, day in
                        HStack(spacing: 10) {
                            Text(index == 0 ? "今天"
                                 : Self.dayText(day.at))
                                .font(.subheadline)
                                .foregroundStyle(YangTheme.text)
                                .frame(width: 64,
                                       alignment: .leading)
                            Image(systemName:
                                HomeStore.Weather(
                                    temp: day.hi,
                                    code: day.code).symbol)
                                .symbolRenderingMode(.multicolor)
                                .frame(width: 24)
                            Text(day.rainProb.map { "\($0)%" }
                                 ?? "")
                                .font(.caption)
                                .foregroundStyle(
                                    YangTheme.accentSky)
                                .frame(width: 42,
                                       alignment: .leading)
                            Spacer(minLength: 0)
                            Text("\(Int(day.lo.rounded()))°")
                                .foregroundStyle(
                                    YangTheme.secondary)
                            tempRangeBar(lo: day.lo, hi: day.hi,
                                         days: days)
                            Text("\(Int(day.hi.rounded()))°")
                                .font(.subheadline
                                    .weight(.semibold))
                                .foregroundStyle(YangTheme.text)
                        }
                        .padding(.vertical, 9)
                        if index < days.count - 1 {
                            YangRowDivider()
                        }
                    }
                }
                .yangGroupedCard()
            }
        }
    }

    private func tempRangeBar(
        lo: Double, hi: Double,
        days: [HomeStore.DayPoint]) -> some View {
        let minLo = days.map(\.lo).min() ?? lo
        let maxHi = days.map(\.hi).max() ?? hi
        let span = max(maxHi - minLo, 1)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(
                    YangTheme.secondary.opacity(0.22))
                Capsule().fill(LinearGradient(
                    colors: [YangTheme.sky, YangTheme.warm],
                    startPoint: .leading,
                    endPoint: .trailing))
                    .frame(width: max(10, geo.size.width
                        * (hi - lo) / span))
                    .offset(x: geo.size.width
                        * (lo - minLo) / span)
            }
        }
        .frame(width: 72, height: 5)
    }

    /// Weather region: search a city, or follow GPS.
    private var placePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(YangTheme.accent)
                Text("天气地区")
                    .font(.headline)
                    .foregroundStyle(YangTheme.text)
                Spacer(minLength: 0)
                if store.weatherPlaceOverride != nil {
                    Button("跟随定位") {
                        store.clearWeatherPlace()
                        placeResults = []
                        placeQuery = ""
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.accent)
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                TextField("搜索城市，如 杭州", text: $placeQuery)
                    .submitLabel(.search)
                    .onSubmit { searchPlaces() }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassCapsule(interactive: false)
                Button {
                    searchPlaces()
                } label: {
                    if searchingPlace {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("搜索")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .foregroundStyle(YangTheme.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassCapsule()
                .buttonStyle(.plain)
            }
            ForEach(placeResults) { result in
                Button {
                    store.setWeatherPlace(
                        name: result.name,
                        lat: result.lat, lng: result.lng)
                    placeResults = []
                    placeQuery = ""
                    districtText = result.detail
                } label: {
                    HStack {
                        Text(result.name)
                            .foregroundStyle(YangTheme.text)
                        if !result.detail.isEmpty {
                            Text(result.detail)
                                .font(.caption)
                                .foregroundStyle(
                                    YangTheme.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(
                                YangTheme.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassCard(radius: YangLayout.radiusRow,
                               interactive: true)
                    .contentShape(RoundedRectangle(
                        cornerRadius: YangLayout.radiusRow))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func searchPlaces() {
        let query = placeQuery
        guard !query.trimmingCharacters(
            in: .whitespaces).isEmpty else { return }
        searchingPlace = true
        Task {
            placeResults = await store.searchPlaces(query)
            searchingPlace = false
            if placeResults.isEmpty {
                store.showTransient("没找到这个地区")
            }
        }
    }

    // Cached formatters (5.2): DateFormatter creation is
    // notoriously expensive and these ran per row/second.
    private static let hourFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH时"; return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEE"; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let secondsFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "ss"; return f
    }()
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"; return f
    }()

    static func hourText(_ at: Double) -> String {
        hourFormatter.string(
            from: Date(timeIntervalSince1970: at))
    }

    static func dayText(_ at: Double) -> String {
        weekdayFormatter.string(
            from: Date(timeIntervalSince1970: at))
    }

    private func detailRow(_ symbol: String, _ title: String,
                           _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(YangTheme.accent)
                .frame(width: 24)
            Text(title).foregroundStyle(YangTheme.text)
            Spacer()
            Text(value).foregroundStyle(YangTheme.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private func powerButton(_ title: String, _ symbol: String,
                             _ action: String) -> some View {
        Button { powerAction = action } label: {
            Label(title, systemImage: symbol)
                .font(.headline).foregroundStyle(.red)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .glassCard(radius: YangLayout.radiusCard, interactive: true)
        }.buttonStyle(.plain)
    }

    static func rateText(_ bps: Double?) -> String {
        guard let bps else { return "--" }
        return bytesText(bps) + "/s"
    }

    // MARK: - Tools

    /// Built-in native tools plus admin-added external pages,
    /// ordered and filtered by the backend settings (tools_order /
    /// hidden_tools / custom_tools). External pages open in the
    /// in-app browser, never jumping to Safari;
    /// everything built in stays native.
    private struct HomeTool: Identifiable {
        var name: String
        var symbol: String
        var path: String
        var description: String? = nil
        var action: () -> Void
        var id: String { path }
    }

    private var homeTools: [HomeTool] {
        var tools = [
            HomeTool(name: "云空间",
                     symbol: "icloud.fill",
                     path: "/tools/cloud/",
                     action: { onOpenCloud(
                         CloudTab(rawValue: UserDefaults.standard
                             .string(forKey: "yang-cloud-tab")
                             ?? "") ?? .album) }),
            HomeTool(name: "远程控制",
                     symbol: "display",
                     path: "/tools/remote/", action: onOpenRemote),
            HomeTool(name: "荣耀",
                     symbol: "storefront.fill",
                     path: "/tools/honor/", action: onOpenHonor),
            HomeTool(name: "记账",
                     symbol: "yensign.circle.fill",
                     path: "/tools/accounting/",
                     action: onOpenAccounting),
        ]
        for custom in store.customTools {
            tools.append(HomeTool(
                name: custom.name,
                symbol: "safari",
                path: custom.path,
                description: custom.description,
                action: {
                    if let url = Self.customURL(custom.path) {
                        browserURL = BrowserURL(url: url)
                    }
                }))
        }
        let order = store.toolsOrder
        return tools
            .filter { !store.hiddenTools.contains($0.path) }
            .sorted { a, b in
                (order.firstIndex(of: a.path) ?? 999)
                    < (order.firstIndex(of: b.path) ?? 999)
            }
    }

    /// Custom nav address: full URL as-is, bare domain
    /// gets https, "/path" resolves against the server.
    static func customURL(_ raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("/") {
            return URL(string: text, relativeTo: HomeStore.base)?
                .absoluteURL
        }
        if text.contains("://") { return URL(string: text) }
        return URL(string: "https://" + text)
    }

    /// Nav tiles per row from 后台 → 首页设置 (2–4).
    /// Built-ins stay icon+name; a custom page also
    /// shows the 介绍 written for it in 首页设置.
    private var tools: some View {
        YangGlassContainer(spacing: 12) {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 12),
                    count: min(4, max(2, store.navColumns))),
                spacing: 12) {
                ForEach(homeTools) { tool in
                    toolTile(tool.name, symbol: tool.symbol,
                             description: tool.description,
                             action: tool.action)
                }
            }
        }
        .padding(.top, 4)
    }

    private func toolTile(_ name: String, symbol: String,
                          description: String? = nil,
                          action: @escaping () -> Void) -> some View {
        Button {
            haptic()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                Spacer(minLength: 0)
                Text(name)
                    .font(.headline)
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let description,
                   !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity,
                   minHeight: store.navColumns >= 3 ? 84 : 96,
                   alignment: .topLeading)
            .glassCard(radius: YangLayout.radiusCard, interactive: true)
            .contentShape(RoundedRectangle(cornerRadius: YangLayout.radiusCard))
        }
        .buttonStyle(.plain)
    }

    private func haptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Formatting (mirrors the web homepage)

    static func greeting(_ now: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: now) {
        case ..<6: return "夜深了"
        case ..<9: return "早上好"
        case ..<12: return "上午好"
        case ..<14: return "中午好"
        case ..<18: return "下午好"
        case ..<23: return "晚上好"
        default: return "夜深了"
        }
    }

    static func timeText(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func secondsText(_ date: Date) -> String {
        secondsFormatter.string(from: date)
    }

    static func dateText(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    static func uptimeText(_ seconds: Int?) -> String {
        guard let seconds else { return "" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 { return "已运行 \(days) 天 \(hours) 小时" }
        if hours > 0 { return "已运行 \(hours) 小时 \(minutes) 分" }
        return "已运行 \(minutes) 分钟"
    }

    static func bytesText(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = bytes
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        return value >= 100
            ? "\(Int(value.rounded())) \(units[unit])"
            : String(format: "%.1f %@", value, units[unit])
    }
}

/// One notification record: avatar/icon, app + message, time.
struct NotifyRow: View {
    let item: HomeStore.NotifyItem
    var showDate = false
    /// Card-sized row: smaller avatar, one-line message.
    var compact = false

    var body: some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(item.app)
                    .font(compact ? .footnote.weight(.semibold)
                          : .subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                Text(item.message)
                    .font(compact ? .footnote : .subheadline)
                    .foregroundStyle(YangTheme.secondary)
                    .lineLimit(compact ? 1 : 2)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(0)
            VStack(alignment: .trailing, spacing: 4) {
                Text(timeText)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                    .monospacedDigit()
                if item.long == true {
                    Circle()
                        .fill(YangTheme.accent)
                        .frame(width: 6, height: 6)
                        .accessibilityLabel("长提醒")
                }
            }
        }
        .padding(.vertical, compact ? 2 : 4)
    }

    private var avatar: some View {
        Group {
            if let url = item.imageURL {
                YangRemoteImage(url: url, maxPixel: 128) {
                    fallback
                }
            } else {
                fallback
            }
        }
        .frame(width: compact ? 36 : 42, height: compact ? 36 : 42)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 12,
                                    style: .continuous))
    }

    private var fallback: some View {
        ZStack {
            YangTheme.aurora
            Text(String(item.app.prefix(1)))
                .font(compact ? .subheadline.weight(.semibold)
                      : .headline)
                .foregroundStyle(YangTheme.text)
        }
    }

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d HH:mm"; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"; return f
    }()

    private var timeText: String {
        let formatter = showDate
            || !Calendar.current.isDateInToday(item.date)
            ? Self.dayTimeFormatter : Self.timeFormatter
        return formatter.string(from: item.date)
    }
}

/// Full notification history. Simple grouped categories,
/// swipe left/right anywhere on the list to switch category,
/// push-channel switch (Bark/YANG picker) at the top.
/// 8.1: this is the notify single's root page
/// （onBack nil，页眉齿轮开通知设置） and, unchanged,
/// the full app's home bottom sheet (embedded, close X).
/// Per-source push rules: folded card in the full sheet
/// only; in the notify single they live in 通知设置
/// (blueprint: 主页=列表+通道开关，设置=来源推送控制，
/// 一个功能一个入口）.
struct NotificationsView: View {
    @ObservedObject var store: HomeStore
    /// In the home bottom sheet: title + close instead of
    /// the page header.
    var embedded = false
    /// nil = notify single root page: no back button.
    /// Embedded in full, this is the sheet close action.
    var onBack: (() -> Void)? = nil
    var onOpenRemote: () -> Void = {}
    /// Notify single root only: header gear → 通知设置.
    var onOpenSettings: (() -> Void)? = nil
    @State private var confirmClear = false
    @State private var filter = "all"
    /// Full sheet only (the notify single's rules live in
    /// its settings): folded by default so the sheet
    /// behavior/length is unchanged.
    @State private var showRules = false

    /// Few, grouped options instead of one capsule per source:
    /// 云空间 = 网盘+相册, 系统 = 系统/服务器/First/配对.
    private static let filters: [(String, String, [String])] = [
        ("all", "全部", []),
        ("gmail", "邮箱", ["gmail"]),
        ("cloud", "云空间", ["drive", "album"]),
        ("honor", "荣耀", ["honor"]),
        ("accounting", "记账", ["accounting"]),
        ("system", "系统", ["system", "server", "first", "pair"]),
    ]

    private var filterIndex: Int {
        Self.filters.firstIndex { $0.0 == filter } ?? 0
    }

    private var shown: [HomeStore.NotifyItem] {
        let sources = Self.filters[filterIndex].2
        if sources.isEmpty { return store.history }
        return store.history.filter {
            sources.contains($0.source ?? "system") }
    }

    var body: some View {
        VStack(spacing: 0) {
            if embedded {
                HStack(spacing: 10) {
                    Text("通知")
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Spacer()
                    clearButton
                    if let onBack {
                        Button {
                            YangAPI.haptic()
                            onBack()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13,
                                              weight: .semibold))
                                .foregroundStyle(YangTheme.text)
                                .frame(width: 36, height: 36)
                                .glassCapsule()
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭")
                    }
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            } else {
                NativePageHeader(title: "通知", onBack: onBack) {
                    HStack(spacing: 8) {
                        clearButton
                        if let onOpenSettings {
                            NativeSettingsGearButton(
                                action: onOpenSettings)
                        }
                    }
                }
            }
            setupCard
            if YangFlavor.current != .notify {
                rulesCard
            }
            filterCapsules
            Group {
                if shown.isEmpty {
                    ScrollView {
                        VStack(spacing: 8) {
                            Spacer(minLength: 120)
                            Image(systemName: "bell.slash")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(YangTheme.accent)
                            Text(store.historyFailed
                                 ? "读取失败，下拉重试"
                                 : "暂无通知")
                                .font(.subheadline)
                                .foregroundStyle(YangTheme.secondary)
                            Spacer(minLength: 120)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                    .refreshable { store.fetchHistory() }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(shown.enumerated()),
                                    id: \.element.id) { index, item in
                                Button {
                                    if let raw = item.url,
                                       let url = URL(string: raw) {
                                        openItem(url)
                                    }
                                } label: {
                                    NotifyRow(item: item, showDate: true)
                                        .padding(.vertical, 6)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                // 快捷动作 (7.0): 长按复制/分享/
                                // 发到安卓剪贴板，不用先打开。
                                .contextMenu {
                                    Button {
                                        UIPasteboard.general.string =
                                            item.message
                                        store.showTransient("已复制")
                                    } label: {
                                        Label("复制内容",
                                              systemImage: "doc.on.doc")
                                    }
                                    ShareLink(item: item.message) {
                                        Label("分享",
                                              systemImage: "square.and.arrow.up")
                                    }
                                }
                                if index < shown.count - 1 {
                                    YangRowDivider(inset: 54)
                                }
                            }
                        }
                        .yangGroupedCard()
                        .yangPageColumn()
                    }
                    .scrollIndicators(.hidden)
                    .refreshable { store.fetchHistory() }
                }
            }
            // Swipe left/right switches category; vertical
            // scrolling and row taps keep working because the
            // gesture only fires on a clear horizontal drag.
            .simultaneousGesture(
                DragGesture(minimumDistance: 48)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > 64,
                              abs(dx) > abs(dy) * 1.6 else {
                            return
                        }
                        stepFilter(dx < 0 ? 1 : -1)
                    })
            .animation(YangMotion.page, value: filter)
        }
        // Notify root has no home capsule to carry
        // transient feedback （已复制 / 发送失败 / 通道切换
        // 失败）; show it here instead of failing silently.
        // Embedded in full, the home capsule already does.
        .overlay(alignment: .bottom) {
            if !embedded, let transient = store.transient {
                ToastView(text: transient)
                    .padding(.bottom, 28)
            }
        }
        .animation(YangMotion.spring, value: store.transient)
        .onAppear {
            store.notificationsSheetOpen = true
            store.markNotificationsRead()
            store.fetchHistory()
            store.fetchSettings()
        }
        .onDisappear {
            store.notificationsSheetOpen = false
            store.markNotificationsRead()
        }
        .alert("清空通知记录？",
                            isPresented: $confirmClear) {
            Button("清空", role: .destructive) {
                store.clearHistory()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func stepFilter(_ delta: Int) {
        let next = min(max(filterIndex + delta, 0),
                       Self.filters.count - 1)
        guard next != filterIndex else { return }
        YangAPI.haptic()
        withAnimation(YangMotion.spring) {
            filter = Self.filters[next].0
        }
    }

    @ViewBuilder
    private var clearButton: some View {
        if !store.history.isEmpty {
            Button("清空") { confirmClear = true }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(YangTheme.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassCapsule()
                .contentShape(Capsule())
                .buttonStyle(.plain)
        }
    }

    /// 推送通道开关 at the top of the page in both
    /// flavors; the full sheet also carries the Android
    /// pairing row. The notify single does not: pairing
    /// belongs to the remote product (blueprint 通用5,
    /// 配对不占主页） and its android/status read is
    /// cross-project there.
    private var setupCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                    .frame(width: 30, height: 30)
                    .glassCapsule(interactive: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text("通知方式")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.text)
                    Text(store.notificationsMode == "yang"
                         ? "软件内接收 · 不保活"
                         : "Bark 锁屏推送 · 不耗电")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                Spacer(minLength: 8)
                // Channel switch lives here, at the top of
                // the notify single's home page (blueprint
                // 通知主页） and in the full sheet alike;
                // 通知设置 does not repeat it.
                Picker("通知方式", selection: Binding(
                    get: { store.notificationsMode },
                    set: { store.setNotificationsMode($0) })) {
                    Text("Bark").tag("bark")
                    Text("YANG").tag("yang")
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                .accessibilityLabel("通知方式")
            }
            .padding(.vertical, 10)
        }
        .yangGroupedCard()
        .padding(.horizontal, YangLayout.margin)
        .padding(.bottom, 4)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }

    /// Per-source push rules (same sources as 后台推送控制）.
    /// One home per flavor: folded card in the full sheet
    /// (only the "已关 N 个" abnormal summary shows while
    /// folded); in the notify single, 通知设置 renders the
    /// same list from this shared definition — the single's
    /// home page does not show them.
    static let ruleSources: [(String, String, String)] = [
        ("gmail", "邮箱", "envelope.fill"),
        ("drive", "网盘", "externaldrive.fill"),
        ("album", "相册", "photo.on.rectangle.angled"),
        ("honor", "荣耀", "storefront.fill"),
        ("accounting", "记账", "yensign.circle.fill"),
        ("system", "系统", "gearshape.fill"),
        ("server", "服务器", "server.rack"),
        ("first", "First 消息", "sparkles"),
        ("pair", "设备配对", "link"),
    ]

    private var disabledRuleCount: Int {
        Self.ruleSources.filter {
            store.pushRules[$0.0]?.enabled == false
        }.count
    }

    private var rulesCard: some View {
        VStack(spacing: 0) {
            Button {
                YangAPI.haptic()
                withAnimation(YangMotion.spring) {
                    showRules.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(YangTheme.accent)
                        .frame(width: 30, height: 30)
                        .glassCapsule(interactive: false)
                    Text("来源规则")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.text)
                    Spacer(minLength: 8)
                    if disabledRuleCount > 0 {
                        Text("已关 \(disabledRuleCount) 个")
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.secondary)
                        .rotationEffect(.degrees(
                            showRules ? 90 : 0))
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showRules
                ? "来源规则，收起" : "来源规则，展开")
            if showRules {
                ForEach(Self.ruleSources, id: \.0) {
                    source, label, symbol in
                    YangRowDivider(inset: 42)
                    ruleRow(source: source, label: label,
                            symbol: symbol)
                }
            }
        }
        .yangGroupedCard()
        .padding(.horizontal, YangLayout.margin)
        .padding(.bottom, 4)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }

    private func ruleRow(source: String, label: String,
                         symbol: String) -> some View {
        let enabled = store.pushRules[source]?.enabled != false
        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 30, height: 30)
                .glassCapsule(interactive: false)
            Text(label)
                .foregroundStyle(enabled ? YangTheme.text
                                         : YangTheme.secondary)
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { enabled },
                set: { store.setPushRule(
                    source: source, enabled: $0) }))
                .labelsHidden()
                .tint(YangTheme.accent)
                .accessibilityLabel(label)
        }
        .padding(.vertical, 9)
    }

    /// Notification tap: full follows the link anywhere
    /// in-app (unchanged). The notify single handles its
    /// own hosts in-app; a cross-project yang:// host is
    /// remapped onto that product's own scheme and opened
    /// as the other app (blueprint 通知： 点通知跳对应
    /// 软件）, preserving path/query (remote nid/pkg,
    /// accounting /add, cloud /album). Old web-shaped
    /// own-server paths map the same way. If that app is
    /// not installed the tap says so, never silence.
    private func openItem(_ url: URL) {
        guard YangFlavor.current == .notify else {
            PendingDeepLink.open(url)
            return
        }
        let homeStore = store
        func openOtherApp(_ target: URL) {
            UIApplication.shared.open(
                target, options: [:]) { success in
                guard !success else { return }
                Task { @MainActor in
                    homeStore.showTransient("对应软件还没安装")
                }
            }
        }
        func scheme(forHost host: String) -> String? {
            switch host {
            case "keyboard", "voice": return "yangkeyboard"
            default: return nil
            }
        }
        if url.scheme == "yang"
            || url.scheme == YangFlavor.current.scheme {
            let host = url.host ?? ""
            if ["notifications", "home", "settings"]
                .contains(host) {
                PendingDeepLink.open(url)
                return
            }
            guard let scheme = scheme(forHost: host),
                  var components = URLComponents(
                      url: url, resolvingAgainstBaseURL: false)
            else {
                YangAPI.diag("notify_cross_link_ignored", host)
                homeStore.showTransient(
                    "这条通知没有可打开的页面")
                return
            }
            components.scheme = scheme
            guard let target = components.url else {
                homeStore.showTransient("对应软件还没安装")
                return
            }
            openOtherApp(target)
            return
        }
        // Already addressed to another single's scheme:
        // open that app directly, same not-installed word.
        if ["yangkeyboard"].contains(url.scheme ?? "") {
            openOtherApp(url)
            return
        }
        // Old records may carry web-shaped own-server
        // paths; land them in the owning single instead
        // of the shell silently dropping a cross-project
        // path. Unknown own paths (share links etc.) and
        // external links keep the in-app handling.
        if url.scheme == "http" || url.scheme == "https",
           url.host == "113.44.75.227" {
            let hostByPath: [String: String] = [
                "/tools/remote/": "remote",
                "/tools/remote": "remote",
                "/tools/drive/": "drive",
                "/tools/drive": "drive",
                "/tools/album/": "album",
                "/tools/album": "album",
                "/tools/cloud/": "cloud",
                "/tools/cloud": "cloud",
                "/tools/honor/": "honor",
                "/tools/honor": "honor",
                "/tools/accounting/": "accounting",
                "/tools/accounting": "accounting",
                "/admin/": "admin", "/admin": "admin",
            ]
            if let host = hostByPath[url.path],
               let scheme = scheme(forHost: host),
               var components = URLComponents(
                   url: url, resolvingAgainstBaseURL: false) {
                components.scheme = scheme
                components.host = host
                components.port = nil
                components.path = ""
                components.fragment = nil
                if let target = components.url {
                    openOtherApp(target)
                    return
                }
                homeStore.showTransient("对应软件还没安装")
                return
            }
        }
        PendingDeepLink.open(url)
    }

    /// Glass capsules; the selected one scrolls into view
    /// when a swipe changes the category.
    private var filterCapsules: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.filters, id: \.0) { key, label, _ in
                        Button {
                            YangAPI.haptic()
                            withAnimation(YangMotion.spring) {
                                filter = key
                            }
                        } label: {
                            Text(label)
                                .font(.footnote.weight(
                                    filter == key
                                        ? .semibold : .regular))
                                .foregroundStyle(YangTheme.text)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .glassCapsule(tint: filter == key
                                    ? YangTheme.accent.opacity(0.22)
                                    : nil)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(key)
                    }
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.vertical, 8)
            }
            .onChange(of: filter) { value in
                withAnimation(YangMotion.spring) {
                    proxy.scrollTo(value, anchor: .center)
                }
            }
        }
    }
}


/// Global search (5.0): one sheet over 功能入口 / 通知记录 /
/// 记账记录 / 云空间文件. No new home entry — the header
/// magnifier opens it. Results jump to the owning page.
struct GlobalSearchView: View {
    @ObservedObject var store: HomeStore
    var onOpenRemote: () -> Void
    var onOpenCloud: (CloudTab) -> Void
    var onOpenHonor: () -> Void
    var onOpenAccounting: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var files: [String] = []
    @State private var searchingFiles = false
    @State private var fileSearchFailed = false
    @State private var searchTask: Task<Void, Never>?

    private var q: String {
        query.trimmingCharacters(in: .whitespaces)
            .lowercased()
    }

    private var tools: [(String, String, () -> Void)] {
        var list: [(String, String, () -> Void)] =
        [("云空间", "icloud.fill", { onOpenCloud(.album) }),
         ("远程控制", "display", onOpenRemote),
         ("荣耀工作台", "storefront.fill", onOpenHonor),
         ("记账", "yensign.circle.fill", onOpenAccounting),
         ("通知", "bell.fill", {
             PendingDeepLink.open(
                 YangFlavor.current.url("notifications"))
         }),
         ("备份存储", "externaldrive.fill", {
             PendingDeepLink.open(
                 YangFlavor.current.url("settings"))
         })]
        return list.filter { q.isEmpty
            || $0.0.lowercased().contains(q) }
    }

    private var notices: [HomeStore.NotifyItem] {
        guard !q.isEmpty else { return [] }
        return store.history.filter {
            ($0.title ?? "").lowercased().contains(q)
                || ($0.body ?? "").lowercased().contains(q)
        }.prefix(8).map { $0 }
    }

    private var ledger: [LedgerEntry] {
        guard !q.isEmpty else { return [] }
        return LedgerStore.shared.data.entries.filter {
            $0.category.lowercased().contains(q)
                || $0.note.lowercased().contains(q)
        }.prefix(8).map { $0 }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                YangBackground()
                ScrollView {
                    VStack(alignment: .leading,
                           spacing: YangLayout.sectionGap) {
                        section("功能", tools.map {
                            ($0.1, $0.0, "", $0.2) })
                        if !notices.isEmpty {
                            section("通知", notices.map { item in
                                ("bell.fill", item.app,
                                 item.message, {
                                     if let raw = item.url,
                                        let url = URL(
                                            string: raw) {
                                         PendingDeepLink
                                             .open(url)
                                     }
                                 })
                            })
                        }
                        if !ledger.isEmpty {
                            section("记账", ledger.map { entry in
                                ("yensign.circle.fill",
                                 entry.category,
                                 (entry.note.isEmpty
                                  ? "" : entry.note + " · ")
                                 + "¥" + (entry.amount
                                     == entry.amount.rounded()
                                     ? String(Int(entry.amount))
                                     : String(format: "%.2f",
                                              entry.amount)),
                                 onOpenAccounting)
                            })
                        }
                        if searchingFiles {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在搜云空间文件…")
                                    .font(.caption)
                                    .foregroundStyle(
                                        YangTheme.secondary)
                            }
                        } else if fileSearchFailed, !q.isEmpty {
                            Text("云空间文件搜索失败，检查网络后重试")
                                .font(.caption)
                                .foregroundStyle(
                                    YangTheme.secondary)
                        } else if !files.isEmpty {
                            section("云空间文件", files.map {
                                ("doc.fill", $0, "",
                                 { onOpenCloud(.files) })
                            })
                        }
                        if !q.isEmpty, tools.isEmpty,
                           notices.isEmpty, ledger.isEmpty,
                           files.isEmpty, !searchingFiles {
                            Text("没有找到「\(query)」")
                                .foregroundStyle(
                                    YangTheme.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        }
                    }
                    .padding(.horizontal, YangLayout.margin)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .foregroundStyle(YangTheme.text)
            .tint(YangTheme.accent)
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                }
            }
            .searchable(text: $query,
                        prompt: "功能 / 通知 / 记账 / 文件")
            .onChange(of: query) { _ in scheduleFileSearch() }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private func section(
        _ title: String,
        _ rows: [(String, String, String, () -> Void)]
    ) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                YangSectionTitle(title)
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()),
                            id: \.offset) { index, row in
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(
                                deadline: .now() + 0.25) {
                                row.3()
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: row.0)
                                    .foregroundStyle(
                                        YangTheme.accent)
                                    .frame(width: 26)
                                VStack(alignment: .leading,
                                       spacing: 1) {
                                    Text(row.1)
                                        .foregroundStyle(
                                            YangTheme.text)
                                        .lineLimit(1)
                                    if !row.2.isEmpty {
                                        Text(row.2)
                                            .font(.caption)
                                            .foregroundStyle(
                                                YangTheme
                                                    .secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName:
                                    "chevron.right")
                                    .font(.caption
                                        .weight(.semibold))
                                    .foregroundStyle(
                                        YangTheme.secondary)
                            }
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < rows.count - 1 {
                            YangRowDivider(inset: 38)
                        }
                    }
                }
                .yangGroupedCard()
            }
        }
    }

    private func scheduleFileSearch() {
        searchTask?.cancel()
        let text = q
        guard text.count >= 1 else {
            files = []
            searchingFiles = false
            return
        }
        searchingFiles = true
        searchTask = Task {
            try? await Task.sleep(
                nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+")
            let encoded = text.addingPercentEncoding(
                withAllowedCharacters: allowed) ?? text
            struct Payload: Decodable {
                struct Row: Decodable { var name: String }
                var items: [Row]?
            }
            let payload = try? await YangAPI.decode(
                Payload.self,
                "/tools/drive/api/list?q=" + encoded)
            guard !Task.isCancelled else { return }
            fileSearchFailed = payload == nil
            files = (payload?.items ?? [])
                .prefix(8).map(\.name)
            searchingFiles = false
        }
    }
}
