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

// MARK: - Metal-Composited Accelerometer Hero Card (120Hz Isolated)

private struct CarbonMetallicBackground: View {
    let tx: Double
    let ty: Double

    var body: some View {
        let tiltEnergy = min(1.0, hypot(tx, ty))
        let highlightWhite = Color(white: 0.23 + tiltEnergy * 0.11)
        let midGraphite = Color(white: 0.08 + abs(tx) * 0.03)
        let deepObsidian = Color(white: 0.045 + abs(ty) * 0.025)

        ZStack {
            LinearGradient(
                colors: [highlightWhite, deepObsidian, midGraphite],
                startPoint: UnitPoint(x: 0.16 - tx * 0.16, y: 0.06 - ty * 0.16),
                endPoint: UnitPoint(x: 0.84 + tx * 0.16, y: 0.94 + ty * 0.16)
            )

            RadialGradient(
                colors: [
                    Color.white.opacity(0.22 + tiltEnergy * 0.10),
                    Color(white: 0.72).opacity(0.08),
                    .clear
                ],
                center: UnitPoint(
                    x: min(0.92, max(0.08, 0.54 + tx * 0.24)),
                    y: min(0.92, max(0.08, 0.30 + ty * 0.22))
                ),
                startRadius: 8,
                endRadius: 210
            )

            RadialGradient(
                colors: [
                    Color(white: 0.80).opacity(0.11 + abs(ty) * 0.06),
                    .clear
                ],
                center: UnitPoint(
                    x: min(0.92, max(0.08, 0.22 - tx * 0.18)),
                    y: min(0.92, max(0.08, 0.88 - ty * 0.16))
                ),
                startRadius: 5,
                endRadius: 150
            )
        }
        .drawingGroup(opaque: true)
    }
}

struct CarbonMotionHeroCard: View {
    let balance: Double
    let income: Double
    let expense: Double
    let hideBalance: Bool
    let isMotionActive: Bool
    let onTapSetBalance: () -> Void
    let onTogglePrivacy: () -> Void

    @StateObject private var motion = MotionTiltManager()

    var body: some View {
        let tx = motion.tiltX
        let ty = motion.tiltY
        let tiltEnergy = min(1.0, hypot(tx, ty))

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
                            .fill(Color.white.opacity(0.11 + tiltEnergy * 0.05))
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: -9) {
                    Circle()
                        .fill(Color.white.opacity(0.24 + tiltEnergy * 0.06))
                        .frame(width: 22, height: 22)
                    Circle()
                        .fill(Color.white.opacity(0.14 + tiltEnergy * 0.04))
                        .frame(width: 22, height: 22)
                }
                .offset(x: tx * 1.8, y: ty * 1.4)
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
        .background(CarbonMetallicBackground(tx: tx, ty: ty))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.30),
                            .white.opacity(0.08),
                            .white.opacity(0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 14, x: 0, y: 10)
        .rotation3DEffect(.degrees(tx * 2.6), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
        .rotation3DEffect(.degrees(-ty * 2.2), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    motion.applyManualDrag(dx: value.translation.width, dy: value.translation.height)
                }
                .onEnded { _ in
                    motion.resetManualDrag()
                }
        )
        .onAppear {
            if isMotionActive { motion.start() }
        }
        .onDisappear {
            motion.stop()
        }
        .onChange(of: isMotionActive) { active in
            if active { motion.start() } else { motion.stop() }
        }
    }
}

