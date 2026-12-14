import SwiftUI
import UIKit

struct RootContentView: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @State private var selectedTab: AppTab = .overview
    @State private var plansSubTab: PlansSubTab = .subscriptions
    @State private var activeSheet: ActiveSheet?

    private var isHeroMotionActive: Bool {
        scenePhase == .active && selectedTab == .overview && activeSheet == nil
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            CarbonTheme.canvas.ignoresSafeArea()

            // Persistent 3-tab GPU horizontal pager (zero view reconstruction, locked 120Hz)
            GeometryReader { geo in
                let pageWidth = max(1, geo.size.width)

                HStack(spacing: 0) {
                    OverviewTabView(
                        isMotionActive: isHeroMotionActive,
                        activeSheet: $activeSheet,
                        onOpenAnalytics: { switchTab(.analytics) },
                        onOpenGoals: {
                            plansSubTab = .goals
                            switchTab(.plans)
                        },
                        onOpenSubscriptions: {
                            plansSubTab = .subscriptions
                            switchTab(.plans)
                        }
                    )
                    .frame(width: pageWidth, height: geo.size.height)

                    AnalyticsTabView(
                        activeSheet: $activeSheet,
                        onBack: { switchTab(.overview) }
                    )
                    .frame(width: pageWidth, height: geo.size.height)

                    PlansTabView(
                        subTab: $plansSubTab,
                        activeSheet: $activeSheet,
                        onBack: { switchTab(.overview) }
                    )
                    .frame(width: pageWidth, height: geo.size.height)
                }
                .offset(x: -CGFloat(selectedTab.rawValue) * pageWidth)
                .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.84, blendDuration: 0.12), value: selectedTab)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            // Update Banner + Toast + Floating Telegram Liquid Dock
            VStack(spacing: 10) {
                if let update = store.availableUpdate {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Доступна версия v\(update.version)")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                            Text(update.notes)
                                .font(.system(size: 11.5))
                                .foregroundColor(CarbonTheme.muted)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Button("Позже") {
                            store.availableUpdate = nil
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(CarbonTheme.silver)

                        Button("Обновить") {
                            if let target = update.itmsURL ?? Optional(update.downloadURL),
                               let url = URL(string: target) {
                                openURL(url)
                            } else if let url = URL(string: update.releasePageURL) {
                                openURL(url)
                            }
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(CarbonTheme.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(CarbonTheme.primaryWhite))
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(hex: 0x17181D))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )
                    .padding(.horizontal, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if let toast = store.toastMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                        Text(toast)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(CarbonTheme.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(CarbonTheme.primaryWhite))
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                TelegramLiquidDock(
                    selectedTab: Binding(
                        get: { selectedTab },
                        set: { newTab in switchTab(newTab) }
                    ),
                    onQuickAdd: {
                        activeSheet = .addTransaction(.expense)
                    }
                )
            }
            .padding(.bottom, 10)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .setBalance:
                SetBalanceSheet()
                    .presentationDetents([.large])
            case .account:
                AccountSheet()
                    .presentationDetents([.large])
            case .addTransaction(let type):
                AddTransactionSheet(txType: type)
                    .presentationDetents([.large])
            case .addSubscription:
                AddSubscriptionSheet()
                    .presentationDetents([.large])
            case .addGoal:
                AddGoalSheet()
                    .presentationDetents([.large])
            case .contributeGoal(let goal):
                ContributeGoalSheet(goal: goal)
                    .presentationDetents([.medium])
            }
        }
    }

    private func switchTab(_ newTab: AppTab) {
        guard newTab != selectedTab else { return }
        withAnimation(.interactiveSpring(response: 0.32, dampingFraction: 0.84, blendDuration: 0.12)) {
            selectedTab = newTab
        }
    }
}

// MARK: - Overview Tab

struct OverviewTabView: View {
    @EnvironmentObject private var store: LedgerStore
    let isMotionActive: Bool
    @Binding var activeSheet: ActiveSheet?

    let onOpenAnalytics: () -> Void
    let onOpenGoals: () -> Void
    let onOpenSubscriptions: () -> Void

