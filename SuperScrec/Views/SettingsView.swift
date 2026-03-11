import SwiftUI

struct SettingsView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: selectedSectionBinding) { section in
                Label(section.title, systemImage: section.systemImage)
                    .tag(section)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackdrop())
            .navigationTitle("SuperScrec")
            .listStyle(.sidebar)
        } detail: {
            ZStack {
                AppBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch appState.selectedAppSection {
                        case .recording:   RecordingManagementView()
                        case .permissions: PermissionCenterView()
                        case .shortcuts:   ShortcutManagementView()
                        case .camera:      CameraManagementView()
                        case .general:     GeneralManagementView()
                        }
                    }
                    .padding(24)
                    .font(.appFont(13))
                }
            }
            .navigationTitle(appState.selectedAppSection.title)
        }
        .onAppear {
            appState.refreshMicrophones()
            appState.installMainWindowPresenter { [weak appState] section in
                appState?.selectedAppSection = section
                openWindow(id: "main-window", value: "main")
            }
        }
    }

    private var selectedSectionBinding: Binding<AppSection?> {
        Binding(
            get: { appState.selectedAppSection },
            set: { if let v = $0 { appState.selectedAppSection = v } }
        )
    }
}

// MARK: - Recording

private struct RecordingManagementView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader("Recording")

            ManagementCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Ready State")
                                .font(.appFont(14, weight: .semibold))
                            Text(appState.statusMessage)
                                .font(.appFont(12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        FlatBadge(
                            title: appState.canStartRecording ? "READY" : "ACTION NEEDED",
                            color: appState.canStartRecording ? .green : .orange
                        )
                    }

                    if !appState.blockingPermissionsForCurrentRecordingAttempt.isEmpty {
                        Button("Open Permissions") { appState.openPermissionCenter() }
                            .buttonStyle(FlatPrimaryButtonStyle())
                    }
                }
            }

            ManagementCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Capture Source")
                        .font(.appFont(14, weight: .semibold))

                    Picker("Source", selection: $appState.selectedTargetID) {
                        ForEach(appState.availableTargets) { target in
                            VStack(alignment: .leading) {
                                Text(target.title)
                                Text(target.detail)
                            }
                            .tag(Optional(target.id))
                        }
                    }
                    .pickerStyle(.menu)

                    if let selectedTarget = appState.selectedTarget {
                        InfoRow(label: "Selected", value: selectedTarget.title)
                        InfoRow(label: "Detail",   value: selectedTarget.detail)
                        InfoRow(
                            label: "Canvas",
                            value: "\(Int(selectedTarget.pixelSize.width)) × \(Int(selectedTarget.pixelSize.height))"
                        )
                    } else {
                        Text("No display or window is currently selected.")
                            .font(.appFont(12))
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Button("Refresh Sources") { Task { await appState.refreshSources() } }
                            .buttonStyle(FlatSecondaryButtonStyle())
                        Spacer()
                        Picker("Preset", selection: $appState.exportPreset) {
                            ForEach(ExportPreset.allCases) { preset in
                                Text(preset.title).tag(preset)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 200)
                    }
                }
            }

            ManagementCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Output")
                        .font(.appFont(14, weight: .semibold))

                    InfoRow(label: "Save Folder", value: appState.saveFolderURL.path(percentEncoded: false))

                    HStack(spacing: 8) {
                        Button("Open Save Folder") { appState.openSaveFolder() }
                            .buttonStyle(FlatSecondaryButtonStyle())
                        if appState.lastOutputURL != nil {
                            Button("Reveal Last Recording") { appState.revealLastRecording() }
                                .buttonStyle(FlatSecondaryButtonStyle())
                        }
                    }
                }
            }

            Text("Recording controls stay in the menu bar for the fastest start and stop workflow. This window is for setup and management.")
                .font(.appFont(12))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutManagementView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader("Shortcuts")

            ManagementCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Zoom Trigger")
                        .font(.appFont(14, weight: .semibold))

                    Picker("Trigger", selection: Binding(
                        get: { appState.zoomHotkeyPreference.mode },
                        set: { appState.updateZoomHotkeyMode($0) }
                    )) {
                        ForEach(ZoomHotkeyMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch appState.zoomHotkeyPreference.mode {
                    case .combo:
                        HStack {
                            Text("Shortcut").font(.appFont(13))
                            Spacer()
                            ZoomHotkeyRecorderField(combo: appState.zoomHotkeyPreference.combo) { combo in
                                appState.updateZoomHotkeyCombo(combo)
                            }
                            .frame(width: 220, height: 30)
                        }
                    case .modifierOnly:
                        HStack {
                            Text("Modifier").font(.appFont(13))
                            Spacer()
                            Picker("Modifier", selection: Binding(
                                get: { appState.zoomHotkeyPreference.modifier },
                                set: { appState.updateZoomHotkeyModifier($0) }
                            )) {
                                ForEach(ZoomModifierKey.allCases) { modifier in
                                    Text(modifier.title).tag(modifier)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(width: 220)
                        }

                        if let warning = appState.zoomHotkeyWarningMessage {
                            Text(warning)
                                .font(.appFont(12))
                                .foregroundStyle(.orange)

                            HStack(spacing: 8) {
                                Button("Allow Accessibility Access") {
                                    appState.requestModifierHotkeyPermission()
                                }
                                .buttonStyle(FlatPrimaryButtonStyle())

                                Button("System Settings") {
                                    appState.openSystemSettings(for: .accessibility)
                                }
                                .buttonStyle(FlatSecondaryButtonStyle())
                            }
                        }
                    }

                    InfoRow(label: "Current", value: appState.zoomShortcutDisplayLong)
                    InfoRow(label: "Status",  value: appState.zoomHotkeyStatusText)

                    Button("Reset to Default") { appState.resetZoomHotkeyPreference() }
                        .buttonStyle(FlatSecondaryButtonStyle())
                }
            }

            ManagementCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Other Shortcuts")
                        .font(.appFont(14, weight: .semibold))

                    ForEach(appState.otherShortcutDescriptions) { shortcut in
                        InfoRow(label: shortcut.title, value: shortcut.display)
                    }
                }
            }
        }
    }
}