// MARK: - Telegram-Style Interactive Bottom Dock (Flat & Borderless, Plump Liquid Glass ONLY while moving)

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
                    // Sliding Active Bubble: permanently mounted layers (zero-hitch 120Hz fade, plump non-squished lens)
                    ZStack {
                        Capsule()
                            .fill(CarbonTheme.dockBubbleRest)
                            .opacity(showLiquidGlass ? 0.15 : 1.0)

                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.white.opacity(0.36),
                                                Color(white: 0.88).opacity(0.14),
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
                                                Color.white.opacity(0.24),
                                                Color.white.opacity(0.45)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 1.1
                                    )
                            )
                            .shadow(color: Color.white.opacity(0.16), radius: 10, x: 0, y: 1)
                            .opacity(showLiquidGlass ? 1.0 : 0.0)
                    }
                    .frame(width: slotW, height: geo.size.height - pad * 2)
                    .scaleEffect(
                        x: showLiquidGlass ? 1.03 : 1.0,
                        y: showLiquidGlass ? 1.06 : 1.0
                    )
                    .offset(x: bubbleX)
                    .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.78, blendDuration: 0.12), value: selectedTab)
                    .animation(.easeOut(duration: 0.14), value: showLiquidGlass)

                    // Tab Buttons
                    HStack(spacing: 0) {
                        ForEach(tabs) { tab in
                            let isActive = selectedTab == tab
                            VStack(spacing: 2.5) {
                                Image(systemName: tab.symbolName)
                                    .font(.system(size: 16, weight: isActive ? .semibold : .regular))
                                    .scaleEffect(isActive ? 1.08 : 1.0)
                                Text(tab.title)
                                    .font(.system(size: 10, weight: isActive ? .semibold : .medium))
                            }
                            .foregroundColor(isActive ? .white : Color(hex: 0x828691))
                            .frame(width: slotW, height: geo.size.height)
                            .contentShape(Rectangle())
                            .animation(.interactiveSpring(response: 0.28, dampingFraction: 0.76), value: selectedTab)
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
                                    selectedTab = hoveredTab
                                }
                            }
                        }
                        .onEnded { value in
                            let tappedIndex = max(0, min(tabs.count - 1, Int((value.location.x - pad) / slotW)))
                            let targetTab = AppTab(rawValue: tappedIndex) ?? selectedTab
                            if targetTab != selectedTab {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            withAnimation(.interactiveSpring(response: 0.30, dampingFraction: 0.78, blendDuration: 0.12)) {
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
            .shadow(color: .black.opacity(0.70), radius: 14, x: 0, y: 8)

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
                    .shadow(color: .black.opacity(0.70), radius: 14, x: 0, y: 8)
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
            try? await Task.sleep(nanoseconds: 340_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.14)) {
                isAnimatingMove = false
            }
        }
    }
}

// MARK: - Segmented Control with Smooth Non-Squished Glass Thumb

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
                    Capsule()
                        .fill(CarbonTheme.primaryWhite)
                        .opacity(isMoving ? 0.25 : 1.0)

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
                        .shadow(color: .white.opacity(0.22), radius: 8)
                        .opacity(isMoving ? 1.0 : 0.0)
                }
                .frame(width: slotW, height: geo.size.height - pad * 2)
                .scaleEffect(x: isMoving ? 1.02 : 1.0, y: isMoving ? 1.03 : 1.0)
                .offset(x: pad + CGFloat(selectedIndex) * slotW)
                .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.78), value: selectedIndex)
                .animation(.easeOut(duration: 0.14), value: isMoving)

                HStack(spacing: 0) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        let active = option.value == selection
                        Button {
                            guard option.value != selection else { return }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.interactiveSpring(response: 0.30, dampingFraction: 0.78)) {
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
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.14)) {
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
            .animation(.interactiveSpring(response: 0.20, dampingFraction: 0.72), value: configuration.isPressed)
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

struct UserAvatarView: View {
    let image: UIImage?
    let symbol: String?
    let fallbackURL: URL?
    let initial: String
    let size: CGFloat
    var showSyncDot: Bool = false
    var isSyncing: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            avatarCore
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))

            if showSyncDot {
                Circle()
                    .fill(isSyncing ? CarbonTheme.silver : Color.white)
                    .frame(width: max(9, size * 0.25), height: max(9, size * 0.25))
                    .overlay(Circle().strokeBorder(CarbonTheme.canvas, lineWidth: 1.5))
                    .opacity(isSyncing ? 0.65 : 1.0)
                    .animation(.easeInOut(duration: 0.25), value: isSyncing)
            }
        }
    }

    @ViewBuilder
    private var avatarCore: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else if let symbol, !symbol.isEmpty {
            ZStack {
                graphiteBackground
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundColor(.white)
            }
        } else if let fallbackURL {
            AsyncImage(url: fallbackURL) { phase in
                switch phase {
                case .success(let remoteImage):
                    remoteImage
                        .resizable()
                        .scaledToFill()
                default:
                    monogramView
                }
            }
        } else {
            monogramView
        }
    }

    private var monogramView: some View {
        ZStack {
            graphiteBackground
            Text(initial)
                .font(.system(size: size * 0.37, weight: .bold))
                .foregroundColor(.white)
        }
    }

    private var graphiteBackground: some View {
        LinearGradient(
            colors: [Color(hex: 0x32353D), Color(hex: 0x16171B)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