    @State private var deleteTarget: TransactionItem?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(spacing: 11) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        activeSheet = .account
                    } label: {
                        HStack(spacing: 11) {
                            ZStack(alignment: .bottomTrailing) {
                                Text(store.session?.user.avatarInitial ?? "Я")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 38, height: 38)
                                    .background(
                                        Circle()
                                            .fill(LinearGradient(colors: [Color(hex: 0x32353D), Color(hex: 0x16171B)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                                    )
                                if store.session != nil {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 10, height: 10)
                                        .overlay(Circle().strokeBorder(CarbonTheme.canvas, lineWidth: 1.5))
                                }
                            }

                            VStack(alignment: .leading, spacing: 1) {
                                Text(store.session == nil ? "Локальный режим" : "Синхронизировано")
                                    .font(.system(size: 11))
                                    .foregroundColor(CarbonTheme.muted)
                                Text(store.session?.user.bestLabel ?? "Привязать аккаунт")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text(LedgerFormat.headerToday())
                        .font(.system(size: 12))
                        .foregroundColor(CarbonTheme.muted)

                    Button(action: onOpenAnalytics) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(
                                Circle()
                                    .fill(CarbonTheme.surface)
                                    .overlay(Circle().strokeBorder(CarbonTheme.border, lineWidth: 1))
                            )
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
                .padding(.top, 6)

                // Accelerometer Reactive Card (120Hz isolated)
                CarbonMotionHeroCard(
                    balance: store.currentBalance,
                    income: store.totalIncome,
                    expense: store.totalExpense,
                    hideBalance: store.hideBalance,
                    isMotionActive: isMotionActive,
                    onTapSetBalance: { activeSheet = .setBalance },
                    onTogglePrivacy: { store.togglePrivacy() }
                )

                // 4 Quick Actions
                HStack(spacing: 9) {
                    quickActionButton(icon: "arrow.up.right", title: "Расход", isPrimary: false) {
                        activeSheet = .addTransaction(.expense)
                    }
                    quickActionButton(icon: "arrow.down.left", title: "Доход", isPrimary: false) {
                        activeSheet = .addTransaction(.income)
                    }
                    quickActionButton(icon: "clock.arrow.circlepath", title: "Подписка", isPrimary: false) {
                        activeSheet = .addSubscription
                    }
                    quickActionButton(icon: "plus", title: "Добавить", isPrimary: true) {
                        activeSheet = .addTransaction(.expense)
                    }
                }

                // Active Subscriptions Preview Strip
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ПОДПИСКИ В МЕСЯЦ")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundColor(CarbonTheme.muted)
                        Spacer()
                        Button("Выбрать →") {
                            activeSheet = .addSubscription
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    }

                    if store.activeSubscriptions.isEmpty {
                        Button {
                            activeSheet = .addSubscription
                        } label: {
                            HStack {
                                Text("Выбрать популярные подписки (Spotify, Netflix, iCloud+...)")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(CarbonTheme.muted)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(.white)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.hideBalance ? "₴ ••••••" : LedgerFormat.money(store.monthlySubscriptionLoad))
                                    .font(.system(size: 19, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                                Text(LedgerFormat.pluralSubs(store.activeSubscriptions.count))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(CarbonTheme.muted)
                            }
                            Spacer()
                            Button("Все →", action: onOpenSubscriptions)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(CarbonTheme.silver)
                        }
                    }
                }
                .padding(15)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(CarbonTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                )

                // Top Goal Bento
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ЦЕЛЬ НАКОПЛЕНИЙ")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundColor(CarbonTheme.muted)
                        Spacer()
                        Button("Все цели →", action: onOpenGoals)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(CarbonTheme.muted)
                        Button {
                            activeSheet = .addGoal
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle()
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(Circle().strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if let goal = store.goals.first {
                        let pct = min(1.0, max(0.0, goal.saved / max(1.0, goal.target)))
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(goal.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Spacer()
                                Text("\(Int((pct * 100).rounded()))%")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(CarbonTheme.silver)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.09))
                                    Capsule()
                                        .fill(LinearGradient(colors: [Color(hex: 0x8B909C), .white], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, geo.size.width * pct))
                                }
                            }
                            .frame(height: 6)

                            HStack {
                                Text("\(store.hideBalance ? "••••" : LedgerFormat.money(goal.saved)) собрано")
                                Spacer()
                                Text("Цель: \(store.hideBalance ? "••••" : LedgerFormat.money(goal.target))")
                            }
                            .font(.system(size: 11))
                            .foregroundColor(CarbonTheme.muted)
                        }
                    } else {
                        Text("Создай цель, чтобы следить за прогрессом.")
                            .font(.system(size: 12.5))
                            .foregroundColor(CarbonTheme.muted)
                    }
                }
                .padding(15)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(CarbonTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                )

                // Recent Transactions
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Последние операции")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("Все →", action: onOpenAnalytics)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(CarbonTheme.muted)
                    }

                    let recent = Array(store.sortedTransactions.prefix(6))
                    if recent.isEmpty {
                        Text("Пока нет операций. Нажми «Добавить» или «Баланс» на карте, чтобы начать.")
                            .font(.system(size: 13))
                            .foregroundColor(CarbonTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(recent) { tx in
                            TransactionRowView(item: tx, hideBalance: store.hideBalance) {
                                deleteTarget = tx
                            }
                        }
                    }
                }
                .padding(.top, 4)

                // Footer
                HStack(spacing: 6) {
                    Text("LEDGER · v\(store.appVersion)")
                    Text("·")
                    Button("Аккаунт") {
                        activeSheet = .account
                    }
                    .underline()
                    .foregroundColor(CarbonTheme.silver)
                    Text("·")
                    Button("Проверить обновления") {
                        store.checkForUpdates(manual: true)
                    }
                    .underline()
                    .foregroundColor(CarbonTheme.silver)
                }
                .font(.system(size: 11))
                .foregroundColor(Color(hex: 0x666A73))
                .padding(.top, 10)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 104)
        }
        .alert(item: $deleteTarget) { tx in
            Alert(
                title: Text("Удалить операцию?"),
                message: Text("\(tx.title) (\(LedgerFormat.money(tx.amount)))"),
                primaryButton: .destructive(Text("Удалить")) {
                    store.deleteTransaction(tx.id)
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        }
    }

    private func quickActionButton(icon: String, title: String, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(isPrimary ? CarbonTheme.canvas : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(isPrimary ? CarbonTheme.primaryWhite : CarbonTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .strokeBorder(isPrimary ? .clear : CarbonTheme.border, lineWidth: 1)
                    )
            )
            .shadow(color: isPrimary ? .white.opacity(0.12) : .clear, radius: 10, y: 5)
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

// MARK: - Analytics Tab

struct AnalyticsTabView: View {
    @EnvironmentObject private var store: LedgerStore
    @Binding var activeSheet: ActiveSheet?
    let onBack: () -> Void

    @State private var mode: TxType = .expense
    @State private var selectedDayIdx: Int = 6
    @State private var searchText: String = ""
    @State private var filterType: String = "all"
    @State private var deleteTarget: TransactionItem?

    private var filteredTransactions: [TransactionItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.sortedTransactions.filter { tx in
            let matchesType = (filterType == "all") || (tx.type.rawValue == filterType)
            let matchesQuery = q.isEmpty || tx.title.lowercased().contains(q) || tx.category.lowercased().contains(q)
            return matchesType && matchesQuery
        }
    }

    var body: some View {
        let bars = store.weeklyBars(for: mode)
        let weekTotal = bars.reduce(0) { $0 + $1.amount }
        let maxDay = max(1.0, bars.map(\.amount).max() ?? 1.0)
        let categories = store.categoryTotals(for: mode)

        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                HStack {
                    Button(action: onBack) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(CarbonTheme.surface).overlay(Circle().strokeBorder(CarbonTheme.border, lineWidth: 1)))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Spacer()
                    Text("Аналитика")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()

                    Button {
                        activeSheet = .addTransaction(mode)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(CarbonTheme.surface).overlay(Circle().strokeBorder(CarbonTheme.border, lineWidth: 1)))
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
                .padding(.top, 6)

                MotionGlassSegmentedControl(
                    options: [("Расходы", TxType.expense), ("Доходы", TxType.income)],
                    selection: $mode
                )

                // Weekly Bar Chart Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode == .income ? "Доходы за неделю" : "Расходы за неделю")
                                .font(.system(size: 12))
                                .foregroundColor(CarbonTheme.muted)
                            Text(store.hideBalance ? "₴ ••••••" : LedgerFormat.money(weekTotal))
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Text("7 дней")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(CarbonTheme.silver)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(0.05)).overlay(Capsule().strokeBorder(CarbonTheme.border, lineWidth: 1)))
                    }

                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(bars) { bar in
                            let isActive = bar.id == selectedDayIdx
                            let ratio = bar.amount > 0 ? max(0.18, bar.amount / maxDay) : 0.14
                            let barHeight = CGFloat(ratio) * 108.0

                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.74)) {
                                    selectedDayIdx = bar.id
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack(alignment: .bottom) {
                                        Color.clear.frame(height: 132)
                                        VStack(spacing: 6) {
                                            if isActive {
                                                Text(store.hideBalance ? "••••" : LedgerFormat.money(bar.amount))
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(CarbonTheme.canvas)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(Capsule().fill(CarbonTheme.primaryWhite))
                                                    .fixedSize()
                                            }
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .fill(
                                                    isActive
                                                    ? LinearGradient(colors: [CarbonTheme.primaryWhite, Color(hex: 0x868B98), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                                                    : LinearGradient(colors: [Color(hex: 0x2B2E36), Color(hex: 0x1C1E24).opacity(0.25)], startPoint: .top, endPoint: .bottom)
                                                )
                                                .frame(height: barHeight)
                                                .shadow(color: isActive ? .white.opacity(0.16) : .clear, radius: 8)
                                        }
                                    }
                                    Text(bar.shortLabel)
                                        .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                                        .foregroundColor(isActive ? .white : CarbonTheme.muted)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(CarbonTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                )

                // 2x3 Category Breakdown
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(categories) { cat in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(cat.name)
                                .font(.system(size: 12))
                                .foregroundColor(CarbonTheme.muted)
                            Text(store.hideBalance ? "••••" : LedgerFormat.money(cat.amount))
                                .font(.system(size: 17, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(CarbonTheme.surface)
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                        )
                    }
                }

                // Full History Panel
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Все операции")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(filteredTransactions.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(CarbonTheme.muted)
                    }

                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14))
                                .foregroundColor(CarbonTheme.muted)
                            TextField("Поиск по операциям...", text: $searchText)
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(CarbonTheme.surfaceElevated)
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                        )

                        Picker("Фильтр", selection: $filterType) {
                            Text("Все").tag("all")
                            Text("Расходы").tag("expense")
                            Text("Доходы").tag("income")
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(CarbonTheme.surfaceElevated)
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                        )
                    }

                    if filteredTransactions.isEmpty {
                        Text("Операций не найдено.")
                            .font(.system(size: 13))
                            .foregroundColor(CarbonTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    } else {
                        ForEach(filteredTransactions) { tx in
                            TransactionRowView(item: tx, hideBalance: store.hideBalance) {
                                deleteTarget = tx
                            }
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(CarbonTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                )
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 104)
        }
        .alert(item: $deleteTarget) { tx in
            Alert(
                title: Text("Удалить операцию?"),
                message: Text("\(tx.title) (\(LedgerFormat.money(tx.amount)))"),
                primaryButton: .destructive(Text("Удалить")) {
                    store.deleteTransaction(tx.id)
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        }
    }
}

// MARK: - Plans Tab (Subscriptions & Goals)

struct PlansTabView: View {
    @EnvironmentObject private var store: LedgerStore
    @Binding var subTab: PlansSubTab
    @Binding var activeSheet: ActiveSheet?
    let onBack: () -> Void

    @State private var deleteSubTarget: SubscriptionItem?
    @State private var deleteGoalTarget: GoalItem?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                HStack {
                    Button(action: onBack) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(CarbonTheme.surface).overlay(Circle().strokeBorder(CarbonTheme.border, lineWidth: 1)))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Spacer()
                    Text("Планы")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()

                    Button {
                        activeSheet = (subTab == .subscriptions) ? .addSubscription : .addGoal
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(CarbonTheme.canvas)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(CarbonTheme.primaryWhite))
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
                .padding(.top, 6)

                MotionGlassSegmentedControl(
                    options: [("Подписки", PlansSubTab.subscriptions), ("Накопления", PlansSubTab.goals)],
                    selection: $subTab
                )

                if subTab == .subscriptions {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Ежемесячная нагрузка")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.65))
                            Text(store.hideBalance ? "₴ ••••••" : LedgerFormat.money(store.monthlySubscriptionLoad))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)

                            Rectangle()
                                .fill(Color.white.opacity(0.10))
                                .frame(height: 1)
                                .padding(.vertical, 8)

                            HStack {
                                Text("Активных: \(store.activeSubscriptions.count)")
                                Spacer()
                                Text("В год: \(store.hideBalance ? "••••" : LedgerFormat.money(store.yearlySubscriptionLoad))")
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(CarbonTheme.silver)
                        }
                        .padding(18)
                        .background(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(LinearGradient(colors: [Color(hex: 0x22242B), Color(hex: 0x101114)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                        )

                        Button {
                            activeSheet = .addSubscription
                        } label: {
                            HStack {
                                Image(systemName: "sparkles")
                                Text("Выбрать подписку из каталога")
                                Spacer()
                                Image(systemName: "plus")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(CarbonTheme.canvas)
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(CarbonTheme.primaryWhite))
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        if store.subscriptions.isEmpty {
                            Text("Подписок пока нет. Выбери сервис из каталога или добавь свой.")
                                .font(.system(size: 13))
                                .foregroundColor(CarbonTheme.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else {
                            ForEach(store.subscriptions) { sub in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Image(systemName: sub.symbol ?? "clock.arrow.circlepath")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(.white)
                                            .frame(width: 40, height: 40)
                                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CarbonTheme.surfaceElevated).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1)))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(sub.name)
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundColor(.white)
                                            Text("\(sub.active ? "Активна" : "Пауза") · \(sub.period.label)")
                                                .font(.system(size: 12))
                                                .foregroundColor(CarbonTheme.muted)
                                        }

                                        Spacer()

                                        Button {
                                            deleteSubTarget = sub
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(CarbonTheme.muted)
                                                .frame(width: 32, height: 32)
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    Text("\(store.hideBalance ? "••••" : LedgerFormat.money(sub.amount)) / \(sub.period.shortSuffix)")
                                        .font(.system(size: 20, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundColor(.white)

                                    HStack {
                                        Text("Следующий платёж: \(LedgerFormat.displayDate(sub.nextDate))")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(CarbonTheme.muted)
                                        Spacer()
                                        Button(sub.active ? "Пауза" : "Возобновить") {
                                            store.toggleSubscriptionActive(sub.id)
                                        }
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(CarbonTheme.surfaceElevated).overlay(Capsule().strokeBorder(CarbonTheme.border, lineWidth: 1)))
                                    }
                                }
                                .padding(16)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(CarbonTheme.surface)
                                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                                .opacity(sub.active ? 1.0 : 0.65)
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            activeSheet = .addGoal
                        } label: {
                            HStack {
                                Image(systemName: "target")
                                Text("Новая финансовая цель")
                                Spacer()
                                Image(systemName: "plus")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(CarbonTheme.canvas)
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(CarbonTheme.primaryWhite))
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        if store.goals.isEmpty {
                            Text("Пока нет целей. Создай первую и пополняй в один тап.")
                                .font(.system(size: 13))
                                .foregroundColor(CarbonTheme.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else {
                            ForEach(store.goals) { goal in
                                let pct = min(1.0, max(0.0, goal.saved / max(1.0, goal.target)))
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Image(systemName: "scope")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(.white)
                                            .frame(width: 40, height: 40)
                                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CarbonTheme.surfaceElevated).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1)))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(goal.name)
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundColor(.white)
                                            Text(goal.note.isEmpty ? "Финансовая цель" : goal.note)
                                                .font(.system(size: 12))
                                                .foregroundColor(CarbonTheme.muted)
                                        }
                                        Spacer()
                                        Button {
                                            deleteGoalTarget = goal
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(CarbonTheme.muted)
                                                .frame(width: 32, height: 32)
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    Text("\(store.hideBalance ? "••••" : LedgerFormat.money(goal.saved)) из \(store.hideBalance ? "••••" : LedgerFormat.money(goal.target))")
                                        .font(.system(size: 19, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundColor(.white)

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.09))
                                            Capsule()
                                                .fill(LinearGradient(colors: [Color(hex: 0x8B909C), .white], startPoint: .leading, endPoint: .trailing))
                                                .frame(width: max(6, geo.size.width * pct))
                                        }
                                    }
                                    .frame(height: 7)

                                    HStack {
                                        Text("\(Int((pct * 100).rounded()))% накоплено")
                                            .font(.system(size: 12))
                                            .foregroundColor(CarbonTheme.muted)
                                        Spacer()
                                        Button("＋ Пополнить") {
                                            activeSheet = .contributeGoal(goal)
                                        }
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(CarbonTheme.canvas)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(CarbonTheme.primaryWhite))
                                    }
                                }
                                .padding(16)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(CarbonTheme.surface)
                                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 104)
        }
        .alert(item: $deleteSubTarget) { sub in
            Alert(
                title: Text("Удалить подписку?"),
                message: Text(sub.name),
                primaryButton: .destructive(Text("Удалить")) {
                    store.deleteSubscription(sub.id)
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        }
        .alert(item: $deleteGoalTarget) { goal in
            Alert(
                title: Text("Удалить цель?"),
                message: Text(goal.name),
                primaryButton: .destructive(Text("Удалить")) {
                    store.deleteGoal(goal.id)
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        }
    }
}
