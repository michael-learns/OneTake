import AppKit
import Combine
import Foundation
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case recording
    case permissions
    case shortcuts
    case camera
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recording:
            return "Recording"
        case .permissions:
            return "Permissions"
        case .shortcuts:
            return "Shortcuts"
        case .camera:
            return "Camera"
        case .general:
            return "General"
        }
    }

    var systemImage: String {
        switch self {
        case .recording:
            return "record.circle"
        case .permissions:
            return "lock.shield"
        case .shortcuts:
            return "keyboard"
        case .camera:
            return "camera"
        case .general:
            return "slider.horizontal.3"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var availableTargets: [CaptureTarget] = []
    @Published var selectedTargetID: String?
    @Published var selectedAppSection: AppSection = .recording
    @Published var exportPreset: ExportPreset = .standard1080p
    @Published var recordingState: RecordingState = .idle
    @Published var permissionState = CapturePermissionState.unknown
    @Published var availableMicrophones: [MicrophoneDeviceOption] = []
    @Published var cameraEnabled = true
    @Published var microphoneEnabled = true
    @Published var selectedMicrophoneSelection = MicrophoneSelectionStore.load()
    @Published var systemAudioEnabled = false
    @Published var systemAudioCaptureMode = SystemAudioCaptureModeStore.load()
    @Published var clickHighlightEnabled = false
    @Published var cameraLayout = CameraLayoutState.default
    @Published var zoomLevelIndex = 1
    @Published var zoomHotkeyPreference = ZoomHotkeyPreferenceStore.load()
    @Published var isZoomHotkeyHeld = false
    @Published var overlayPreviewState = OverlayPreviewState.empty
    @Published var presenterControlsVisibility: PresenterControlsVisibility = .visible
    @Published var presenterLastInteraction = Date()
    @Published var statusMessage = "Ready"
    @Published var lastOutputURL: URL?
    @Published var saveFolderURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Movies", directoryHint: .isDirectory)
        .appending(path: "SuperScrec", directoryHint: .isDirectory)

    var selectedTarget: CaptureTarget? {
        availableTargets.first(where: { $0.id == selectedTargetID })
    }

    var selectedMicrophoneLabel: String {
        switch selectedMicrophoneSelection {
        case .systemDefault:
            if let systemDefaultDevice = MicrophoneCaptureService.resolveMicrophone(for: .systemDefault) {
                return "System Default (\(systemDefaultDevice.localizedName))"
            }
            return "System Default"
        case let .device(id):
            return availableMicrophones.first(where: { $0.id == id })?.name ?? "Unavailable Microphone"
        }
    }

    var shortcutDescriptions: [ShortcutDefinition] {
        ShortcutDefinition.descriptions(zoomPreference: zoomHotkeyPreference)
    }

    var otherShortcutDescriptions: [ShortcutDefinition] {
        ShortcutDefinition.fixedDefaults
    }

    var permissionCenterRows: [PermissionRequirement] {
        PermissionRequirementBuilder.rows(
            permissionState: permissionState,
            cameraEnabled: cameraEnabled,
            microphoneEnabled: microphoneEnabled,
            zoomHotkeyMode: zoomHotkeyPreference.mode,
            systemAudioEnabled: systemAudioEnabled,
            systemAudioCaptureMode: systemAudioCaptureMode
        )
    }

    var blockingPermissionsForCurrentRecordingAttempt: [CapturePermissionKind] {
        missingPermissionsForCurrentRecordingAttempt()
    }

    var selectedZoomScale: CGFloat {
        let zoomLevels: [CGFloat] = [1.5, 2.0, 3.0]
        return zoomLevels[zoomLevelIndex.clamped(to: 0...(zoomLevels.count - 1))]
    }

    var zoomShortcutDisplayLong: String {
        zoomHotkeyPreference.displayString(style: .long)
    }

    var zoomShortcutDisplayCompact: String {
        zoomHotkeyPreference.displayString(style: .compact)
    }

    var zoomHotkeyIsAvailable: Bool {
        switch zoomHotkeyPreference.mode {
        case .combo:
            return true
        case .modifierOnly:
            return permissionState.accessibility == .authorized
        }
    }

    var zoomHotkeyStatusText: String {
        if isZoomHotkeyHeld {
            return "Zoom trigger active"
        }

        switch zoomHotkeyPreference.mode {
        case .combo:
            return "Global shortcut ready"
        case .modifierOnly where zoomHotkeyIsAvailable:
            return "Global modifier hold ready"
        case .modifierOnly:
            return "Needs Accessibility access"
        }
    }

    var zoomHotkeyWarningMessage: String? {
        guard zoomHotkeyPreference.mode == .modifierOnly,
              zoomHotkeyIsAvailable == false
        else {
            return nil
        }

        return "\(zoomHotkeyPreference.modifier.title) zoom needs Accessibility access to work globally while recording."
    }

    var wholeMacSystemAudioSupported: Bool {
        if #available(macOS 14.2, *) {
            return true
        }

        return false
    }

    var presenterIsDragging: Bool {
        presenterDragOrigin != nil
    }

    var presenterBubbleFrame: CGRect? {
        guard let targetFrame = presenterContainerFrame else {
            return nil
        }
        return CameraBubbleGeometry.bubbleRect(in: targetFrame, layout: cameraLayout)
    }

    var presenterContainerFrame: CGRect? {
        selectedTarget?.frame ?? NSScreen.main?.frame
    }

    private let permissionManager = PermissionManager()
    private let sourceProvider = ScreenCaptureSourceProvider()
    private let microphoneDeviceProvider: MicrophoneDeviceProvider
    private let zoomController = ZoomController()
    private let recordingEngine: RecordingEngine
    private let shortcutManager = ShortcutManager()
    private let modifierHotkeyMonitor = ModifierHotkeyMonitor()
    private let hudController = HUDWindowController()
    private var mainWindowPresenter: ((AppSection) -> Void)?
    private var didBootstrap = false
    private var isAwaitingScreenRecordingRelaunch = false
    private var countdownTask: Task<Void, Never>?
    private var clickMonitor: Any?
    private var localClickMonitor: Any?
    private var shouldTerminateAfterStop = false
    private var presenterHideTask: Task<Void, Never>?
    private var presenterHovering = false
    private var presenterDragOrigin: CGPoint?
    private var presenterDragStartMouseLocation: CGPoint?
    private var previewDragOrigin: CGPoint?

    init(microphoneDeviceProvider: MicrophoneDeviceProvider = MicrophoneDeviceProvider()) {
        self.microphoneDeviceProvider = microphoneDeviceProvider
        recordingEngine = RecordingEngine(
            sourceProvider: sourceProvider,
            zoomController: zoomController
        )
        hudController.onFrameChanged = { [weak self] frame in
            Task { @MainActor in
                self?.syncPresenterOrigin(with: frame)
            }
        }
        bindRecordingCallbacks()
    }

    func bootstrapIfNeeded() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        registerShortcuts()
        installClickMonitors()
        try? FileManager.default.createDirectory(at: saveFolderURL, withIntermediateDirectories: true)
        await refreshPermissions()
        await refreshSources()
        refreshMicrophones()
    }

    func refreshPermissions() async {
        var refreshedState = await permissionManager.currentState()
        if refreshedState.screenRecording == .authorized {
            isAwaitingScreenRecordingRelaunch = false
        } else if isAwaitingScreenRecordingRelaunch {
            refreshedState.screenRecording = .restartRequired
        }

        permissionState = refreshedState
        configureZoomHotkeyHandling()
    }

    func refreshSources() async {
        guard permissionState.screenRecording == .authorized else {
            availableTargets = []
            selectedTargetID = nil
            statusMessage = blockedCaptureSourceStatusMessage()
            return
        }

        do {
            let targets = try await sourceProvider.refreshTargets()
            availableTargets = targets
            if selectedTargetID == nil || targets.contains(where: { $0.id == selectedTargetID }) == false {
                selectedTargetID = targets.first?.id
            }
            statusMessage = targets.isEmpty ? "No displays or windows available." : readyStatusMessage()
        } catch {
            availableTargets = []
            statusMessage = error.localizedDescription
        }
    }

    func refreshMicrophones() {
        let microphones = microphoneDeviceProvider.availableMicrophones()
        availableMicrophones = microphones

        if case let .device(id) = selectedMicrophoneSelection,
           microphones.contains(where: { $0.id == id }) == false {
            selectedMicrophoneSelection = .systemDefault
            persistMicrophoneSelection()
            statusMessage = "Selected microphone unavailable. Falling back to System Default."
        } else if selectedTarget != nil {
            statusMessage = readyStatusMessage()
        } else if permissionState.screenRecording != .authorized {
            statusMessage = blockedCaptureSourceStatusMessage()
        }
    }

    func requestPermissions() async {
        for kind in [CapturePermissionKind.screenRecording, .camera, .microphone] {
            if permissionState.status(for: kind) == .notDetermined {
                await permissionManager.requestAccessIfPossible(for: kind)
            }
        }
        await refreshPermissions()
    }

    func openSettings() {
        refreshMicrophones()
        openMainWindow(section: .general)
    }

    func installMainWindowPresenter(_ presenter: @escaping (AppSection) -> Void) {
        mainWindowPresenter = presenter
    }

    func openMainWindow(section: AppSection? = nil) {
        refreshMicrophones()
        let targetSection = section ?? selectedAppSection
        selectedAppSection = targetSection
        mainWindowPresenter?(targetSection)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openSaveFolder() {
        NSWorkspace.shared.open(saveFolderURL)
    }

    func revealLastRecording() {
        guard let lastOutputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([lastOutputURL])
    }

    func toggleRecording() {
        switch recordingState {
        case .idle, .failed:
            Task {
                await prepareToStartRecording()
            }
        case .countdown:
            cancelCountdown()
        case .recording, .stopping:
            Task {
                await stopRecording()
            }
        }
    }

    func setFocusShortcutHeld(_ isHeld: Bool) {
        isZoomHotkeyHeld = isHeld
        zoomController.setFocusHeld(isHeld)
        if isHeld {
            showPresenterControls()
        } else {
            schedulePresenterControlsHideIfNeeded()
        }
        updateZoomStatusMessage(isActive: isHeld)
    }

    func cycleZoomLevel() {
        zoomLevelIndex = zoomController.advanceZoomLevel()
        notePresenterInteraction()
        updateZoomStatusMessage(isActive: isZoomHotkeyHeld || recordingState.isActivelyRecording)
    }

    func updateZoomHotkeyMode(_ mode: ZoomHotkeyMode) {
        zoomHotkeyPreference.mode = mode
        persistZoomHotkeyPreference()
        configureZoomHotkeyHandling()

        if mode == .modifierOnly, zoomHotkeyIsAvailable == false {
            permissionManager.requestAccessibilityAccess()
        }
    }

    func updateZoomHotkeyModifier(_ modifier: ZoomModifierKey) {
        zoomHotkeyPreference.modifier = modifier
        persistZoomHotkeyPreference()
        configureZoomHotkeyHandling()

        if zoomHotkeyPreference.mode == .modifierOnly, zoomHotkeyIsAvailable == false {
            permissionManager.requestAccessibilityAccess()
        }
    }

    func updateZoomHotkeyCombo(_ combo: ZoomHotkeyCombo) {
        zoomHotkeyPreference.combo = combo
        persistZoomHotkeyPreference()
        configureZoomHotkeyHandling()
    }

    func resetZoomHotkeyPreference() {
        zoomHotkeyPreference = .default
        persistZoomHotkeyPreference()
        configureZoomHotkeyHandling()
    }

    func requestModifierHotkeyPermission() {
        permissionManager.requestAccessibilityAccess()
    }

    func openPermissionCenter() {
        openMainWindow(section: .permissions)
        Task { @MainActor in
            await refreshPermissionCenter()
        }
    }

    func presentPermissionCenterForBlockedRecordingAttempt() {
        openPermissionCenter()
        statusMessage = "Complete permissions before recording."
    }

    func refreshPermissionCenter() async {
        await refreshPermissions()
        if missingPermissionsForCurrentRecordingAttempt().isEmpty {
            statusMessage = selectedTarget == nil ? "Select a display or window first." : readyStatusMessage()
        } else if permissionState.screenRecording == .restartRequired {
            statusMessage = blockedCaptureSourceStatusMessage()
        }
    }

    func performPrimaryPermissionAction(for kind: CapturePermissionKind) async {
        let status = permissionState.status(for: kind)

        switch status {
        case .notDetermined:
            await permissionManager.requestAccessIfPossible(for: kind)
            await refreshPermissionCenter()
        case .restartRequired:
            quitApplication()
        case .authorized:
            permissionManager.openSystemSettings(for: kind)
        case .denied, .unknown:
            switch kind {
            case .screenRecording, .accessibility:
                await permissionManager.requestAccessIfPossible(for: kind)
                await refreshPermissionCenter()

                if kind == .screenRecording, permissionState.screenRecording != .authorized {
                    isAwaitingScreenRecordingRelaunch = true
                }

                if permissionState.status(for: kind) != .authorized {
                    permissionManager.openSystemSettings(for: kind)
                }
            case .camera, .microphone:
                permissionManager.openSystemSettings(for: kind)
            }
        }
    }

    func toggleCamera() {
        cameraEnabled.toggle()
        recordingEngine.setCameraVisible(cameraEnabled)
        notePresenterInteraction()
    }

    func toggleMicrophone() {
        microphoneEnabled.toggle()
        recordingEngine.setMicrophoneMuted(!microphoneEnabled)
        notePresenterInteraction()
    }

    func updateMicrophoneSelection(_ selection: MicrophoneSelection) {
        let previousSelection = selectedMicrophoneSelection
        selectedMicrophoneSelection = selection
        persistMicrophoneSelection()
        refreshMicrophones()

        do {
            try recordingEngine.updateMicrophoneSelection(selectedMicrophoneSelection)
            if recordingState.isActivelyRecording {
                statusMessage = "Recording microphone: \(selectedMicrophoneLabel)"
            }
        } catch {
            selectedMicrophoneSelection = previousSelection
            persistMicrophoneSelection()
            refreshMicrophones()
            statusMessage = "Unable to switch microphone. \(error.localizedDescription)"
        }
    }

    func updateSystemAudioCaptureMode(_ mode: SystemAudioCaptureMode) {
        guard systemAudioCaptureMode != mode else { return }
        systemAudioCaptureMode = mode
        SystemAudioCaptureModeStore.save(mode)
        notePresenterInteraction()
    }

    func beginPresenterDrag(at mouseLocation: CGPoint = NSEvent.mouseLocation) {
        presenterDragOrigin = cameraLayout.origin
        presenterDragStartMouseLocation = mouseLocation
        notePresenterInteraction()
    }

    func updatePresenterDrag(at mouseLocation: CGPoint = NSEvent.mouseLocation) {
        guard let presenterDragOrigin,
              let presenterDragStartMouseLocation,
              let containerFrame = presenterContainerFrame
        else {
            return
        }

        let translation = CGSize(
            width: mouseLocation.x - presenterDragStartMouseLocation.x,
            height: mouseLocation.y - presenterDragStartMouseLocation.y
        )

        cameraLayout.origin = CameraBubbleGeometry.originByApplyingScreenTranslation(
            translation,
            from: presenterDragOrigin,
            in: containerFrame.size,
            layout: cameraLayout
        )
        recordingEngine.updateCameraLayout(cameraLayout)
        hudController.update(with: self)
        notePresenterInteraction()
    }

    func endPresenterDrag() {
        presenterDragOrigin = nil
        presenterDragStartMouseLocation = nil
    }

    func beginPreviewDrag() {
        previewDragOrigin = cameraLayout.origin
        notePresenterInteraction()
    }

    func updatePreviewDrag(translation: CGSize, in size: CGSize) {
        let dragOrigin = previewDragOrigin ?? cameraLayout.origin
        cameraLayout.origin = CameraBubbleGeometry.originByApplyingPreviewTranslation(
            translation,
            from: dragOrigin,
            in: size,
            layout: cameraLayout
        )
        recordingEngine.updateCameraLayout(cameraLayout)
        hudController.update(with: self)
        notePresenterInteraction()
    }

    func endPreviewDrag() {
        previewDragOrigin = nil
    }

    func resetCameraPosition() {
        cameraLayout.origin = CameraBubbleGeometry.defaultOrigin
        recordingEngine.updateCameraLayout(cameraLayout)
        hudController.update(with: self)
        notePresenterInteraction()
    }

    func updateCameraSize(_ size: CameraCardSize) {
        cameraLayout.size = size
        recordingEngine.updateCameraLayout(cameraLayout)
        hudController.update(with: self)
        notePresenterInteraction()
    }

    func toggleCameraBorder() {
        cameraLayout.showsBorder.toggle()
        recordingEngine.updateCameraLayout(cameraLayout)
        notePresenterInteraction()
    }

    func openSystemSettings(for kind: CapturePermissionKind) {
        permissionManager.openSystemSettings(for: kind)
    }

    func setPresenterHovering(_ isHovering: Bool) {
        presenterHovering = isHovering
        if isHovering {
            showPresenterControls()
        } else {
            schedulePresenterControlsHideIfNeeded()
        }
    }

    func notePresenterInteraction() {
        presenterLastInteraction = Date()
        showPresenterControls()
    }

    func quitApplication() {
        switch recordingState {
        case .idle, .failed:
            NSApp.terminate(nil)
        case .countdown:
            cancelCountdown()
            NSApp.terminate(nil)
        case .recording:
            shouldTerminateAfterStop = true
            Task {
                await stopRecording()
            }
        case .stopping:
            shouldTerminateAfterStop = true
            statusMessage = "Finalizing recording before quitting…"
        }
    }

    var canStartRecording: Bool {
        selectedTarget != nil && missingPermissionsForCurrentRecordingAttempt().isEmpty
    }

    private func prepareToStartRecording() async {
        await refreshPermissions()

        guard selectedTarget != nil else {
            statusMessage = "Select a display or window first."
            return
        }

        if missingPermissionsForCurrentRecordingAttempt().isEmpty == false {
            presentPermissionCenterForBlockedRecordingAttempt()
            return
        }

        beginCountdown()
    }

    private func beginCountdown() {

        countdownTask?.cancel()
        recordingState = .countdown(secondsRemaining: 3)
        statusMessage = "Recording starts in 3"
        showPresenterControls()
        hudController.show(with: self)

        countdownTask = Task { [weak self] in
            guard let self else { return }
            for remaining in stride(from: 3, through: 1, by: -1) {
                await MainActor.run {
                    self.recordingState = .countdown(secondsRemaining: remaining)
                    self.statusMessage = "Recording starts in \(remaining)"
                }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            await startRecording()
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        recordingState = .idle
        statusMessage = readyStatusMessage()
        presenterControlsVisibility = .visible
        hudController.hide()
    }

    private func startRecording() async {
        guard let selectedTarget else {
            recordingState = .idle
            hudController.hide()
            return
        }

        let destinationURL = makeNextRecordingURL()
        let config = makeRecordingSessionConfig(captureTarget: selectedTarget, destinationURL: destinationURL)

        do {
            try await recordingEngine.startRecording(config: config)
            recordingState = .recording(startedAt: Date())
            updateZoomStatusMessage(isActive: isZoomHotkeyHeld)
            showPresenterControls()
            hudController.show(with: self)
            schedulePresenterControlsHideIfNeeded()
        } catch {
            recordingState = .failed(message: error.localizedDescription)
            statusMessage = error.localizedDescription
            hudController.hide()
        }
    }

    func stopRecording() async {
        countdownTask?.cancel()
        recordingState = .stopping
        statusMessage = "Finalizing recording…"

        do {
            let outputURL = try await recordingEngine.stopRecording()
            lastOutputURL = outputURL
            recordingState = .idle
            isZoomHotkeyHeld = false
            overlayPreviewState = .empty
            presenterControlsVisibility = .visible
            statusMessage = "Saved to \(outputURL.lastPathComponent)"
            hudController.hide()
            if shouldTerminateAfterStop {
                terminateApplication()
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([outputURL])
            }
        } catch {
            recordingState = .failed(message: error.localizedDescription)
            statusMessage = error.localizedDescription
            hudController.hide()
            if shouldTerminateAfterStop {
                terminateApplication()
            }
        }
    }

    private func bindRecordingCallbacks() {
        recordingEngine.onRecordingFailed = { [weak self] error in
            Task { @MainActor in
                self?.recordingState = .failed(message: error.localizedDescription)
                self?.statusMessage = error.localizedDescription
                self?.overlayPreviewState = .empty
                self?.presenterControlsVisibility = .visible
                self?.hudController.hide()
                if self?.shouldTerminateAfterStop == true {
                    self?.terminateApplication()
                }
            }
        }
        recordingEngine.onPreviewChanged = { [weak self] previewState in
            Task { @MainActor in
                self?.overlayPreviewState = previewState
            }
        }
    }

    private func registerShortcuts() {
        shortcutManager.registerShortcuts(
            zoomCombo: zoomHotkeyPreference.mode == .combo ? zoomHotkeyPreference.combo : nil
        ) { [weak self] action, isPressed in
            guard let self else { return }
            Task { @MainActor in
                switch action {
                case .startStop where isPressed:
                    self.toggleRecording()
                case .focus:
                    self.setFocusShortcutHeld(isPressed)
                case .nextZoom where isPressed:
                    self.cycleZoomLevel()
                case .toggleCamera where isPressed:
                    self.toggleCamera()
                case .toggleMicrophone where isPressed:
                    self.toggleMicrophone()
                default:
                    break
                }
            }
        }
    }

    private func missingPermissionsForCurrentRecordingAttempt() -> [CapturePermissionKind] {
        PermissionRequirementBuilder.blockingKinds(
            permissionState: permissionState,
            cameraEnabled: cameraEnabled,
            microphoneEnabled: microphoneEnabled,
            zoomHotkeyMode: zoomHotkeyPreference.mode,
            systemAudioEnabled: systemAudioEnabled,
            systemAudioCaptureMode: systemAudioCaptureMode
        )
    }

    private func configureZoomHotkeyHandling() {
        registerShortcuts()

        modifierHotkeyMonitor.stop()
        guard zoomHotkeyPreference.mode == .modifierOnly else { return }
        guard zoomHotkeyIsAvailable else {
            if isZoomHotkeyHeld {
                setFocusShortcutHeld(false)
            }
            return
        }

        modifierHotkeyMonitor.start(modifier: zoomHotkeyPreference.modifier) { [weak self] isHeld in
            Task { @MainActor in
                self?.setFocusShortcutHeld(isHeld)
            }
        }
    }

    private func installClickMonitors() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.zoomController.registerClick(at: event.locationInWindow)
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.zoomController.registerClick(at: event.locationInWindow)
            return event
        }
    }

    private func makeNextRecordingURL() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let fileName = "SuperScrec_\(formatter.string(from: Date())).mp4"
        return saveFolderURL.appending(path: fileName)
    }

    func makeRecordingSessionConfig(captureTarget: CaptureTarget, destinationURL: URL) -> RecordingSessionConfig {
        RecordingSessionConfig(
            captureTarget: captureTarget,
            exportPreset: exportPreset,
            destinationURL: destinationURL,
            cameraEnabled: cameraEnabled,
            microphoneEnabled: microphoneEnabled,
            microphoneSelection: selectedMicrophoneSelection,
            systemAudioEnabled: systemAudioEnabled,
            systemAudioCaptureMode: systemAudioCaptureMode,
            clickHighlightEnabled: clickHighlightEnabled,
            cameraLayout: cameraLayout,
            initialZoomScale: zoomController.selectedScale
        )
    }

    private func updateZoomStatusMessage(isActive: Bool) {
        let activeScale = max(overlayPreviewState.activeZoomScale, selectedZoomScale)
        let zoomShortcut = zoomShortcutDisplayCompact

        if zoomHotkeyIsAvailable == false {
            statusMessage = "\(zoomHotkeyPreference.modifier.title) zoom needs Accessibility access"
            return
        }

        guard recordingState.isActivelyRecording else {
            statusMessage = "Hold \(zoomShortcut) to zoom at \(String(format: "%.1f", Double(activeScale)))x"
            return
        }

        if isActive {
            statusMessage = "Zoom active at \(String(format: "%.1f", Double(activeScale)))x"
        } else {
            statusMessage = "Recording · Hold \(zoomShortcut) to zoom at \(String(format: "%.1f", Double(activeScale)))x"
        }
    }

    private func readyStatusMessage() -> String {
        RecordingStatusMessageBuilder.readyStatusMessage(
            microphoneEnabled: microphoneEnabled,
            microphoneLabel: selectedMicrophoneLabel,
            systemAudioEnabled: systemAudioEnabled,
            systemAudioCaptureMode: systemAudioCaptureMode,
            captureTargetKind: selectedTarget?.kind
        )
    }

    private func blockedCaptureSourceStatusMessage() -> String {
        switch permissionState.screenRecording {
        case .restartRequired:
            return systemAudioEnabled
                ? "Quit and reopen SuperScrec to finish enabling Screen & System Audio Recording."
                : "Quit and reopen SuperScrec to finish enabling Screen Recording."
        case .authorized:
            return readyStatusMessage()
        case .notDetermined:
            return systemAudioEnabled
                ? (systemAudioCaptureMode == .wholeMac
                    ? "Allow Screen & System Audio Recording to capture whole-Mac audio."
                    : "Allow Screen & System Audio Recording to load displays and capture source audio.")
                : "Allow Screen Recording to load displays and windows."
        case .denied, .unknown:
            return systemAudioEnabled
                ? (systemAudioCaptureMode == .wholeMac
                    ? "Enable Screen & System Audio Recording in System Settings to capture whole-Mac audio."
                    : "Enable Screen & System Audio Recording in System Settings to capture source audio.")
                : "Enable Screen Recording in System Settings to load displays and windows."
        }
    }

    private func persistZoomHotkeyPreference() {
        ZoomHotkeyPreferenceStore.save(zoomHotkeyPreference)
    }

    private func persistMicrophoneSelection() {
        MicrophoneSelectionStore.save(selectedMicrophoneSelection)
    }

    private func terminateApplication() {
        shouldTerminateAfterStop = false
        NSApp.terminate(nil)
    }

    private func showPresenterControls() {
        presenterHideTask?.cancel()
        presenterLastInteraction = Date()
        presenterControlsVisibility = .visible
    }

    private func syncPresenterOrigin(with frame: CGRect) {
        guard presenterDragOrigin == nil,
              let containerFrame = presenterContainerFrame
        else {
            return
        }

        let origin = CameraBubbleGeometry.normalizedOrigin(
            forBubbleRect: frame,
            in: containerFrame,
            layout: cameraLayout
        )
        guard origin != cameraLayout.origin else { return }

        cameraLayout.origin = origin
        recordingEngine.updateCameraLayout(cameraLayout)
    }

    private func schedulePresenterControlsHideIfNeeded() {
        presenterHideTask?.cancel()

        guard recordingState.isActivelyRecording,
              presenterHovering == false,
              isZoomHotkeyHeld == false,
              case .recording = recordingState
        else {
            return
        }

        presenterHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self else { return }
            guard self.presenterHovering == false,
                  self.isZoomHotkeyHeld == false,
                  case .recording = self.recordingState
            else {
                return
            }

            self.presenterControlsVisibility = .fading

            try? await Task.sleep(for: .milliseconds(200))
            guard self.presenterHovering == false,
                  self.isZoomHotkeyHeld == false,
                  case .recording = self.recordingState
            else {
                return
            }

            self.presenterControlsVisibility = .hidden
        }
    }
}

enum RecordingStatusMessageBuilder {
    static func readyStatusMessage(
        microphoneEnabled: Bool,
        microphoneLabel: String,
        systemAudioEnabled: Bool,
        systemAudioCaptureMode: SystemAudioCaptureMode,
        captureTargetKind: CaptureTarget.Kind?
    ) -> String {
        var segments = ["Ready"]

        if microphoneEnabled {
            segments.append("Mic: \(microphoneLabel)")
        }

        if systemAudioEnabled {
            switch systemAudioCaptureMode {
            case .selectedSource:
                switch captureTargetKind {
                case .window:
                    segments.append("App audio on")
                case .display, .none:
                    segments.append("System audio on")
                }
            case .wholeMac:
                segments.append("Mac audio on")
            }
        }

        return segments.joined(separator: " · ")
    }
}
