import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                permissionSection
                recordingSection
                cameraSection
                shortcutSection
                exitSection
            }
            .padding(24)
        }
        .background(
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color(nsColor: .underPageBackgroundColor)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .sheet(isPresented: $appState.isPermissionCenterPresented) {
            PermissionCenterView()
                .environmentObject(appState)
        }
    }

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Permissions")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
            Text("If you denied a permission earlier, open the Permission Center to get back to the exact System Settings screen and refresh the status here.")
                .foregroundStyle(.secondary)

            ForEach(appState.permissionCenterRows) { requirement in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(requirement.kind.title)
                            .fontWeight(.medium)
                        Text(requirement.statusTitle)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(requirement.badgeTitle)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .padding(14)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            HStack {
                Button("Open Permission Center") {
                    appState.openPermissionCenter()
                }
                .buttonStyle(.borderedProminent)

                Button("Refresh Status") {
                    Task { await appState.refreshPermissionCenter() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var recordingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recording")
                .font(.system(size: 20, weight: .semibold, design: .rounded))

            HStack(spacing: 16) {
                Picker("Preset", selection: $appState.exportPreset) {
                    ForEach(ExportPreset.allCases) { preset in
                        Text(preset.title)
                            .tag(preset)
                    }
                }
                .pickerStyle(.menu)

                Toggle("System Audio", isOn: $appState.systemAudioEnabled)
                Toggle("Click Pulse", isOn: $appState.clickHighlightEnabled)
            }

            HStack(spacing: 16) {
                Button("Open Save Folder") {
                    appState.openSaveFolder()
                }

                Text(appState.saveFolderURL.path(percentEncoded: false))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var cameraSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Camera Card")
                .font(.system(size: 20, weight: .semibold, design: .rounded))

            HStack(spacing: 12) {
                Picker("Size", selection: Binding(
                    get: { appState.cameraLayout.size },
                    set: { appState.updateCameraSize($0) }
                )) {
                    ForEach(CameraCardSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)

                Button("Reset Position") {
                    appState.resetCameraPosition()
                }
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
            .frame(height: 190)
        }
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Global Shortcuts")
                .font(.system(size: 20, weight: .semibold, design: .rounded))

            VStack(alignment: .leading, spacing: 12) {
                Text("Zoom Trigger")
                    .font(.system(size: 14, weight: .semibold))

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
                        Text("Shortcut")
                        Spacer()
                        ZoomHotkeyRecorderField(combo: appState.zoomHotkeyPreference.combo) { combo in
                            appState.updateZoomHotkeyCombo(combo)
                        }
                        .frame(width: 220, height: 30)
                    }
                case .modifierOnly:
                    HStack {
                        Text("Modifier")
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
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.orange)

                        HStack(spacing: 12) {
                            Button("Allow Accessibility Access") {
                                appState.requestModifierHotkeyPermission()
                            }
                            Button("System Settings") {
                                appState.openSystemSettings(for: .accessibility)
                            }
                        }
                    }
                }

                HStack {
                    Text("Current")
                    Spacer()
                    Text(appState.zoomShortcutDisplayLong)
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                }

                HStack {
                    Text("Status")
                    Spacer()
                    Text(appState.zoomHotkeyStatusText)
                        .foregroundStyle(
                            appState.zoomHotkeyIsAvailable
                                ? AnyShapeStyle(.secondary)
                                : AnyShapeStyle(.orange)
                        )
                        .font(.system(size: 12, weight: .medium))
                }

                Button("Reset to Default") {
                    appState.resetZoomHotkeyPreference()
                }
            }
            .padding(14)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            Text("Other Shortcuts")
                .font(.system(size: 14, weight: .semibold))

            ForEach(appState.otherShortcutDescriptions) { shortcut in
                HStack {
                    Text(shortcut.title)
                    Spacer()
                    Text(shortcut.display)
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                }
                .padding(.vertical, 4)
            }

            Text("Hold Focus Zoom is the main zoom gesture while recording. The live presenter bubble previews the zoomed area, but the exported recording keeps your face in the bubble while the screen zooms behind it.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var exitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Exit")
                .font(.system(size: 20, weight: .semibold, design: .rounded))

            Text("You can quit directly from the menu bar panel. If a recording is active, SuperScrec will finalize it before exiting.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            Button(role: .destructive) {
                appState.quitApplication()
            } label: {
                Text(quitActionTitle)
            }
            .buttonStyle(.bordered)
        }
    }
    private var quitActionTitle: String {
        switch appState.recordingState {
        case .recording, .stopping:
            return "Finish Recording & Quit"
        case .countdown:
            return "Cancel & Quit"
        case .idle, .failed:
            return "Quit SuperScrec"
        }
    }
}
