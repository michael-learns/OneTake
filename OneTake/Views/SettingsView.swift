import AppKit
import SwiftUI

// MARK: - Window Configurator

private struct WindowTransparencyConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - App Tab

enum AppTab: String, CaseIterable, Identifiable {
    case record, settings
    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
}

// MARK: - SettingsView

struct SettingsView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: AppTab = .record

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if selectedTab == .record {
                    RecordTab()
                        .environmentObject(appState)
                        .transition(.opacity)
                }
                if selectedTab == .settings {
                    SettingsTabView()
                        .environmentObject(appState)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.12), value: selectedTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            TerminalTabBar(selection: $selectedTab)
        }
        .background(Color.appBackground)
        .preferredColorScheme(.light)
        .background(
            WindowTransparencyConfigurator().frame(width: 0, height: 0),
            alignment: .topLeading
        )
        .onAppear {
            appState.refreshMicrophones()
            appState.installMainWindowPresenter { [weak appState] section in
                appState?.selectedAppSection = section
                openWindow(id: "main-window", value: "main")
            }
        }
        .onChange(of: appState.selectedAppSection) { _, section in
            withAnimation(.easeInOut(duration: 0.12)) {
                switch section {
                case .permissions: selectedTab = .settings
                case .recording:   selectedTab = .record
                default:           selectedTab = .settings
                }
            }
        }
    }
}

// MARK: - Terminal Tab Bar

struct TerminalTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                tabButton(for: tab)
                if tab != AppTab.allCases.last {
                    TerminalVDivider()
                }
            }
        }
        .frame(height: 44)
        .overlay(alignment: .top) {
            TerminalDivider()
        }
        .background(Color.appBackground)
    }

    private func tabButton(for tab: AppTab) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.12)) { selection = tab }
        } label: {
            Text(tab.title)
                .font(.system(size: 12, weight: selection == tab ? .semibold : .regular, design: .monospaced))
                .tracking(2.0)
                .foregroundStyle(selection == tab ? Color.appTextPrimary : Color.appTextPrimary.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.12), value: selection)
    }
}

// MARK: - Record Tab

