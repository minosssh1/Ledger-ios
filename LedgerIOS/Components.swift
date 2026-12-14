import SwiftUI
import UIKit

enum CarbonTheme {
    static let canvas = Color(hex: 0x050506)
    static let surface = Color(hex: 0x111215)
    static let surfaceElevated = Color(hex: 0x181A1F)
    static let dockBase = Color(hex: 0x131418)
    static let dockBubbleRest = Color(hex: 0x22242A)
    static let primaryWhite = Color(hex: 0xF4F5F7)
    static let silver = Color(hex: 0xD4D7DF)
    static let muted = Color(hex: 0x8B8F99)
    static let border = Color.white.opacity(0.09)
    static let borderSoft = Color.white.opacity(0.05)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - Accelerometer Color-Shifting Hero Balance Card

struct CarbonMotionHeroCard: View {
    let balance: Double
    let income: Double
    let expense: Double
    let hideBalance: Bool
    @ObservedObject var motion: MotionTiltManager
    let onTapSetBalance: () -> Void
    let onTogglePrivacy: () -> Void

    var body: some View {
        let tx = motion.tiltX
        let ty = motion.tiltY
        let tiltEnergy = min(1.0, hypot(tx, ty))

        // Shift monochrome metallic tones dynamically as the phone tilts
        let highlightWhite = Color(white: 0.25 + tiltEnergy * 0.14)
        let midGraphite = Color(white: 0.08 + abs(tx) * 0.04)
        let deepObsidian = Color(white: 0.045 + abs(ty) * 0.03)
        let rimAngle = Angle.degrees(tx * 55.0 + ty * 35.0)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Личный счёт · UAH")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: 0x0B0C0E))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white))

                Button(action: onTapSetBalance) {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Баланс")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.11 + tiltEnergy * 0.06))
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: -9) {
                    Circle()
                        .fill(Color.white.opacity(0.24 + tiltEnergy * 0.08))
                        .frame(width: 22, height: 22)
                    Circle()
                        .fill(Color.white.opacity(0.14 + tiltEnergy * 0.06))
                        .frame(width: 22, height: 22)
                }
                .offset(x: tx * 4.0, y: ty * 3.0)
            }

            HStack(alignment: .bottom, spacing: 12) {
                Button(action: onTapSetBalance) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Общий баланс")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.66))

                        Text(hideBalance ? "₴ ••••••" : LedgerFormat.money(balance))
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .tracking(-1.0)
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .contentTransition(.numericText())
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: onTogglePrivacy) {
                    Image(systemName: hideBalance ? "eye.slash" : "eye")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 22)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)
                .padding(.top, 18)

