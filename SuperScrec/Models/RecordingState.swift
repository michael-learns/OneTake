import Foundation

enum RecordingState: Equatable {
    case idle
    case countdown(secondsRemaining: Int)
    case recording(startedAt: Date)
    case stopping
    case failed(message: String)

    var isActivelyRecording: Bool {
        if case .recording = self {
            return true
        }
        return false
    }

    var menuBarSymbolName: String {
        switch self {
        case .idle:
            return "record.circle"
        case .countdown:
            return "timer.circle"
        case .recording:
            return "record.circle.fill"
        case .stopping:
            return "externaldrive.badge.timemachine"
        case .failed:
            return "exclamationmark.circle"
        }
    }
}