private struct RecordTab: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 32)
                .padding(.bottom, 16)

            grid
                .padding(.horizontal, 20)

            if !appState.visiblePostProcessingJobs.isEmpty {
                processingPanel
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ONETAKE")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .tracking(3.0)
                    .foregroundStyle(Color.appTextPrimary)
                Text(appState.statusMessage.uppercased())
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(0.3)
                    .foregroundStyle(Color.appTextTertiary)
                    .lineLimit(1)
            }

            Spacer()

            Text(statusBadgeTitle)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(statusBadgeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .overlay {
                    Rectangle().stroke(Color.appDivider, lineWidth: 1).allowsHitTesting(false)
                }
        }
    }

    // MARK: Grid

    private var grid: some View {
        VStack(spacing: 0) {
            // Row 1: Source | Preset
            HStack(spacing: 0) {
                sourceCell
                TerminalVDivider()
                presetCell
            }

            TerminalDivider()

            // Row 3: Input toggle cells
            HStack(spacing: 0) {
                inputCell(
                    label: "CAMERA",
                    isOn: appState.cameraEnabled,
                    isDisabled: false
                ) { appState.toggleCamera() }

                TerminalVDivider()

                inputCell(
                    label: "MIC",
                    isOn: appState.microphoneEnabled,
                    isDisabled: false
                ) { appState.toggleMicrophone() }

                TerminalVDivider()

                inputCell(
                    label: "AUDIO",
                    isOn: appState.systemAudioEnabled,
                    isDisabled: appState.recordingState.isActivelyRecording
                ) { appState.systemAudioEnabled.toggle() }

                TerminalVDivider()

                inputCell(
                    label: "BORDER",
                    isOn: appState.cameraLayout.showsBorder,
                    isDisabled: false
                ) { appState.toggleCameraBorder() }
            }

            TerminalDivider()

            // Row 4: Record button
            Button(recordTitle) { appState.toggleRecording() }
                .buttonStyle(TerminalRecordButtonStyle(
                    isRecording: appState.recordingState.isActivelyRecording
                ))
        }
        .overlay {
            Rectangle().stroke(Color.appDivider, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var processingPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text("BACKGROUND PROCESSING")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(2.0)
                    .foregroundStyle(Color.appTextTertiary)
                Spacer()
                Text("\(appState.activePostProcessingJobs.count) ACTIVE")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.appTextSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            TerminalDivider()

            HStack {
                Text("RECORDINGS ARE SAVED IMMEDIATELY. COMPRESSION CONTINUES WHILE YOU KEEP USING ONETAKE.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.appTextTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            TerminalDivider()

            ForEach(Array(appState.visiblePostProcessingJobs.enumerated()), id: \.element.id) { index, job in
                processingJobRow(job)
                if index < appState.visiblePostProcessingJobs.count - 1 {
                    TerminalDivider()
                }
            }
        }
        .overlay {
            Rectangle().stroke(Color.appDivider, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func processingJobRow(_ job: RecordingPostProcessingJob) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Group {
                if case .optimizing = job.state {
                    ProgressView().controlSize(.small)
                } else {
                    Circle()
                        .fill(jobStateColor(job.state))
                        .frame(width: 8, height: 8)
                }
            }
            .frame(width: 14)

            VStack(alignment: .leading, spacing: 3) {
                Text(job.displayName.uppercased())
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.appTextPrimary)
                    .lineLimit(1)
                Text("\(job.state.title) · \(job.progressText)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.appTextTertiary)

                if let detailText = job.detailText {
                    Text(detailText.uppercased())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.appTextTertiary.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if case .optimizing = job.state {
                    ProgressView(value: job.progress, total: 1)
                        .controlSize(.small)
                        .tint(Color.appTextPrimary)
                        .padding(.top, 2)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var statusBadgeTitle: String {
        if appState.recordingState.isActivelyRecording {
            return "● RECORDING"
        }
        if appState.hasActivePostProcessingJobs {
            return "● PROCESSING"
        }
        return "● READY"
    }

    private var statusBadgeColor: Color {
        if appState.recordingState.isActivelyRecording {
            return Color.appBrand
        }
        if appState.hasActivePostProcessingJobs {
            return Color.appTextPrimary
        }
        return Color.appTextTertiary
    }

    private func jobStateColor(_ state: RecordingPostProcessingState) -> Color {
        switch state {
        case .optimizing:
            return Color.appTextPrimary
        case .completed:
            return .green
        case .failed:
            return Color.appBrand
        }
    }

    // MARK: Source Cell

    private var sourceCell: some View {
        VStack(alignment: .leading, spacing: 8) {
            GridCellLabel(text: "SOURCE")
            HStack(spacing: 6) {
                Picker("Source", selection: $appState.selectedTargetID) {
                    if appState.availableTargets.isEmpty {
                        Text("NO SOURCE").tag(Optional<String>.none)
                    } else {
                        ForEach(appState.availableTargets) { t in
                            Text(t.title.uppercased()).tag(Optional(t.id))
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Button {
                    Task { await appState.refreshSources() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.appTextTertiary)
                }
                .buttonStyle(.plain)
                .help("REFRESH SOURCES")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Preset Cell

    private var presetCell: some View {
        VStack(alignment: .leading, spacing: 8) {
            GridCellLabel(text: "PRESET")
            Picker("Preset", selection: $appState.exportPreset) {
                ForEach(ExportPreset.allCases) { preset in
                    Text(preset.title.uppercased()).tag(preset)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(appState.recordingState.isActivelyRecording)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Input Cell

    private func inputCell(
        label: String,
        isOn: Bool,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let active = isOn && !isDisabled
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                GridCellLabel(text: label)
                Spacer()
                Text(active ? "●" : "○")
                    .font(.system(size: 22, design: .monospaced))
                    .foregroundStyle(active ? Color.appTextPrimary : Color.appTextPrimary.opacity(0.40))
                    .padding(.bottom, 4)
                Text(active ? "ON" : "OFF")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(active ? Color.appTextPrimary : Color.appTextPrimary.opacity(0.40))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalCellButtonStyle())
        .disabled(isDisabled)
        .animation(.easeInOut(duration: 0.12), value: isOn)
    }

    // MARK: Computed

    private var recordTitle: String {
        switch appState.recordingState {
        case .idle, .failed:        return "START RECORDING"
        case .countdown:            return "CANCEL COUNTDOWN"
        case .recording, .stopping: return "STOP RECORDING"
        }
    }
}

// MARK: - Settings Tab

private struct SettingsTabView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showPermissions = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                audioSection
                microphoneSection
                shortcutsSection
                storageSection
                permissionsSection
                quitSection
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 20)
        }
        .sheet(isPresented: $showPermissions) {
            PermissionsSheet().environmentObject(appState)
        }
    }

    // MARK: Audio

    private var audioSection: some View {
        TerminalSection(title: "AUDIO") {
            terminalToggleRow(
                label: "SYSTEM AUDIO",
                isOn: appState.systemAudioEnabled,
                isDisabled: appState.recordingState.isActivelyRecording
            ) { appState.systemAudioEnabled.toggle() }

            TerminalDivider()

            HStack {
                Text("SCOPE")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Color.appTextPrimary)
                Spacer()
                Picker("Scope", selection: Binding(
                    get: { appState.systemAudioCaptureMode },
                    set: { appState.updateSystemAudioCaptureMode($0) }
                )) {
                    ForEach(SystemAudioCaptureMode.allCases) { mode in
                        Text(mode.title.uppercased()).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(!appState.systemAudioEnabled
                    || appState.recordingState.isActivelyRecording
                    || !appState.wholeMacSystemAudioSupported)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            TerminalDivider()

            terminalToggleRow(
                label: "CLICK HIGHLIGHT",
                isOn: appState.clickHighlightEnabled
            ) { appState.clickHighlightEnabled.toggle() }
        }
    }

    // MARK: Microphone

    private var microphoneSection: some View {
        TerminalSection(title: "MICROPHONE") {
            HStack {
                Text("SOURCE")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Color.appTextPrimary)
                Spacer()
                Picker("Source", selection: Binding(
                    get: { appState.selectedMicrophoneSelection.id },
                    set: { appState.updateMicrophoneSelection(MicrophoneSelection(id: $0)) }
                )) {
                    ForEach(appState.availableMicrophones) { mic in
                        Text(mic.name.uppercased()).tag(mic.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(!appState.microphoneEnabled)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: Shortcuts

    private var shortcutsSection: some View {
        TerminalSection(title: "ZOOM SHORTCUT") {
            VStack(alignment: .leading, spacing: 10) {
                TerminalSegmentedControl(
                    selection: Binding(
                        get: { appState.zoomHotkeyPreference.mode },
                        set: { appState.updateZoomHotkeyMode($0) }
                    ),
                    options: ZoomHotkeyMode.allCases.map { ($0, $0.title.uppercased()) }
                )

                switch appState.zoomHotkeyPreference.mode {
                case .combo:
                    HStack {
                        Text("SHORTCUT")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color.appTextPrimary)
                        Spacer()
                        ZoomHotkeyRecorderField(combo: appState.zoomHotkeyPreference.combo) { combo in
                            appState.updateZoomHotkeyCombo(combo)
                        }
                        .frame(width: 200, height: 28)
                    }
                case .modifierOnly:
                    HStack {
                        Text("MODIFIER")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color.appTextPrimary)
                        Spacer()
                        Picker("Modifier", selection: Binding(
                            get: { appState.zoomHotkeyPreference.modifier },
                            set: { appState.updateZoomHotkeyModifier($0) }
                        )) {
                            ForEach(ZoomModifierKey.allCases) { mod in
                                Text(mod.title.uppercased()).tag(mod)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 200)
                    }

                    if let warning = appState.zoomHotkeyWarningMessage {
                        Text(warning.uppercased())
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color.appTextSecondary)

                        HStack(spacing: 8) {
                            Button("ALLOW ACCESSIBILITY") {
                                appState.requestModifierHotkeyPermission()
                            }
                            .buttonStyle(OutlineButtonStyle())

                            Button("SYSTEM SETTINGS") {
                                appState.openSystemSettings(for: .accessibility)
                            }
                            .buttonStyle(OutlineButtonStyle())
                        }
                    }
                }

                terminalInfoRow(label: "CURRENT", value: appState.zoomShortcutDisplayLong.uppercased())
                terminalInfoRow(label: "STATUS",  value: appState.zoomHotkeyStatusText.uppercased())

                Button("RESET TO DEFAULT") { appState.resetZoomHotkeyPreference() }
                    .buttonStyle(OutlineButtonStyle())
            }
            .padding(14)
        }
    }

    // MARK: Storage

    private var storageSection: some View {
        TerminalSection(title: "STORAGE") {
            terminalToggleRow(
                label: "RENAME ON FINISH",
                isOn: appState.renameRecordingOnStop
            ) { appState.updateRenameRecordingOnStop(!appState.renameRecordingOnStop) }

            HStack {
                Text("PROMPT FOR A CUSTOM FILENAME AFTER YOU STOP RECORDING.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.appTextTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            TerminalDivider()

            terminalInfoRow(
                label: "SAVE FOLDER",
                value: appState.saveFolderURL.path(percentEncoded: false)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            TerminalDivider()

            HStack(spacing: 8) {
                Button("OPEN FOLDER") { appState.openSaveFolder() }
                    .buttonStyle(OutlineButtonStyle())

                if appState.lastOutputURL != nil {
                    Button("LAST RECORDING") { appState.revealLastRecording() }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
            .padding(14)

            if !appState.visiblePostProcessingJobs.isEmpty {
                TerminalDivider()

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(appState.visiblePostProcessingJobs) { job in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                Text(job.displayName.uppercased())
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color.appTextPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 12)
                                Text("\(job.state.title) · \(job.progressText)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color.appTextSecondary)
                            }

                            if let detailText = job.detailText {
                                Text(detailText.uppercased())
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color.appTextTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if case .optimizing = job.state {
                                ProgressView(value: job.progress, total: 1)
                                    .controlSize(.small)
                                    .tint(Color.appTextPrimary)
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    // MARK: Permissions

    private var permissionsSection: some View {
        TerminalSection(title: "PERMISSIONS") {
            HStack {
                Button("OPEN PERMISSION CENTER") { showPermissions = true }
                    .buttonStyle(OutlineButtonStyle())
                Spacer()
            }
            .padding(14)
        }
    }

    // MARK: Quit

    private var quitSection: some View {
        TerminalSection(title: "APP") {
            HStack {
                Button("QUIT ONETAKE") { appState.quitApplication() }
                    .buttonStyle(OutlineButtonStyle())
                Spacer()
            }
            .padding(14)
        }
    }

    // MARK: Reusable rows

    private func terminalToggleRow(
        label: String,
        isOn: Bool,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(isDisabled ? Color.appTextTertiary : Color.appTextPrimary)
                Spacer()
                Text(isOn ? "●" : "○")
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundStyle((isOn && !isDisabled) ? Color.appTextPrimary : Color.appTextPrimary.opacity(0.45))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalCellButtonStyle())
        .disabled(isDisabled)
        .animation(.easeInOut(duration: 0.10), value: isOn)
    }

    private func terminalInfoRow(label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Color.appTextTertiary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color.appTextSecondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Terminal Section Container

private struct TerminalSection<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(2.0)
                    .foregroundStyle(Color.appTextTertiary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.appAccent.opacity(0.06))

            content
        }
        .overlay {
            Rectangle().stroke(Color.appDivider, lineWidth: 1).allowsHitTesting(false)
        }
    }
}

// MARK: - Permissions Sheet

private struct PermissionsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.appTextTertiary)
                }
                .buttonStyle(.plain)
                .padding([.top, .trailing], 16)
            }

            ScrollView {
                PermissionCenterView()
                    .environmentObject(appState)
                    .padding(20)
            }
        }
        .frame(minWidth: 400, maxWidth: 500)
        .background(Color.appBackground.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