            HStack {
                HStack(spacing: 6) {
                    Text("Доходы")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.6))
                    Text(hideBalance ? "••••" : LedgerFormat.signedMoney(income, isIncome: true))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(.white)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("Расходы")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.6))
                    Text(hideBalance ? "••••" : LedgerFormat.signedMoney(expense, isIncome: false))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(CarbonTheme.silver)
                }
            }
            .padding(.top, 13)
        }
        .padding(20)
        .background {
            ZStack {
                LinearGradient(
                    colors: [highlightWhite, deepObsidian, midGraphite],
                    startPoint: UnitPoint(x: 0.15 - tx * 0.25, y: 0.05 - ty * 0.25),
                    endPoint: UnitPoint(x: 0.85 + tx * 0.25, y: 0.95 + ty * 0.25)
                )

                // Moving metallic specular spotlight driven by accelerometer
                RadialGradient(
                    colors: [
                        Color.white.opacity(0.26 + tiltEnergy * 0.12),
                        Color(white: 0.72).opacity(0.10),
                        .clear
                    ],
                    center: UnitPoint(
                        x: min(0.95, max(0.05, 0.55 + tx * 0.42)),
                        y: min(0.95, max(0.05, 0.28 + ty * 0.42))
                    ),
                    startRadius: 8,
                    endRadius: 210
                )

                // Secondary subtle pearl reflection on opposite corner
                RadialGradient(
                    colors: [
                        Color(white: 0.80).opacity(0.14 + abs(ty) * 0.08),
                        .clear
                    ],
                    center: UnitPoint(
                        x: min(0.95, max(0.05, 0.20 - tx * 0.30)),
                        y: min(0.95, max(0.05, 0.90 - ty * 0.30))
                    ),
                    startRadius: 5,
                    endRadius: 150
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(
                    AngularGradient(
                        colors: [
                            .white.opacity(0.38),
                            .white.opacity(0.07),
                            .white.opacity(0.24),
                            .white.opacity(0.06),
                            .white.opacity(0.38)
                        ],
                        center: .center,
                        angle: rimAngle
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.65), radius: 22, x: -tx * 6, y: 14 - ty * 5)
        .rotation3DEffect(.degrees(tx * 7.5), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
        .rotation3DEffect(.degrees(-ty * 6.5), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    motion.applyManualDrag(dx: value.translation.width, dy: value.translation.height)
                }
                .onEnded { _ in
                    motion.resetManualDrag()
                }
        )
    }
}

// MARK: - Telegram-Style Interactive Bottom Dock (Flat & Borderless, Liquid Glass ONLY while moving)

struct TelegramLiquidDock: View {
    @Binding var selectedTab: AppTab
    let onQuickAdd: () -> Void

    @State private var isDragging: Bool = false
    @State private var dragBubbleX: CGFloat = 0
    @State private var isAnimatingMove: Bool = false
    @State private var moveResetTask: Task<Void, Never>?
    @State private var lastHapticTabIndex: Int = 0

    private let tabs = AppTab.allCases

    var body: some View {
        let showLiquidGlass = isDragging || isAnimatingMove

        HStack(spacing: 10) {
            GeometryReader { geo in
                let totalW = geo.size.width
                let pad: CGFloat = 5
                let innerW = max(1, totalW - pad * 2)
                let slotW = innerW / CGFloat(tabs.count)
                let restX = pad + CGFloat(selectedTab.rawValue) * slotW
                let bubbleX = isDragging ? dragBubbleX : restX

                ZStack(alignment: .leading) {
                    // Sliding Active Bubble: matte at rest, Liquid Glass ONLY while moving
                    ZStack {
                        if showLiquidGlass {
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color.white.opacity(0.38),
                                                    Color(white: 0.85).opacity(0.14),
                                                    Color.white.opacity(0.24)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [
                                                    Color.white.opacity(0.85),
                                                    Color.white.opacity(0.22),
                                                    Color.white.opacity(0.45)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            lineWidth: 1.2
                                        )
                                )
                                .shadow(color: Color.white.opacity(0.18), radius: 12, x: 0, y: 2)
                        } else {
                            Capsule()
                                .fill(CarbonTheme.dockBubbleRest)
                        }
                    }
                    .frame(width: slotW, height: geo.size.height - pad * 2)
                    .scaleEffect(
                        x: showLiquidGlass ? 1.11 : 1.0,
                        y: showLiquidGlass ? 0.91 : 1.0
                    )
                    .offset(x: bubbleX)
                    .animation(.spring(response: 0.36, dampingFraction: 0.72), value: selectedTab)
                    .animation(.easeOut(duration: 0.16), value: showLiquidGlass)

                    // Tab Buttons
                    HStack(spacing: 0) {
                        ForEach(tabs) { tab in
                            let isActive = selectedTab == tab
                            VStack(spacing: 2.5) {
                                Image(systemName: tab.symbolName)
                                    .font(.system(size: 16, weight: isActive ? .semibold : .regular))
                                    .scaleEffect(isActive ? 1.12 : 1.0)
                                    .offset(y: isActive ? -0.5 : 0)
                                Text(tab.title)
                                    .font(.system(size: 10, weight: isActive ? .semibold : .medium))
                            }
                            .foregroundColor(isActive ? .white : Color(hex: 0x828691))
                            .frame(width: slotW, height: geo.size.height)
                            .contentShape(Rectangle())
                            .animation(.spring(response: 0.32, dampingFraction: 0.68), value: selectedTab)
                        }
                    }
                    .padding(.horizontal, pad)
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                lastHapticTabIndex = selectedTab.rawValue
                            }
                            let rawX = value.location.x - slotW / 2
                            let minX = pad
                            let maxX = pad + CGFloat(tabs.count - 1) * slotW
                            // Soft rubber-band clamping at edges
                            if rawX < minX {
                                dragBubbleX = minX - (minX - rawX) * 0.18
                            } else if rawX > maxX {
                                dragBubbleX = maxX + (rawX - maxX) * 0.18
                            } else {
                                dragBubbleX = rawX
                            }

                            let hoveredIndex = max(0, min(tabs.count - 1, Int((value.location.x - pad) / slotW)))
                            if hoveredIndex != lastHapticTabIndex {
                                lastHapticTabIndex = hoveredIndex
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                if let hoveredTab = AppTab(rawValue: hoveredIndex) {
                                    withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) {
                                        selectedTab = hoveredTab
                                    }
                                }
                            }
                        }
                        .onEnded { value in
                            let tappedIndex = max(0, min(tabs.count - 1, Int((value.location.x - pad) / slotW)))
                            let targetTab = AppTab(rawValue: tappedIndex) ?? selectedTab
                            let changed = targetTab != selectedTab
                            if changed {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                                selectedTab = targetTab
                                isDragging = false
                            }
                            triggerFlightGlass()
                        }
                )
            }
            .frame(height: 62)
            // Flat solid #131418 — NO gradient, NO border
            .background(Capsule().fill(CarbonTheme.dockBase))
            .shadow(color: .black.opacity(0.75), radius: 18, x: 0, y: 10)

            // Separate flat circular "+" FAB — NO gradient, NO border
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onQuickAdd()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 62, height: 62)
                    .background(Circle().fill(CarbonTheme.dockBase))
                    .shadow(color: .black.opacity(0.75), radius: 18, x: 0, y: 10)
            }
            .buttonStyle(ScalePressButtonStyle())
        }
        .padding(.horizontal, 14)
        .onChange(of: selectedTab) { _ in
            if !isDragging {
                triggerFlightGlass()
            }
        }
    }

    private func triggerFlightGlass() {
        moveResetTask?.cancel()
        isAnimatingMove = true
        moveResetTask = Task {
            try? await Task.sleep(nanoseconds: 390_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                isAnimatingMove = false
            }
        }
    }
}

