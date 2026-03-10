import SwiftUI

struct FloatingHUDView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                bubbleBackground

                if let image = appState.overlayPreviewState.image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholderView
                }

                if showsCompactStatus {
                    compactStatus
                        .padding(12)
                }

                controlsOverlay
                    .opacity(controlsOpacity)
                    .animation(.easeOut(duration: 0.2), value: appState.presenterControlsVisibility)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: CameraBubbleGeometry.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CameraBubbleGeometry.cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
            .contentShape(RoundedRectangle(cornerRadius: CameraBubbleGeometry.cornerRadius, style: .continuous))
            .onHover { appState.setPresenterHovering($0) }
            .onTapGesture {
                appState.notePresenterInteraction()
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { _ in
                        if NSEvent.pressedMouseButtons == 0 { return }
                        if appState.presenterIsDragging == false {
                            appState.beginPresenterDrag(at: NSEvent.mouseLocation)
                        }
                        appState.updatePresenterDrag(at: NSEvent.mouseLocation)
                    }
                    .onEnded { _ in
                        appState.endPresenterDrag()
                    }
            )
        }
    }

    private var bubbleBackground: some View {
        LinearGradient(
            colors: [
                Color.appBackgroundTop.opacity(0.84),
                Color.appBackgroundBottom.opacity(0.74)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var placeholderView: some View {
        ZStack {
            bubbleBackground
            VStack(alignment: .leading, spacing: 6) {
                Text(titleText)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(placeholderSubtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.appTextSecondary)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(16)
        }
    }

    private var controlsOverlay: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Label(previewTitle, systemImage: previewSymbol)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        .ultraThinMaterial,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )

                Spacer()

                HStack(spacing: 8) {
                    Circle()
                        .fill(recordingIndicatorColor)
                        .frame(width: 8, height: 8)

                    if case .recording(let startedAt) = appState.recordingState {
                        TimelineView(.periodic(from: startedAt, by: 1)) { context in
                            Text(elapsedText(since: startedAt, now: context.date))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        }
                    } else {
                        Text(titleText)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
            }

            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "Zoom %.1fx", Double(activeZoomScale)))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Hold \(appState.zoomShortcutDisplayCompact)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(appState.isZoomHotkeyHeld ? Color.white : Color.white.opacity(0.7))
                    }

                    Spacer()

                    if appState.isZoomHotkeyHeld {
                        Text("Live Focus")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )
                    }
                }

                HStack(spacing: 8) {
                    controlButton(systemName: appState.recordingState.isActivelyRecording ? "stop.fill" : "xmark", tint: .red) {
                        appState.notePresenterInteraction()
                        appState.toggleRecording()
                    }
                    controlButton(systemName: appState.cameraEnabled ? "video.fill" : "video.slash.fill", tint: .white) {
                        appState.toggleCamera()
                    }
                    controlButton(systemName: appState.microphoneEnabled ? "mic.fill" : "mic.slash.fill", tint: .white) {
                        appState.toggleMicrophone()
                    }
                    controlButton(systemName: "plus.magnifyingglass", tint: .white) {
                        appState.cycleZoomLevel()
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.04),
                        Color.black.opacity(0.52)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .padding(12)
        .allowsHitTesting(appState.presenterControlsVisibility != .hidden)
    }

    private func controlButton(systemName: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var compactStatus: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(recordingIndicatorColor)
                .frame(width: 8, height: 8)

            if case .recording(let startedAt) = appState.recordingState {
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    Text(elapsedText(since: startedAt, now: context.date))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var controlsOpacity: Double {
        switch appState.presenterControlsVisibility {
        case .visible:
            return 1
        case .fading:
            return 0
        case .hidden:
            return 0
        }
    }

    private var showsCompactStatus: Bool {
        appState.presenterControlsVisibility == .hidden && appState.recordingState.isActivelyRecording
    }

    private var previewTitle: String {
        switch appState.overlayPreviewState.mode {
        case .empty:
            return titleText
        case .camera:
            return "Camera"
        case .zoom:
            return String(format: "Zoom %.1fx", Double(activeZoomScale))
        }
    }

    private var previewSymbol: String {
        switch appState.overlayPreviewState.mode {
        case .zoom:
            return "plus.magnifyingglass"
        case .camera, .empty:
            return "video.fill"
        }
    }

    private var titleText: String {
        switch appState.recordingState {
        case .idle:
            return "Ready"
        case .countdown(let secondsRemaining):
            return "Starting in \(secondsRemaining)"
        case .recording:
            return "Recording"
        case .stopping:
            return "Finalizing"
        case .failed:
            return "Failed"
        }
    }

    private var placeholderSubtitle: String {
        switch appState.recordingState {
        case .countdown:
            return "The presenter bubble will appear here while recording."
        case .recording:
            return "Waiting for camera or zoom preview."
        case .stopping:
            return "Saving recording…"
        case .idle, .failed:
            return "Camera preview appears here during recording and switches to zoom while you hold the focus shortcut."
        }
    }

    private var activeZoomScale: CGFloat {
        appState.overlayPreviewState.activeZoomScale > appState.selectedZoomScale
            ? appState.overlayPreviewState.activeZoomScale
            : appState.selectedZoomScale
    }

    private var borderColor: Color {
        appState.isZoomHotkeyHeld
            ? Color.white.opacity(0.58)
            : Color.white.opacity(0.24)
    }

    private var recordingIndicatorColor: Color {
        appState.recordingState.isActivelyRecording ? .red : .white.opacity(0.65)
    }

    private func elapsedText(since startedAt: Date, now: Date) -> String {
        let total = Int(now.timeIntervalSince(startedAt))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
