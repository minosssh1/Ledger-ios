import SwiftUI
import UIKit

enum ActiveSheet: Identifiable {
    case setBalance
    case account
    case addTransaction(TxType)
    case addSubscription
    case addGoal
    case contributeGoal(GoalItem)

    var id: String {
        switch self {
        case .setBalance: return "setBalance"
        case .account: return "account"
        case .addTransaction(let t): return "addTx_\(t.rawValue)"
        case .addSubscription: return "addSubscription"
        case .addGoal: return "addGoal"
        case .contributeGoal(let g): return "contribute_\(g.id)"
        }
    }
}

// MARK: - Set / Adjust Current Balance Sheet

struct SetBalanceSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String = ""
    @FocusState private var isFocused: Bool

    private var parsedValue: Double {
        LedgerFormat.parseAmount(amountText) ?? store.currentBalance
    }

    private var delta: Double {
        parsedValue - store.currentBalance
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Live Carbon Steel Balance Card Preview
                    VStack(spacing: 8) {
                        Text("Баланс на данный момент")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.66))

                        Text(LedgerFormat.money(parsedValue))
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)

                        if abs(delta) >= 0.01 {
                            Text("Изменение: \(LedgerFormat.signedMoney(delta, isIncome: delta >= 0))")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .padding(.horizontal, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: 0x24272F), Color(hex: 0x111216)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                            )
                    )

                    // Direct Input
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ввести точную сумму, ₴")
                            .font(.system(size: 12))
                            .foregroundColor(CarbonTheme.muted)
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($isFocused)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 52)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(CarbonTheme.surfaceElevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(CarbonTheme.border, lineWidth: 1)
                                    )
                            )
                    }

                    // Quick Balance Adjustment Chips
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Быстрая корректировка")
                            .font(.system(size: 12))
                            .foregroundColor(CarbonTheme.muted)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            quickDeltaButton("+500", delta: 500)
                            quickDeltaButton("+1 000", delta: 1000)
                            quickDeltaButton("+5 000", delta: 5000)
                            quickDeltaButton("−500", delta: -500)
                            quickDeltaButton("−1 000", delta: -1000)
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                amountText = "0"
                            } label: {
                                Text("Обнулить")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(CarbonTheme.silver)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                                    .background(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .fill(CarbonTheme.surfaceElevated)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                    .strokeBorder(CarbonTheme.border, lineWidth: 1)
                                            )
                                    )
                            }
                            .buttonStyle(ScalePressButtonStyle())
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(CarbonTheme.border, lineWidth: 1)
                                        )
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            guard let val = LedgerFormat.parseAmount(amountText) else {
                                store.showToast("Введи корректную сумму")
                                return
                            }
                            store.setCurrentBalance(val)
                            dismiss()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                Text("Сохранить")
                            }
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(CarbonTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(CarbonTheme.primaryWhite)
                            )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                    .padding(.top, 6)
                }
                .padding(18)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle("Текущий баланс")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { isFocused = false }
                        .foregroundColor(.white)
                }
            }
            .onAppear {
                let current = store.currentBalance
                if abs(current.rounded() - current) < 0.005 {
                    amountText = String(Int(current.rounded()))
                } else {
                    amountText = String(format: "%.2f", current).replacingOccurrences(of: ".", with: ",")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func quickDeltaButton(_ label: String, delta: Double) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let updated = parsedValue + delta
            if abs(updated.rounded() - updated) < 0.005 {
                amountText = String(Int(updated.rounded()))
            } else {
                amountText = String(format: "%.2f", updated).replacingOccurrences(of: ".", with: ",")
            }
        } label: {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(CarbonTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(CarbonTheme.border, lineWidth: 1)
                        )
                )
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

// MARK: - Add Transaction Sheet

struct AddTransactionSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss

    @State var txType: TxType
    @State private var amountText: String = ""
    @State private var titleText: String = ""
    @State private var category: String = "Другое"
    @State private var date: Date = Date()
    @FocusState private var amountFocused: Bool

    private var previewAmount: Double {
        max(0, LedgerFormat.parseAmount(amountText) ?? 0)
    }

    private var categories: [String] {
        txType == .income ? LedgerFormat.incomeCategories : LedgerFormat.expenseCategories
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Hero Amount Preview
                    VStack(spacing: 8) {
                        Text(LedgerFormat.money(previewAmount))
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text(txType.singularTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                            )
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: 0x24272F), Color(hex: 0x111216)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                            )
                    )

                    fieldGroup("Сумма, ₴") {
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($amountFocused)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                    }

                    fieldGroup("Название") {
                        TextField(txType == .income ? "Например, Зарплата" : "Например, Продукты", text: $titleText)
                            .foregroundColor(.white)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Категория")
                            .font(.system(size: 12))
                            .foregroundColor(CarbonTheme.muted)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(categories, id: \.self) { cat in
                                    let selected = category == cat
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        category = cat
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: LedgerFormat.categorySymbol(cat, type: txType))
                                                .font(.system(size: 12))
                                            Text(cat)
                                                .font(.system(size: 13, weight: .semibold))
                                        }
                                        .foregroundColor(selected ? CarbonTheme.canvas : .white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 9)
                                        .background(
                                            Capsule()
                                                .fill(selected ? CarbonTheme.primaryWhite : CarbonTheme.surfaceElevated)
                                                .overlay(
                                                    Capsule().strokeBorder(selected ? .clear : CarbonTheme.border, lineWidth: 1)
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    HStack {
                        Text("Дата")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(CarbonTheme.muted)
                        Spacer()
                        DatePicker("", selection: $date, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.locale, Locale(identifier: "ru_RU"))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(CarbonTheme.border, lineWidth: 1)
                            )
                    )

                    // 3-Button Action Row
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            txType = (txType == .expense ? .income : .expense)
                            if !categories.contains(category) {
                                category = categories.first ?? "Другое"
                            }
                        } label: {
                            Text(txType == .expense ? "Доход ⇄" : "Расход ⇄")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            let cleanTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let amt = LedgerFormat.parseAmount(amountText), amt > 0 else {
                                store.showToast("Укажи корректную сумму")
                                return
                            }
                            let finalTitle = cleanTitle.isEmpty ? category : cleanTitle
                            store.addTransaction(type: txType, title: finalTitle, amount: amt, category: category, date: date)
                            dismiss()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(CarbonTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.primaryWhite)
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                    .padding(.top, 6)
                }
                .padding(18)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle("Новая операция")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                category = txType == .income ? "Зарплата" : "Продукты"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    amountFocused = true
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func fieldGroup<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(CarbonTheme.muted)
            content()
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(CarbonTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(CarbonTheme.border, lineWidth: 1)
                        )
                )
        }
    }
}

