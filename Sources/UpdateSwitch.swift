import SwiftUI

// 纯 Command Line Tools 环境不含 SwiftUIMacros 插件，通过类型别名回退到属性包装器形式
private typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct UpdateSwitch: App {
    var body: some Scene {
        Window("更新开关", id: "switch-console") {
            SwitchConsoleView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

enum ApplyingOperation: Equatable {
    case disablingUpdates
    case restoringUpdates
}

private enum WorkPhase: Equatable {
    case idle
    case reloading
    case applying(ApplyingOperation)
}

private struct FeedbackNote: Equatable {
    let text: String
    let isWarning: Bool
}

struct SwitchConsoleView: View {
    @ViewState private var snapshot: ControlSnapshot?
    @ViewState private var phase: WorkPhase
    @ViewState private var feedback: FeedbackNote?
    @ViewState private var errorAlert: String?
    @ViewState private var showScopeInfo = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let skipInitialLoad: Bool

    init(
        initialSnapshot: ControlSnapshot? = nil,
        initialApplying: ApplyingOperation? = nil,
        skipInitialLoad: Bool = false
    ) {
        _snapshot = ViewState(initialValue: initialSnapshot)
        _phase = ViewState(initialValue: initialApplying.map { .applying($0) } ?? .idle)
        self.skipInitialLoad = skipInitialLoad
    }

    private var isDark: Bool { colorScheme == .dark }

    private var applyingOperation: ApplyingOperation? {
        if case let .applying(operation) = phase { return operation }
        return nil
    }

    private var isBusy: Bool { applyingOperation != nil }

    private var switchState: UpdateSwitchState { snapshot?.switchState ?? .unavailable }

    private var canToggleMainSwitch: Bool {
        guard phase == .idle else { return false }
        guard let snapshot else { return true }
        if snapshot.restrictionsSet && !snapshot.hasBackup { return false }
        return true
    }

    // 阳极氧化金属机身与语义色票
    private var primaryInk: Color {
        isDark ? Color(red: 0.94, green: 0.95, blue: 0.97) : Color(red: 0.09, green: 0.11, blue: 0.15)
    }

    private var secondaryInk: Color {
        isDark ? Color(red: 0.56, green: 0.59, blue: 0.65) : Color(red: 0.42, green: 0.45, blue: 0.52)
    }

    private var tertiaryInk: Color {
        isDark ? Color(red: 0.42, green: 0.45, blue: 0.51) : Color(red: 0.54, green: 0.57, blue: 0.63)
    }

    /// 未限制更新时的蓝色
    private var activeBlue: Color {
        isDark ? Color(red: 0.34, green: 0.72, blue: 1.0) : Color(red: 0.10, green: 0.44, blue: 0.88)
    }

    /// 系统更新处于「已关闭（受控）」时的沉稳翡翠绿指示色
    private var safeEmerald: Color {
        isDark ? Color(red: 0.30, green: 0.80, blue: 0.60) : Color(red: 0.11, green: 0.56, blue: 0.38)
    }

    /// 部分未同步与警示色
    private var cautionAmber: Color {
        isDark ? Color(red: 0.94, green: 0.68, blue: 0.32) : Color(red: 0.78, green: 0.44, blue: 0.06)
    }

    private var recessedPlateFill: Color {
        isDark ? Color(red: 0.105, green: 0.116, blue: 0.142) : Color.white.opacity(0.86)
    }

    private var hairlineStroke: Color {
        isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.065)
    }

    private var macOSVersionLabel: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    private var headingText: String {
        if let applyingOperation {
            return applyingOperation == .disablingUpdates ? "正在限制系统更新" : "正在恢复原有设置"
        }
        switch switchState {
        case .updatesOff: return snapshot?.restrictedTitle ?? "无法读取偏好"
        case .updatesOn: return snapshot?.unrestrictedTitle ?? "无法读取偏好"
        case .partial: return "部分设置未同步"
        case .unavailable: return "无法读取偏好"
        }
    }

    private var subtitleText: String {
        if isBusy { return "请在系统弹窗中完成验证" }
        if let feedback { return feedback.text }
        guard let snapshot else { return "点击开关重新读取设置" }
        switch switchState {
        case .updatesOff:
            return snapshot.restrictedSubtitle
        case .updatesOn:
            return snapshot.unrestrictedSubtitle
        case .partial:
            return "可一键补全或恢复原设置"
        case .unavailable:
            return "点击开关重新读取设置"
        }
    }

    private var subtitleColor: Color {
        if snapshot?.servicePending == true && !isBusy { return cautionAmber }
        if let feedback, !isBusy {
            return feedback.isWarning ? cautionAmber : safeEmerald
        }
        return secondaryInk
    }

    private var safeAreaContentHeight: CGFloat {
        let base: CGFloat = 557
        let extraForPartial: CGFloat = (switchState == .partial && snapshot?.hasBackup == true) ? 34 : 0
        return base + extraForPartial
    }

    var body: some View {
        VStack(spacing: 0) {
            topPlateBar
                .padding(.top, 10)
                .padding(.horizontal, 16)

            masterSwitchDeck
                .padding(.top, 14)
                .padding(.horizontal, 20)

            specificationSection
                .padding(.top, 20)
                .padding(.horizontal, 18)

            Spacer(minLength: 10)

            footerPlateBar
                .padding(.bottom, 14)
                .padding(.horizontal, 20)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(width: 376, height: safeAreaContentHeight)
        .background { chassisBackdrop }
        .onAppear {
            if !skipInitialLoad {
                reloadSnapshot(clearFeedbackOnUnchanged: false)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && phase == .idle && !skipInitialLoad {
                reloadSnapshot(clearFeedbackOnUnchanged: false)
            }
        }
        .alert("更新开关", isPresented: Binding(get: { errorAlert != nil }, set: { if !$0 { errorAlert = nil } })) {
            Button("好") { errorAlert = nil }
        } message: {
            Text(errorAlert ?? "")
        }
    }

    // MARK: - 阳极氧化钛金属机身底板

    private var chassisBackdrop: some View {
        ZStack {
            HardwareWindowBackdrop()

            LinearGradient(
                colors: isDark
                    ? [
                        Color(red: 0.115, green: 0.128, blue: 0.158).opacity(0.94),
                        Color(red: 0.082, green: 0.090, blue: 0.114).opacity(0.96),
                        Color(red: 0.065, green: 0.072, blue: 0.092).opacity(0.98)
                    ]
                    : [
                        Color(red: 0.952, green: 0.958, blue: 0.970).opacity(0.93),
                        Color(red: 0.922, green: 0.930, blue: 0.946).opacity(0.95)
                    ],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    Color.white.opacity(isDark ? 0.055 : 0.45),
                    .clear
                ],
                center: UnitPoint(x: 0.5, y: 0.0),
                startRadius: 10,
                endRadius: 230
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - 顶部极简机身铭牌栏

    private var topPlateBar: some View {
        HStack(spacing: 6) {
            Spacer()

            Text(macOSVersionLabel)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(tertiaryInk)

            Button {
                reloadSnapshot(clearFeedbackOnUnchanged: true)
            } label: {
                VectorIcon(name: "refresh", size: 12)
                    .foregroundStyle(secondaryInk)
                    .rotationEffect(.degrees(phase == .reloading ? 180 : 0))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: phase == .reloading)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(GhostIconButtonStyle(isDark: isDark))
            .disabled(phase != .idle)
            .help("重新读取系统与账户设置")
            .accessibilityLabel("刷新状态")
        }
        .frame(height: 24)
    }

    // MARK: - 更新开关

    private var masterSwitchDeck: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                panelSideIndicator(
                    label: "关",
                    isSelected: switchState == .updatesOff,
                    activeColor: safeEmerald,
                    alignment: .trailing
                )

                HardwareMasterSwitch(
                    state: switchState,
                    isBusy: isBusy,
                    isLockedExternal: switchState == .updatesOff && snapshot?.hasBackup == false,
                    isEnabled: canToggleMainSwitch,
                    isDark: isDark,
                    reduceMotion: reduceMotion
                ) {
                    toggleRestrictions()
                }

                panelSideIndicator(
                    label: "开",
                    isSelected: switchState == .updatesOn,
                    activeColor: activeBlue,
                    alignment: .leading
                )
            }

            Text(headingText)
                .font(.system(size: 18, weight: .semibold))
                .tracking(0.2)
                .foregroundStyle(primaryInk)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)

            Text(subtitleText)
                .font(.system(size: 12, weight: feedback != nil && !isBusy ? .medium : .regular))
                .foregroundStyle(subtitleColor)
                .multilineTextAlignment(.center)
                .padding(.top, 5)
                .padding(.horizontal, 12)
                .lineLimit(1)

            if switchState == .partial, let snapshot, snapshot.hasBackup {
                HStack(spacing: 8) {
                    Button("恢复原设置") {
                        applyChange(restoring: true)
                    }
                    .buttonStyle(CompactActionButtonStyle(prominent: false, isDark: isDark))

                    Button("补全限制") {
                        applyChange(restoring: false)
                    }
                    .buttonStyle(CompactActionButtonStyle(prominent: true, isDark: isDark))
                }
                .disabled(phase != .idle)
                .padding(.top, 12)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: switchState)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: feedback)
    }

    private func panelSideIndicator(
        label: String,
        isSelected: Bool,
        activeColor: Color,
        alignment: HorizontalAlignment
    ) -> some View {
        HStack(spacing: 6) {
            if alignment == .leading {
                Circle()
                    .fill(isSelected ? activeColor : tertiaryInk.opacity(0.24))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: isSelected ? activeColor.opacity(isDark ? 0.75 : 0.45) : .clear, radius: 4)
            }

            Text(label)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? primaryInk : tertiaryInk.opacity(0.70))

            if alignment == .trailing {
                Circle()
                    .fill(isSelected ? activeColor : tertiaryInk.opacity(0.24))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: isSelected ? activeColor.opacity(isDark ? 0.75 : 0.45) : .clear, radius: 4)
            }
        }
        .frame(width: 44, alignment: alignment == .trailing ? .trailing : .leading)
    }

    private func toggleRestrictions() {
        guard phase == .idle else { return }
        guard let snapshot else {
            reloadSnapshot(clearFeedbackOnUnchanged: true)
            return
        }
        if snapshot.restrictionsSet {
            guard snapshot.hasBackup else { return }
            applyChange(restoring: true)
        } else {
            applyChange(restoring: false)
        }
    }

    // MARK: - 原生内嵌精密规格清单

    private var specificationSection: some View {
        VStack(spacing: 10) {
            if let snapshot {
                specificationGroup(
                    title: "系统设置",
                    badge: "\(snapshot.systemDisabledCount)/\(snapshot.systemItems.count)",
                    isAllClosed: snapshot.systemDisabledCount == snapshot.systemItems.count,
                    items: snapshot.systemItems
                )

                specificationGroup(
                    title: "当前账户",
                    badge: "\(snapshot.accountDisabledCount)/2",
                    isAllClosed: snapshot.accountDisabledCount == 2,
                    items: snapshot.accountItems
                )
            } else {
                VStack(spacing: 8) {
                    Text("未能读取系统或账户偏好文件")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(primaryInk)
                    Text("请点击上方开关或右上角按钮重新读取")
                        .font(.system(size: 11.5))
                        .foregroundStyle(secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .background(recessedPlateFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(hairlineStroke, lineWidth: 0.75)
                )
            }
        }
    }

    private func specificationGroup(
        title: String,
        badge: String,
        isAllClosed: Bool,
        items: [ProtectionItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(tertiaryInk)
                Spacer()
                if snapshot?.hasBackup == true {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isAllClosed ? safeEmerald.opacity(0.92) : tertiaryInk)
                }
            }
            .padding(.horizontal, 6)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    SpecificationRow(
                        item: item,
                        isPartialState: switchState == .partial || (item.id == updateServiceLabel && snapshot?.servicePending == true),
                        primaryInk: primaryInk,
                        secondaryInk: secondaryInk,
                        closedAccent: safeEmerald,
                        openWarningAccent: cautionAmber,
                        isDark: isDark
                    )
                    if index < items.count - 1 {
                        Rectangle()
                            .fill(hairlineStroke)
                            .frame(height: 0.5)
                            .padding(.leading, 36)
                    }
                }
            }
            .background(recessedPlateFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                isDark ? Color.white.opacity(0.03) : Color.black.opacity(0.09)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: Color.black.opacity(isDark ? 0.22 : 0.04), radius: isDark ? 6 : 3, y: 1)
        }
    }

    // MARK: - 底部极简信息栏

    private var footerPlateBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(snapshot?.hasBackup == true ? safeEmerald : tertiaryInk.opacity(0.45))
                    .frame(width: 5.5, height: 5.5)
                Text(snapshot?.hasBackup == true ? "原始快照已保存" : "未应用工具限制")
                    .font(.system(size: 11))
                    .foregroundStyle(tertiaryInk)
            }

            Spacer()

            Button {
                showScopeInfo.toggle()
            } label: {
                HStack(spacing: 4) {
                    VectorIcon(name: "info", size: 11.5)
                    Text("作用范围")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(secondaryInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .contentShape(Capsule())
            }
            .buttonStyle(GhostCapsuleButtonStyle(isDark: isDark))
            .popover(isPresented: $showScopeInfo, arrowEdge: .bottom) {
                scopePopoverContent
            }
        }
    }

    private var scopePopoverContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("作用范围与恢复说明")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(primaryInk)

            VStack(alignment: .leading, spacing: 6) {
                scopeNote("限制自动更新、入口和提醒，停用主更新服务。服务仍加载时，请重启 Mac 后在此复查。")
                scopeNote("只在 hosts 中追加更新域名。代理下载、离线安装和恢复模式仍可能可用。")
                scopeNote("可能影响安全补丁和命令行工具。恢复时移除本工具的规则，还原原有偏好。")
                scopeNote("不读写小火箭配置，不修改代理、VPN 或 DNS 服务器。不驻留、不自启、无定时任务。")
                scopeNote("若服务仍处于加载状态，终端可能继续更新。已安排的安装不会被取消。离开软件更新页后红点才可能刷新。")
            }
        }
        .padding(14)
        .frame(width: 288)
    }

    private func scopeNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("·")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(activeBlue)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
        }
    }

    // MARK: - 后台异步状态读取与管理员授权变更

    private func reloadSnapshot(clearFeedbackOnUnchanged: Bool) {
        guard phase == .idle else { return }
        phase = .reloading
        let previous = snapshot

        Task.detached(priority: .userInitiated) {
            do {
                let loaded = try ControlSnapshot(
                    preferences: UpdatePreferences(),
                    account: AccountSettings()
                )
                await MainActor.run {
                    if loaded != previous || clearFeedbackOnUnchanged {
                        feedback = nil
                    }
                    snapshot = loaded
                    phase = .idle
                }
            } catch {
                await MainActor.run {
                    snapshot = nil
                    phase = .idle
                    errorAlert = error.localizedDescription
                }
            }
        }
    }

    private func applyChange(restoring: Bool) {
        guard phase == .idle, let before = snapshot else { return }
        phase = .applying(restoring ? .restoringUpdates : .disablingUpdates)
        feedback = nil

        Task.detached(priority: .userInitiated) {
            do {
                let live = try ControlSnapshot(
                    preferences: UpdatePreferences(),
                    account: AccountSettings()
                )
                guard live == before else {
                    await MainActor.run {
                        snapshot = live
                        phase = .idle
                        errorAlert = "系统设置刚刚发生变化，已自动刷新，请确认后重试。"
                    }
                    return
                }

                if before.preferences.needsAuthorization(restoring: restoring) {
                    let shellCommands = try before.preferences.commands(restoring: restoring)
                    try executePrivilegedCommands(shellCommands)

                    let verifiedPreferences = try UpdatePreferences()
                    try before.preferences.verifyChange(verifiedPreferences, restoring: restoring)
                }

                try before.account.apply(restoring: restoring)
                let finalSnapshot = try ControlSnapshot(
                    preferences: UpdatePreferences(),
                    account: AccountSettings()
                )

                let notifyStatus = notify_post("com.apple.SoftwareUpdate.BadgingCountChanged")
                guard notifyStatus == 0 else {
                    await MainActor.run {
                        snapshot = finalSnapshot
                        phase = .idle
                        errorAlert = "偏好已保存，刷新角标失败（错误码 \(notifyStatus)）。请重新打开系统设置。"
                    }
                    return
                }

                await MainActor.run {
                    snapshot = finalSnapshot
                    phase = .idle
                    feedback = restoring && !finalSnapshot.servicePending ? FeedbackNote(text: "已还原原有设置", isWarning: false) : nil
                }
            } catch is CancellationError {
                await MainActor.run {
                    phase = .idle
                    feedback = FeedbackNote(text: "已取消授权，设置未变更", isWarning: true)
                }
            } catch {
                let failure = error.localizedDescription
                do {
                    let refreshed = try ControlSnapshot(preferences: UpdatePreferences(), account: AccountSettings())
                    await MainActor.run {
                        snapshot = refreshed
                        phase = .idle
                        errorAlert = failure
                    }
                } catch {
                    await MainActor.run {
                        snapshot = nil
                        phase = .idle
                        errorAlert = "\(failure)\n复查失败，\(error.localizedDescription)"
                    }
                }
            }
        }
    }
}

