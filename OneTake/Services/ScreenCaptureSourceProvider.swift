import CoreGraphics
import Foundation
import ScreenCaptureKit

struct ResolvedCaptureTarget {
    let target: CaptureTarget
    let filter: SCContentFilter
}

struct CaptureGeometryResolver {
    struct DisplayGeometry {
        let frame: CGRect
        let pixelSize: CGSize

        var scaleX: CGFloat {
            guard frame.width > 0 else { return 1 }
            return pixelSize.width / frame.width
        }

        var scaleY: CGFloat {
            guard frame.height > 0 else { return 1 }
            return pixelSize.height / frame.height
        }
    }

    static func pixelSize(for windowFrame: CGRect, displays: [DisplayGeometry]) -> CGSize {
        guard windowFrame.width > 0, windowFrame.height > 0 else {
            return CGSize(width: 2, height: 2)
        }

        let bestDisplay = displays.max { lhs, rhs in
            lhs.frame.intersection(windowFrame).area < rhs.frame.intersection(windowFrame).area
        }

        guard let bestDisplay else {
            return CGSize(width: max(windowFrame.width.rounded(), 2), height: max(windowFrame.height.rounded(), 2))
        }

        let scaledWidth = (windowFrame.width * bestDisplay.scaleX).rounded()
        let scaledHeight = (windowFrame.height * bestDisplay.scaleY).rounded()
        return CGSize(width: max(scaledWidth, 2), height: max(scaledHeight, 2))
    }
}

@MainActor
final class ScreenCaptureSourceProvider {
    private enum SourceReference {
        case display(SCDisplay)
        case window(SCWindow)
    }

    private var sourceReferences: [String: SourceReference] = [:]
    private var excludedApplications: [SCRunningApplication] = []
    private var displayGeometries: [CaptureGeometryResolver.DisplayGeometry] = []

    func refreshTargets() async throws -> [CaptureTarget] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var targets: [CaptureTarget] = []
        var references: [String: SourceReference] = [:]
        let displayGeometries = content.displays.map(Self.makeDisplayGeometry)
        excludedApplications = content.applications.filter(isCurrentApplication)

        for (index, display) in content.displays.enumerated() {
            let pixelSize = CGSize(width: display.width, height: display.height)
            let target = CaptureTarget(
                id: "display-\(display.displayID)",
                kind: .display,
                name: "Display \(index + 1)",
                detail: "\(Int(display.width)) × \(Int(display.height))",
                frame: display.frame,
                pixelSize: pixelSize
            )
            targets.append(target)
            references[target.id] = .display(display)
        }

        for window in content.windows
        where window.title?.isEmpty == false && isCurrentApplication(window.owningApplication) == false {
            let title = window.title ?? window.owningApplication?.applicationName ?? "Untitled Window"
            let appName = window.owningApplication?.applicationName ?? "Unknown App"
            let pixelSize = CaptureGeometryResolver.pixelSize(for: window.frame, displays: displayGeometries)
            let target = CaptureTarget(
                id: "window-\(window.windowID)",
                kind: .window,
                name: title,
                detail: appName,
                frame: window.frame,
                pixelSize: pixelSize
            )
            targets.append(target)
            references[target.id] = .window(window)
        }

        self.displayGeometries = displayGeometries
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
            let pixelSize = CGSize(width: display.width, height: display.height)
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
                pixelSize: pixelSize
            )
            return ResolvedCaptureTarget(
                target: target,
                filter: filter
            )
        case .window(let window):
            let pixelSize = CaptureGeometryResolver.pixelSize(
                for: window.frame,
                displays: displayGeometries
            )
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let title = window.title ?? window.owningApplication?.applicationName ?? "Window"
            let target = CaptureTarget(
                id: id,
                kind: .window,
                name: title,
                detail: window.owningApplication?.applicationName ?? "Unknown App",
                frame: window.frame,
                pixelSize: pixelSize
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

    private static func makeDisplayGeometry(_ display: SCDisplay) -> CaptureGeometryResolver.DisplayGeometry {
        CaptureGeometryResolver.DisplayGeometry(
            frame: display.frame,
            pixelSize: CGSize(width: display.width, height: display.height)
        )
    }
}

private extension CGRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
