import SwiftUI

struct MenuBarView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            TerminalDivider()
            captureSection
            TerminalDivider()
            inputSection
            TerminalDivider()
            actionsSection
        }
        .frame(width: 330)
        .background(Color.appBackground)
        .preferredColorScheme(.light)
        .onAppear {
            appState.refreshMicrophones()
            appState.installMainWindowPresenter { [weak appState] section in
                appState?.selectedAppSection = section
                openWindow(id: "main-window", value: "main")
            }
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ONETAKE")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .tracking(2.5)
                    .foregroundStyle(Color.appTextPrimary)
                Text(appState.statusMessage.uppercased())
                    .font(.system(size: 11, design: .monospaced))
                    .tracking(0.3)
                    .foregroundStyle(Color.appTextTertiary)
                    .lineLimit(1)
            }

            Spacer()

            Text(statusBadgeTitle)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(statusBadgeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .overlay {
                    Rectangle().stroke(Color.appDivider, lineWidth: 1).allowsHitTesting(false)
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Capture Section

    private var captureSection: some View {
        VStack(spacing: 0) {
            sectionHeader("CAPTURE")
            TerminalDivider()

            // Source
            menuRow(label: "SOURCE") {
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
                    .frame(maxWidth: 150)

                    Button {
                        Task { await appState.refreshSources() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.appTextTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }

            TerminalDivider()

            // Preset
            menuRow(label: "PRESET") {
                Picker("Preset", selection: $appState.exportPreset) {
                    ForEach(ExportPreset.allCases) { preset in
                        Text(preset.title.uppercased()).tag(preset)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 150)
                .disabled(appState.recordingState.isActivelyRecording)
            }

            TerminalDivider()

            // Zoom
            menuRow(label: "ZOOM") {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(String(format: "%.1f", Double(activeZoomScale)))×")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.appTextPrimary)
                    Text(appState.zoomShortcutDisplayCompact.uppercased())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.appTextTertiary)
                }
            }
        }
    }

    // MARK: - Input Section

    private var inputSection: some View {
        VStack(spacing: 0) {
            sectionHeader("INPUT")
            TerminalDivider()

            // Camera
            terminalToggleRow(
                label: "CAMERA OVERLAY",
                isOn: Binding(
                    get: { appState.cameraEnabled },
                    set: { _ in appState.toggleCamera() }
                )
            )

            TerminalDivider()

            // Microphone
            terminalToggleRow(
                label: "MICROPHONE",
                isOn: Binding(
                    get: { appState.microphoneEnabled },
                    set: { _ in appState.toggleMicrophone() }
                )
            )

            if appState.microphoneEnabled {
                TerminalDivider()
                menuRow(label: "MIC SOURCE") {
                    Picker("Mic source", selection: Binding(
                        get: { appState.selectedMicrophoneSelection.id },
                        set: { appState.updateMicrophoneSelection(MicrophoneSelection(id: $0)) }
                    )) {
                        ForEach(appState.availableMicrophones) { mic in
                            Text(mic.name.uppercased()).tag(mic.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 150)
                }
            }

            TerminalDivider()

            // System audio
            terminalToggleRow(
                label: "SYSTEM AUDIO",
                isOn: $appState.systemAudioEnabled,
                isDisabled: appState.recordingState.isActivelyRecording
            )

            if appState.systemAudioEnabled {
                TerminalDivider()
                menuRow(label: "SCOPE") {
                    Picker("Audio scope", selection: Binding(
                        get: { appState.systemAudioCaptureMode },
                        set: { appState.updateSystemAudioCaptureMode($0) }
                    )) {
                        ForEach(SystemAudioCaptureMode.allCases) { mode in
                            Text(mode.title.uppercased()).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 150)
                    .disabled(appState.recordingState.isActivelyRecording
                        || !appState.wholeMacSystemAudioSupported)
                }

                if !appState.wholeMacSystemAudioSupported {
                    TerminalDivider()
                    Text("WHOLE MAC AUDIO REQUIRES MACOS 14.2+.")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.appTextTertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            }

            TerminalDivider()

            // Click highlight
            terminalToggleRow(
                label: "CLICK HIGHLIGHT",
                isOn: $appState.clickHighlightEnabled
            )
        }
    }

    // MARK: - Actions Section

    private var actionsSection: some View {
        VStack(spacing: 0) {
            // Record button
            Button(recordTitle) { appState.toggleRecording() }
                .buttonStyle(TerminalRecordButtonStyle(
                    isRecording: appState.recordingState.isActivelyRecording
                ))

            if let summary = appState.processingSummaryText {
                TerminalDivider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if let activeJob = appState.activePostProcessingJobs.first {
                            ProgressView(value: activeJob.progress, total: 1)
                                .controlSize(.small)
                                .frame(width: 48)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }

                        Text(summary.uppercased())
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color.appTextTertiary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }

                    Text("YOU CAN KEEP RECORDING WHILE COMPRESSION RUNS.")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.appTextTertiary.opacity(0.8))
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            TerminalDivider()

            // Utility row
            HStack(spacing: 0) {
                utilityButton("SETTINGS")   { appState.openSettings() }
                TerminalVDivider()
                utilityButton("PERMISSIONS") { appState.openPermissionCenter() }
                TerminalVDivider()
                utilityButton("FOLDER")     { appState.openSaveFolder() }
                if appState.lastOutputURL != nil {
                    TerminalVDivider()
                    utilityButton("LAST REC") { appState.revealLastRecording() }
                }
            }
            .frame(height: 36)

            TerminalDivider()

            // Quit
            Button(quitTitle.uppercased()) { appState.quitApplication() }
                .font(.system(size: 10, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(Color.appTextTertiary)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
    }

    // MARK: - Reusable Components

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(2.0)
                .foregroundStyle(Color.appTextTertiary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.03))
    }

    @ViewBuilder
    private func menuRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(Color.appTextSecondary)
            Spacer()
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func terminalToggleRow(
        label: String,
        isOn: Binding<Bool>,
        isDisabled: Bool = false
    ) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(isDisabled ? Color.appTextTertiary : Color.appTextPrimary)
                Spacer()
                Text((isOn.wrappedValue && !isDisabled) ? "●" : "○")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle((isOn.wrappedValue && !isDisabled)
                        ? Color.appTextPrimary
                        : Color.appTextPrimary.opacity(0.45))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalCellButtonStyle())
        .disabled(isDisabled)
        .animation(.easeInOut(duration: 0.10), value: isOn.wrappedValue)
    }

    private func utilityButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(Color.appTextSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(TerminalCellButtonStyle())
    }

    // MARK: - Computed

    private var recordTitle: String {
        switch appState.recordingState {
        case .idle, .failed:          return "START RECORDING"
        case .countdown:              return "CANCEL COUNTDOWN"
        case .recording, .stopping:   return "STOP RECORDING"
        }
    }

    private var quitTitle: String {
        switch appState.recordingState {
        case .recording, .stopping:   return "Finish & Quit"
        case .countdown:              return "Cancel & Quit"
        case .idle, .failed:          return "Quit OneTake"
        }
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
        if appState.recordingState.isActivelyRecording || appState.hasActivePostProcessingJobs {
            return Color.appTextPrimary
        }
        return Color.appTextTertiary
    }

    private var activeZoomScale: CGFloat {
        appState.overlayPreviewState.activeZoomScale > appState.selectedZoomScale
            ? appState.overlayPreviewState.activeZoomScale
            : appState.selectedZoomScale
    }
}