// MARK: - 实体 CNC 物理总闸（严格遵循左关 ○ / 右开 │ 国际标准与 Apple 交互直觉）

private struct HardwareMasterSwitch: View {
    let state: UpdateSwitchState
    let isBusy: Bool
    let isLockedExternal: Bool
    let isEnabled: Bool
    let isDark: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @ViewState private var isHovering = false
    @ViewState private var spinnerAngle: Double = 0

    private let outerWidth: CGFloat = 152
    private let outerHeight: CGFloat = 76
    private let trackWidth: CGFloat = 138
    private let trackHeight: CGFloat = 62
    private let knobSize: CGFloat = 50

    /// 左侧表示限制已生效，右侧表示使用原有设置，中间表示仍有未同步的限制。
    private var knobOffsetX: CGFloat {
        switch state {
        case .updatesOff, .unavailable:
            return -((trackWidth - knobSize) / 2 - 6)
        case .updatesOn:
            return (trackWidth - knobSize) / 2 - 6
        case .partial:
            return 0
        }
    }

    private var accessibilityLabelText: String {
        switch state {
        case .updatesOff: return "恢复原设置，保留原有的自动更新偏好"
        case .updatesOn: return "限制系统更新和提醒"
        case .partial: return "补全系统更新限制"
        case .unavailable: return "重新读取设置"
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                // 1. CNC 阳极氧化钛金属沉孔外框
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: isDark
                                ? [Color(red: 0.22, green: 0.24, blue: 0.29), Color(red: 0.10, green: 0.11, blue: 0.14), Color(red: 0.20, green: 0.23, blue: 0.28)]
                                : [Color(red: 0.78, green: 0.80, blue: 0.85), Color(red: 0.87, green: 0.89, blue: 0.93), Color.white],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: outerWidth, height: outerHeight)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isDark ? 0.24 : 0.92),
                                        Color.black.opacity(isDark ? 0.55 : 0.14)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: Color.black.opacity(isDark ? 0.52 : 0.14), radius: 13, y: 5)

                // 2. 光学玻璃内槽（全部内部光影与推钮严格裁剪在槽内）
                ZStack {
                    trackFill

                    // 槽体内凹景深顶影与底沿光学反光
                    Capsule()
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(state == .updatesOn ? 0.34 : (isDark ? 0.52 : 0.16)), location: 0.0),
                                    .init(color: .clear, location: 0.28),
                                    .init(color: .clear, location: 0.78),
                                    .init(color: Color.white.opacity(state == .updatesOn ? 0.36 : (isDark ? 0.08 : 0.45)), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    // 开启态：蓝宝石玻璃弧面高光
                    if state == .updatesOn {
                        Ellipse()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.white.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 96, height: 26)
                            .offset(x: -14, y: -16)
                            .blur(radius: 3)
                    }

                    // 国际标准 IEC / Apple 物理开关刻度（绝不混放冲突图标）：
                    // - 右侧开启（ON）：左槽亮起通电竖杠 │
                    // - 左侧关闭（OFF）：右槽呈现断开圆环 ○
                    HStack {
                        Capsule()
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 3.5, height: 18)
                            .shadow(color: Color(red: 0.03, green: 0.14, blue: 0.38).opacity(0.45), radius: 2, y: 1)
                            .opacity(state == .updatesOn ? 1 : 0)
                            .padding(.leading, 30)

                        Spacer()

                        Circle()
                            .strokeBorder(
                                isDark ? Color.white.opacity(0.28) : Color.black.opacity(0.26),
                                lineWidth: 2.8
                            )
                            .frame(width: 17, height: 17)
                            .opacity(state == .updatesOff ? 1 : 0)
                            .padding(.trailing, 24)
                    }

                    // 3. 阳极氧化微珠喷砂银白 3D 推钮
                    knobView
                        .offset(x: knobOffsetX)
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.80),
                            value: knobOffsetX
                        )
                }
                .frame(width: trackWidth, height: trackHeight)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(isDark ? 0.65 : 0.18),
                                    state == .updatesOn
                                        ? Color(red: 0.52, green: 0.84, blue: 1.0).opacity(0.58)
                                        : Color.white.opacity(isDark ? 0.14 : 0.75)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
            }
            .brightness(isHovering && isEnabled ? (isDark ? 0.04 : -0.015) : 0)
            .opacity(isEnabled || isBusy ? 1 : 0.76)
        }
        .buttonStyle(TactileSwitchButtonStyle())
        .disabled(!isEnabled)
        .onHover { isHovering = $0 }
        .onAppear {
            if isBusy && !reduceMotion { startSpinner() }
        }
        .onChange(of: isBusy) { _, busy in
            if busy && !reduceMotion {
                startSpinner()
            } else {
                spinnerAngle = 0
            }
        }
        .accessibilityLabel(accessibilityLabelText)
        .help(isLockedExternal ? "当前限制非本工具创建，暂无可恢复的原始备份" : accessibilityLabelText)
    }

    private func startSpinner() {
        spinnerAngle = 0
        withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) {
            spinnerAngle = 360
        }
    }

    @ViewBuilder
    private var trackFill: some View {
        switch state {
        case .updatesOn:
            // 未限制更新
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.07, green: 0.25, blue: 0.62),
                        Color(red: 0.13, green: 0.47, blue: 0.90),
                        Color(red: 0.26, green: 0.72, blue: 0.98)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.52, green: 0.88, blue: 1.0).opacity(0.50),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.34, y: 0.85),
                    startRadius: 4,
                    endRadius: 60
                )
            }
        case .updatesOff, .unavailable:
            // 系统更新关闭（OFF）：沉静熄灭的哑光暗钛凹槽
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.052, green: 0.058, blue: 0.076), Color(red: 0.090, green: 0.098, blue: 0.122)]
                    : [Color(red: 0.78, green: 0.80, blue: 0.85), Color(red: 0.84, green: 0.86, blue: 0.90)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .partial:
            LinearGradient(
                colors: [
                    Color(red: 0.44, green: 0.27, blue: 0.08),
                    Color(red: 0.70, green: 0.44, blue: 0.12)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var knobView: some View {
        ZStack {
            // 槽内柔和物理投影
            Circle()
                .fill(Color.black.opacity(state == .updatesOn ? 0.40 : (isDark ? 0.58 : 0.22)))
                .frame(width: knobSize, height: knobSize)
                .blur(radius: 4.5)
                .offset(x: state == .updatesOn ? -2 : 2, y: 3)

            // 阳极氧化微珠喷砂银白推钮主体
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.98, green: 0.99, blue: 1.0),
                            Color(red: 0.90, green: 0.92, blue: 0.95),
                            Color(red: 0.77, green: 0.80, blue: 0.85)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: knobSize, height: knobSize)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white, Color.white.opacity(0.35), Color.black.opacity(0.24)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.2
                        )
                )
                .overlay(
                    // 极克制的车削同心金属凹面质感（纯净高级，绝不与外部图标混淆）
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.black.opacity(0.055), Color.white.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: knobSize - 14, height: knobSize - 14)
                )

            // 中心状态呈现：等待授权时独立旋转细环；非忙碌时仅极简呈现
            if isBusy {
                ZStack {
                    Circle()
                        .stroke(Color(red: 0.16, green: 0.22, blue: 0.34).opacity(0.16), lineWidth: 2.4)
                    Circle()
                        .trim(from: 0, to: 0.30)
                        .stroke(
                            Color(red: 0.12, green: 0.38, blue: 0.82),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                        )
                        .rotationEffect(.degrees(spinnerAngle))
                }
                .frame(width: 20, height: 20)
            } else if state == .partial || state == .unavailable {
                VStack(spacing: 3) {
                    Capsule()
                        .fill(Color(red: 0.62, green: 0.32, blue: 0.04))
                        .frame(width: 3, height: 10.5)
                    Circle()
                        .fill(Color(red: 0.62, green: 0.32, blue: 0.04))
                        .frame(width: 3.4, height: 3.4)
                }
            } else if isLockedExternal {
                VectorIcon(name: "settings-lock", size: 16)
                    .foregroundStyle(Color(red: 0.28, green: 0.32, blue: 0.40))
            }
        }
    }
}

