import AppKit
import SwiftUI

/// 毛玻璃质感浮动标注工具栏（嵌入全屏遮罩窗口，自动避让屏幕边缘且切换工具零跳动）
public struct FloatingToolbarView: View {
    public static let mainBarHeight: CGFloat = 40
    public static let reservedTotalHeight: CGFloat = 76

    @ObservedObject public var state: AnnotationToolbarState

    public var onUndo: () -> Void
    public var onRedo: () -> Void
    public var onSave: () -> Void
    public var onCopyAndFinish: () -> Void
    public var onCancel: () -> Void

    public init(
        state: AnnotationToolbarState,
        onUndo: @escaping () -> Void,
        onRedo: @escaping () -> Void,
        onSave: @escaping () -> Void,
        onCopyAndFinish: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.state = state
        self.onUndo = onUndo
        self.onRedo = onRedo
        self.onSave = onSave
        self.onCopyAndFinish = onCopyAndFinish
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if state.expandUpward {
                if state.activeTool != .select {
                    secondaryStyleRow
                }
                mainToolbarRow
            } else {
                mainToolbarRow
                if state.activeTool != .select {
                    secondaryStyleRow
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(
            height: Self.reservedTotalHeight,
            alignment: state.expandUpward ? .bottomTrailing : .topTrailing
        )
        .onHover { hovering in
            if hovering {
                NSCursor.arrow.set()
            }
        }
    }

    private var mainToolbarRow: some View {
        HStack(spacing: 4) {
            ForEach(AnnotationTool.allCases) { tool in
                Button {
                    if state.activeTool == tool && tool != .select {
                        state.activeTool = .select
                    } else {
                        state.activeTool = tool
                    }
                } label: {
                    Group {
                        if tool == .text {
                            TextToolIconShape()
                                .stroke(
                                    style: StrokeStyle(
                                        lineWidth: 1.65,
                                        lineCap: .round,
                                        lineJoin: .round
                                    )
                                )
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: tool.symbolName)
                                .font(.system(size: 13.5, weight: .medium))
                        }
                    }
                    .frame(width: 28, height: 28)
                    .foregroundStyle(state.activeTool == tool ? Color.white : Color.primary)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(state.activeTool == tool ? Color.accentColor : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .help(tool.title)
            }

            Divider()
                .frame(height: 18)
                .padding(.horizontal, 3)

            if state.isWindowSelection {
                Button {
                    state.useRoundedWindowCorners.toggle()
                    AppSettings.shared.windowRoundedCorners = state.useRoundedWindowCorners
                } label: {
                    Image(systemName: state.useRoundedWindowCorners ? "square.on.circle.fill" : "square")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 28)
                        .foregroundStyle(state.useRoundedWindowCorners ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(state.useRoundedWindowCorners ? "已启用窗口圆角裁剪（点击切换为直角）" : "直角窗口裁剪（点击启用圆角）")
            }

            Button(action: onUndo) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 26, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!state.canUndo)
            .opacity(state.canUndo ? 1.0 : 0.35)
            .help("撤销 (⌘Z)")

            Button(action: onRedo) {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 26, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!state.canRedo)
            .opacity(state.canRedo ? 1.0 : 0.35)
            .help("重做 (⌘⇧Z)")

            Divider()
                .frame(height: 18)
                .padding(.horizontal, 3)

            Button(action: onSave) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("保存为 PNG (⌘S)")

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.red)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("取消截图 (Esc)")

            Button(action: onCopyAndFinish) {
                Text("完成")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
                    .padding(.horizontal, 13)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.22, green: 0.80, blue: 0.38),
                                        Color(red: 0.15, green: 0.68, blue: 0.30)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.42), Color.white.opacity(0.12)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.8
                            )
                    )
                    .shadow(color: Color(red: 0.16, green: 0.72, blue: 0.32).opacity(0.32), radius: 4, y: 1.5)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help("复制到剪贴板并完成 (Enter / 双击)")
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }

    private var secondaryStyleRow: some View {
        HStack(spacing: 8) {
            // 3 档粗细/字号圆点
            HStack(spacing: 6) {
                ForEach(StrokeSize.allCases) { size in
                    Button {
                        state.strokeSize = size
                    } label: {
                        Circle()
                            .fill(state.strokeSize == size ? Color.primary : Color.secondary.opacity(0.5))
                            .frame(width: size.dotDiameter, height: size.dotDiameter)
                            .frame(width: 20, height: 20)
                            .background(
                                Circle()
                                    .strokeBorder(
                                        state.strokeSize == size ? Color.accentColor : Color.clear,
                                        lineWidth: 1.5
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            if state.activeTool != .mosaic {
                Divider()
                    .frame(height: 14)

                // 颜色预设
                HStack(spacing: 6) {
                    ForEach(AnnotationPaletteColor.presets) { color in
                        Button {
                            state.activeColor = color
                        } label: {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            state.activeColor == color ? Color.white : Color.black.opacity(0.25),
                                            lineWidth: state.activeColor == color ? 2.2 : 0.8
                                        )
                                )
                                .shadow(
                                    color: state.activeColor == color ? color.swiftUIColor.opacity(0.6) : .clear,
                                    radius: 3
                                )
                        }
                        .buttonStyle(.plain)
                        .help(color.name)
                    }
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
    }
}

/// 经典排版衬线「T」矢量文本工具图标（与 SF Symbols 13.5pt medium 线宽一致，且不受系统中文语言包影响）
private struct TextToolIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()

        // 顶部横梁与左右下垂衬线短耳
        p.move(to: CGPoint(x: w * 0.16, y: h * 0.31))
        p.addLine(to: CGPoint(x: w * 0.16, y: h * 0.15))
        p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.15))
        p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.31))

        // 中央主竖干
        p.move(to: CGPoint(x: w * 0.50, y: h * 0.15))
        p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.86))

        // 底部水平衬线托座
        p.move(to: CGPoint(x: w * 0.33, y: h * 0.86))
        p.addLine(to: CGPoint(x: w * 0.67, y: h * 0.86))

        return p
    }
}