// MARK: - Segmented Control with Motion-Only Glass Thumb

struct MotionGlassSegmentedControl<Option: Hashable>: View {
    let options: [(title: String, value: Option)]
    @Binding var selection: Option

    @State private var isMoving: Bool = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        let selectedIndex = max(0, options.firstIndex(where: { $0.value == selection }) ?? 0)

        GeometryReader { geo in
            let pad: CGFloat = 4
            let slotW = max(1, (geo.size.width - pad * 2) / CGFloat(max(1, options.count)))

            ZStack(alignment: .leading) {
                ZStack {
                    if isMoving {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [.white.opacity(0.92), Color(white: 0.85).opacity(0.68)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            )
                            .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
                            .shadow(color: .white.opacity(0.24), radius: 10)
                    } else {
                        Capsule().fill(CarbonTheme.primaryWhite)
                    }
                }
                .frame(width: slotW, height: geo.size.height - pad * 2)
                .scaleEffect(x: isMoving ? 1.07 : 1.0, y: isMoving ? 0.93 : 1.0)
                .offset(x: pad + CGFloat(selectedIndex) * slotW)
                .animation(.spring(response: 0.35, dampingFraction: 0.74), value: selectedIndex)

                HStack(spacing: 0) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        let active = option.value == selection
                        Button {
                            guard option.value != selection else { return }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.74)) {
                                selection = option.value
                            }
                            triggerMove()
                        } label: {
                            Text(option.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(active ? CarbonTheme.canvas : CarbonTheme.muted)
                                .frame(width: slotW, height: geo.size.height)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, pad)
            }
        }
        .frame(height: 44)
        .background(
            Capsule()
                .fill(CarbonTheme.surface)
                .overlay(Capsule().strokeBorder(CarbonTheme.border, lineWidth: 1))
        )
    }

    private func triggerMove() {
        resetTask?.cancel()
        isMoving = true
        resetTask = Task {
            try? await Task.sleep(nanoseconds: 360_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) {
                isMoving = false
            }
        }
    }
}

// MARK: - Shared Helpers

struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct TransactionRowView: View {
    let item: TransactionItem
    let hideBalance: Bool
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: LedgerFormat.categorySymbol(item.category, type: item.type))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(CarbonTheme.surface)
                        .overlay(Circle().strokeBorder(CarbonTheme.border, lineWidth: 1))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text("\(item.category) · \(LedgerFormat.displayDate(item.date))")
                    .font(.system(size: 11.5))
                    .foregroundColor(CarbonTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(hideBalance ? "••••" : LedgerFormat.signedMoney(item.amount, isIncome: item.type == .income))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(item.type == .income ? .white : CarbonTheme.silver)

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(CarbonTheme.muted)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }
}
