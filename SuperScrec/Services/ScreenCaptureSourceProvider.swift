import Foundation
import ScreenCaptureKit

struct ResolvedCaptureTarget {
    let target: CaptureTarget
    let filter: SCContentFilter
}

@MainActor
final class ScreenCaptureSourceProvider {
    private enum SourceReference {
        case display(SCDisplay)
        case window(SCWindow)
    }

    private var sourceReferences: [String: SourceReference] = [:]
    private var excludedApplications: [SCRunningApplication] = []

    func refreshTargets() async throws -> [CaptureTarget] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var targets: [CaptureTarget] = []
        var references: [String: SourceReference] = [:]
        excludedApplications = content.applications.filter(isCurrentApplication)

        for (index, display) in content.displays.enumerated() {
            let target = CaptureTarget(
                id: "display-\(display.displayID)",
                kind: .display,
                name: "Display \(index + 1)",
                detail: "\(Int(display.width)) × \(Int(display.height))",
                frame: display.frame,
                pixelSize: CGSize(width: display.width, height: display.height)
            )
            targets.append(target)
            references[target.id] = .display(display)
        }

        for window in content.windows
        where window.title?.isEmpty == false && isCurrentApplication(window.owningApplication) == false {
            let title = window.title ?? window.owningApplication?.applicationName ?? "Untitled Window"
            let appName = window.owningApplication?.applicationName ?? "Unknown App"
            let target = CaptureTarget(
                id: "window-\(window.windowID)",
                kind: .window,
                name: title,
                detail: appName,
                frame: window.frame,
                pixelSize: window.frame.size
            )
            targets.append(target)
            references[target.id] = .window(window)
        }

        sourceReferences = references
        return targets.sorted {
            if $0.kind != $1.kind {
                return $0.kind == .display
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func resolveTarget(id: String) throws -> ResolvedCaptureTarget {
        guard let reference = sourceReferences[id] else {
            throw RecordingEngineError.captureTargetUnavailable
        }

        switch reference {
        case .display(let display):
            let filter = SCContentFilter(
                display: display,
                excludingApplications: excludedApplications,
                exceptingWindows: []
            )
            let target = CaptureTarget(
                id: id,
                kind: .display,
                name: "Display",
                detail: "\(Int(display.width)) × \(Int(display.height))",
                frame: display.frame,
                pixelSize: CGSize(width: display.width, height: display.height)
            )
            return ResolvedCaptureTarget(
                target: target,
                filter: filter
            )
        case .window(let window):
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let title = window.title ?? window.owningApplication?.applicationName ?? "Window"
            let target = CaptureTarget(
                id: id,
                kind: .window,
                name: title,
                detail: window.owningApplication?.applicationName ?? "Unknown App",
                frame: window.frame,
                pixelSize: window.frame.size
            )
            return ResolvedCaptureTarget(
                target: target,
                filter: filter
            )
        }
    }

    private func isCurrentApplication(_ application: SCRunningApplication?) -> Bool {
        guard let application else { return false }
        let bundleIdentifier = Bundle.main.bundleIdentifier
        let appName = Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String

        return application.bundleIdentifier == bundleIdentifier
            || application.applicationName == appName
    }
}
