import SwiftUI

struct CameraLayoutPreview: View {
    let layout: CameraLayoutState
    let onDragStart: () -> Void
    let onDragChange: (CGSize, CGSize) -> Void
    let onDragEnd: () -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.appBackgroundTop.opacity(0.95),
                                Color.appBackground.opacity(0.92),
                                Color.appBackgroundBottom.opacity(0.98)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    .padding(18)

                cardView(in: geometry.size)
            }
            .overlay(alignment: .bottomLeading) {
                Text("Drag the presenter bubble anywhere inside the frame.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.appTextSecondary)
                    .padding(16)
            }
        }
    }

    @ViewBuilder
    private func cardView(in size: CGSize) -> some View {
        let frame = previewRect(in: size)
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.38), Color.white.opacity(0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(layout.showsBorder ? 0.9 : 0.25), lineWidth: layout.showsBorder ? 2 : 1)
            )
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .shadow(color: .black.opacity(0.20), radius: 16, y: 8)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if isDragging == false {
                            isDragging = true
                            onDragStart()
                        }
                        onDragChange(value.translation, size)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onDragEnd()
                    }
            )
    }

    private func previewRect(in size: CGSize) -> CGRect {
        let bubbleRect = CameraBubbleGeometry.bubbleRect(in: CGRect(origin: .zero, size: size), layout: layout)
        return CGRect(
            x: bubbleRect.minX,
            y: size.height - bubbleRect.maxY,
            width: bubbleRect.width,
            height: bubbleRect.height
        )
    }
}