// MARK: - Add Subscription Sheet (with Catalog Picker)

struct AddSubscriptionSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedPresetID: String? = nil
    @State private var nameText: String = ""
    @State private var amountText: String = ""
    @State private var period: SubPeriod = .monthly
    @State private var nextDate: Date = Date()
    @State private var selectedSymbol: String? = nil

    private var previewAmount: Double {
        max(0, LedgerFormat.parseAmount(amountText) ?? 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Live Hero Preview
                    VStack(spacing: 6) {
                        Text("\(LedgerFormat.money(previewAmount)) / \(period.shortSuffix)")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text(nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Выбери сервис или введи свой" : nameText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(CarbonTheme.silver)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: 0x24272F), Color(hex: 0x111216)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                            )
                    )

                    // Catalog Picker
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Быстрый выбор подписки")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(CarbonTheme.muted)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(SubscriptionPreset.catalog) { preset in
                                let isSelected = selectedPresetID == preset.id
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    selectedPresetID = preset.id
                                    nameText = preset.name
                                    amountText = String(Int(preset.defaultPrice))
                                    period = preset.period
                                    selectedSymbol = preset.symbol
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: preset.symbol)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(isSelected ? CarbonTheme.canvas : .white)
                                            .frame(width: 30, height: 30)
                                            .background(
                                                Circle().fill(isSelected ? CarbonTheme.canvas.opacity(0.12) : Color.white.opacity(0.08))
                                            )
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(preset.name)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundColor(isSelected ? CarbonTheme.canvas : .white)
                                                .lineLimit(1)
                                            Text(LedgerFormat.money(preset.defaultPrice))
                                                .font(.system(size: 11))
                                                .foregroundColor(isSelected ? CarbonTheme.canvas.opacity(0.7) : CarbonTheme.muted)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .fill(isSelected ? CarbonTheme.primaryWhite : CarbonTheme.surfaceElevated)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                    .strokeBorder(isSelected ? .clear : CarbonTheme.border, lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                    }

                    // Custom Fields
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Название сервиса")
                            .font(.system(size: 12))
                            .foregroundColor(CarbonTheme.muted)
                        TextField("Например, Spotify", text: $nameText)
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill(CarbonTheme.surfaceElevated)
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                            )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Стоимость, ₴")
                            .font(.system(size: 12))
                            .foregroundColor(CarbonTheme.muted)
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill(CarbonTheme.surfaceElevated)
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                            )
                    }

                    HStack {
                        Text("Следующий платёж")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(CarbonTheme.muted)
                        Spacer()
                        DatePicker("", selection: $nextDate, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.locale, Locale(identifier: "ru_RU"))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )

                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            period = (period == .monthly ? .yearly : .monthly)
                        } label: {
                            Text(period == .monthly ? "Мес ⇄ Год" : "Год ⇄ Мес")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            let cleanName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanName.isEmpty, let amt = LedgerFormat.parseAmount(amountText), amt > 0 else {
                                store.showToast("Укажи сервис и стоимость")
                                return
                            }
                            store.addSubscription(name: cleanName, amount: amt, period: period, nextDate: nextDate, symbol: selectedSymbol)
                            dismiss()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(CarbonTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.primaryWhite)
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                    .padding(.top, 4)
                }
                .padding(18)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle("Добавить подписку")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Add Goal & Contribute Sheets