private struct TactileSwitchButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 原生规格清单单行组件

private struct SpecificationRow: View {
    let item: ProtectionItem
    let isPartialState: Bool
    let primaryInk: Color
    let secondaryInk: Color
    let closedAccent: Color
    let openWarningAccent: Color
    let isDark: Bool

    @ViewState private var isHovering = false

    private var statusColor: Color {
        if item.isDisabled { return closedAccent }
        return isPartialState ? openWarningAccent : secondaryInk
    }

    var body: some View {
        HStack(spacing: 10) {
            VectorIcon(name: item.icon, size: 13.5)
                .foregroundStyle(item.isDisabled ? primaryInk.opacity(0.82) : secondaryInk.opacity(0.75))
                .frame(width: 16)

            Text(item.title)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(primaryInk)

            Spacer(minLength: 8)

            Text(item.statusText)
                .font(.system(size: 12, weight: (item.isDisabled || isPartialState) ? .medium : .regular))
                .foregroundStyle(statusColor)
        }
        .padding(.horizontal, 12)
        .frame(height: 33)
        .background(
            isHovering
                ? (isDark ? Color.white.opacity(0.035) : Color.black.opacity(0.03))
                : Color.clear
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help("\(item.title)\n\(item.detailHint)")
    }
}

// MARK: - 极简克制次级按钮样式

private struct CompactActionButtonStyle: ButtonStyle {
    let prominent: Bool
    let isDark: Bool
    @ViewState private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(
                prominent
                    ? Color.white
                    : (isDark ? Color(red: 0.88, green: 0.90, blue: 0.94) : Color(red: 0.16, green: 0.19, blue: 0.25))
            )
            .padding(.horizontal, 13)
            .frame(height: 28)
            .background {
                Capsule()
                    .fill(
                        prominent
                            ? LinearGradient(
                                colors: [Color(red: 0.16, green: 0.50, blue: 0.94), Color(red: 0.10, green: 0.38, blue: 0.82)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            : LinearGradient(
                                colors: isDark
                                    ? [Color.white.opacity(0.10), Color.white.opacity(0.06)]
                                    : [Color.white, Color(red: 0.94, green: 0.95, blue: 0.97)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            prominent
                                ? Color.white.opacity(0.24)
                                : (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.10)),
                            lineWidth: 0.75
                        )
                    )
            }
            .brightness(isHovering ? (isDark ? 0.06 : -0.025) : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

private struct GhostIconButtonStyle: ButtonStyle {
    let isDark: Bool
    @ViewState private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                (isDark ? Color.white : Color.black).opacity(configuration.isPressed ? 0.12 : (isHovering ? 0.07 : 0)),
                in: Circle()
            )
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

private struct GhostCapsuleButtonStyle: ButtonStyle {
    let isDark: Bool
    @ViewState private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                (isDark ? Color.white : Color.black).opacity(configuration.isPressed ? 0.12 : (isHovering ? 0.06 : 0)),
                in: Capsule()
            )
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}
