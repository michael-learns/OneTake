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
                // Dark glass preview background
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    }

                // Inner guide rectangle
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    .padding(16)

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
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.90))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        layout.showsBorder
                            ? Color.appAccent.opacity(0.70)
                            : Color.black.opacity(0.10),
                        lineWidth: layout.showsBorder ? 2 : 1
                    )
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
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
