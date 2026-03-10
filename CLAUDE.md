# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

SuperScrec is a macOS screen recording application (macOS 14.0+) built with SwiftUI and ScreenCaptureKit. It supports screen/window capture, webcam overlay, microphone + system audio mixing, zoom controls, and click highlighting.

## Build & Test Commands

The project uses XcodeGen (`project.yml`) to generate the Xcode project.

```bash
# Regenerate Xcode project after modifying project.yml
xcodegen generate

# Build
xcodebuild build -scheme SuperScrec -configuration Debug

# Run all tests
xcodebuild test -scheme SuperScrec

# Run a single test class
xcodebuild test -scheme SuperScrec -only-testing:SuperScrecTests/ZoomControllerTests

# Run a single test method
xcodebuild test -scheme SuperScrec -only-testing:SuperScrecTests/ZoomControllerTests/testZoomRampUp
```

Swift version: 6.0, strict concurrency: `minimal`.

## Architecture

**Pattern:** Model-View-Service with a central singleton (`AppState`).

### Layers

- **`App/`** — Entry point (`SuperScrecApp.swift`) and `AppState.swift` (~725 lines). `AppState` is the single source of truth: it owns recording lifecycle, permission state, camera/mic toggles, zoom hotkey preferences, and coordinates all services.

- **`Services/`** — Stateful business logic, each owns a narrow domain:
  - `RecordingEngine` — Orchestrates ScreenCaptureKit streams, asset writing, and camera compositing
  - `Compositor` — Blends screen frames + camera overlay + click highlights via CoreImage
  - `AssetWriterCoordinator` — Manages AVAssetWriter for MP4 output
  - `AudioMixerCoordinator` — Mixes microphone + system audio tracks
  - `CameraCaptureService` — Webcam capture via AVCaptureSession
  - `ScreenCaptureSourceProvider` — Discovers available displays and windows
  - `HUDWindowController` — Manages the floating presenter overlay window
  - `ShortcutManager` / `ModifierHotkeyMonitor` — Keyboard shortcut registration
  - `ZoomController` — Zoom state machine (ramp-up, hold, ramp-down)
  - `PermissionManager` — Wraps system permission APIs

- **`Models/`** — Value types and enums:
  - `RecordingState` — FSM: idle → countdown → recording → stopping → failed
  - `RecordingSessionConfig` — Immutable config snapshot passed to `RecordingEngine` at start
  - `ExportPreset` — Output resolution/codec/bitrate presets (1080p, 1440p, 4K)
  - `CameraLayout` / `CameraBubbleGeometry` — Camera bubble position math
  - `ZoomHotkeyPreference` — Persisted user hotkey choice
  - `PermissionRequirement` — Derives which permissions block recording

- **`Views/`** — SwiftUI views; interact with `AppState` via `@EnvironmentObject` or direct reference. No business logic lives here.

### Key Data Flow

1. User interaction → `AppState` method call
2. `AppState` updates `@Published` state and calls into services
3. Services operate independently, report back via callbacks/delegates to `AppState`
4. SwiftUI views re-render reactively from `@Published` properties

## Testing

Tests live in `SuperScrecTests/` and use XCTest. Tests cover:
- `CameraBubbleGeometryTests` — Bubble positioning math
- `ExportPresetTests` — Output sizing and aspect ratio logic
- `PermissionRequirementTests` — Permission blocking logic
- `ZoomControllerTests` — Zoom state machine transitions

Tests are unit tests against pure logic in Models and Services — no UI tests exist. New tests for `Models/` and `Services/` follow the same pattern.