struct AddGoalSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss

    @State private var nameText: String = ""
    @State private var targetText: String = ""
    @State private var savedText: String = "0"
    @State private var noteText: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 6) {
                        Text(LedgerFormat.money(max(0, LedgerFormat.parseAmount(targetText) ?? 0)))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text("Финансовая цель")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(CarbonTheme.silver)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: 0x24272F), Color(hex: 0x111216)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    )

                    goalField("Название цели", placeholder: "Например, MacBook Pro", text: $nameText)
                    goalField("Желаемая сумма, ₴", placeholder: "0", text: $targetText, keyboard: .decimalPad)
                    goalField("Уже накоплено, ₴", placeholder: "0", text: $savedText, keyboard: .decimalPad)
                    goalField("Заметка (необязательно)", placeholder: "Для чего копишь", text: $noteText)

                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Text("Отмена")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            let cleanName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanName.isEmpty, let target = LedgerFormat.parseAmount(targetText), target > 0 else {
                                store.showToast("Укажи название и целевую сумму")
                                return
                            }
                            let saved = LedgerFormat.parseAmount(savedText) ?? 0
                            guard saved >= 0 else {
                                store.showToast("Накопления не могут быть отрицательными")
                                return
                            }
                            store.addGoal(name: cleanName, target: target, saved: saved, note: noteText)
                            dismiss()
                        } label: {
                            Text("Создать")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(CarbonTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(CarbonTheme.primaryWhite)
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                    .padding(.top, 6)
                }
                .padding(18)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle("Новая цель")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }

    private func goalField(_ label: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(CarbonTheme.muted)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(CarbonTheme.surfaceElevated)
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                )
        }
    }
}

struct ContributeGoalSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss

    let goal: GoalItem
    @State private var amountText: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text(goal.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                    Text("\(LedgerFormat.money(goal.saved)) из \(LedgerFormat.money(goal.target))")
                        .font(.system(size: 13))
                        .foregroundColor(CarbonTheme.muted)
                }
                .padding(.top, 6)

                TextField("Сумма пополнения, ₴", text: $amountText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )

                HStack(spacing: 8) {
                    ForEach([500, 1000, 5000], id: \.self) { val in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            amountText = String(val)
                        } label: {
                            Text("+\(val)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(CarbonTheme.surfaceElevated)
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                }

                Spacer()

                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Text("Отмена")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(CarbonTheme.surfaceElevated)
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                            )
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button {
                        guard let amt = LedgerFormat.parseAmount(amountText), amt > 0 else {
                            store.showToast("Введи корректную сумму")
                            return
                        }
                        store.contributeGoal(goal.id, amount: amt)
                        dismiss()
                    } label: {
                        Text("Пополнить")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(CarbonTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(CarbonTheme.primaryWhite)
                            )
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .padding(18)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle("Пополнить цель")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}