// MARK: - Camera

private struct CameraManagementView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader("Camera")

            ManagementCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Presenter Bubble")
                        .font(.appFont(14, weight: .semibold))

                    HStack(spacing: 10) {
                        Picker("Size", selection: Binding(
                            get: { appState.cameraLayout.size },
                            set: { appState.updateCameraSize($0) }
                        )) {
                            ForEach(CameraCardSize.allCases) { size in
                                Text(size.title).tag(size)
                            }
                        }
                        .pickerStyle(.segmented)

                        Button("Reset Position") { appState.resetCameraPosition() }
                            .buttonStyle(FlatSecondaryButtonStyle())
                    }

                    Toggle("White border", isOn: Binding(
                        get: { appState.cameraLayout.showsBorder },
                        set: { _ in appState.toggleCameraBorder() }
                    ))

                    CameraLayoutPreview(
                        layout: appState.cameraLayout,
                        onDragStart: { appState.beginPreviewDrag() },
                        onDragChange: { translation, size in
                            appState.updatePreviewDrag(translation: translation, in: size)
                        },
                        onDragEnd: { appState.endPreviewDrag() }
                    )
                    .frame(height: 220)
                }
            }
        }
    }
}

// MARK: - General

private struct GeneralManagementView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader("General")

            ManagementCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Capture Options")
                        .font(.appFont(14, weight: .semibold))

                    Toggle("System audio", isOn: $appState.systemAudioEnabled)
                        .disabled(appState.recordingState.isActivelyRecording)
                    Picker("System Audio Scope", selection: Binding(
                        get: { appState.systemAudioCaptureMode },
                        set: { appState.updateSystemAudioCaptureMode($0) }
                    )) {
                        ForEach(SystemAudioCaptureMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(
                        !appState.systemAudioEnabled
                            || appState.recordingState.isActivelyRecording
                            || !appState.wholeMacSystemAudioSupported
                    )
                    Text(appState.wholeMacSystemAudioSupported
                        ? appState.systemAudioCaptureMode.summary + " Applies next recording."
                        : "Whole Mac audio requires macOS 14.2 or later.")
                        .font(.appFont(11))
                        .foregroundStyle(.secondary)
                    Toggle("Click highlight", isOn: $appState.clickHighlightEnabled)
                    Toggle("Camera overlay enabled by default", isOn: Binding(
                        get: { appState.cameraEnabled },
                        set: { _ in appState.toggleCamera() }
                    ))
                    Toggle("Microphone enabled by default", isOn: Binding(
                        get: { appState.microphoneEnabled },
                        set: { _ in appState.toggleMicrophone() }
                    ))

                    Picker("Microphone Source", selection: Binding(
                        get: { appState.selectedMicrophoneSelection.id },
                        set: { appState.updateMicrophoneSelection(MicrophoneSelection(id: $0)) }
                    )) {
                        ForEach(appState.availableMicrophones) { microphone in
                            Text(microphone.name).tag(microphone.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(!appState.microphoneEnabled)

                    InfoRow(label: "Current Source", value: appState.selectedMicrophoneLabel)

                    Button("Refresh Microphones") { appState.refreshMicrophones() }
                        .buttonStyle(FlatSecondaryButtonStyle())
                }
            }

            ManagementCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Files")
                        .font(.appFont(14, weight: .semibold))

                    InfoRow(label: "Save Folder", value: appState.saveFolderURL.path(percentEncoded: false))

                    Button("Open Save Folder") { appState.openSaveFolder() }
                        .buttonStyle(FlatSecondaryButtonStyle())
                }
            }

            ManagementCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Application")
                        .font(.appFont(14, weight: .semibold))

                    Text("SuperScrec remains available in the menu bar for quick recording controls.")
                        .font(.appFont(12))
                        .foregroundStyle(.secondary)

                    Button(role: .destructive) {
                        appState.quitApplication()
                    } label: {
                        Text("Quit SuperScrec")
                    }
                    .buttonStyle(FlatDestructiveButtonStyle())
                }
            }
        }
    }
}

// MARK: - Shared Components

private struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.appFont(22, weight: .bold))
                .foregroundStyle(Color.appTextPrimary)
            Text("Refined controls and setup designed for a native desktop workflow.")
                .font(.appFont(12, weight: .medium))
                .foregroundStyle(Color.appTextSecondary)
        }
    }
}

private struct ManagementCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        GlassPanel(cornerRadius: 24, padding: 20) { content }
    }
}

private struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.appFont(12))
                .foregroundStyle(Color.appTextSecondary)
            Spacer(minLength: 16)
            Text(value)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.appTextPrimary)
        }
    }
}
