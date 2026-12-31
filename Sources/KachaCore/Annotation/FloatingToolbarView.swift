import AppKit
import SwiftUI

/// 毛玻璃质感浮动标注工具栏（全按钮满格矩形热区 + 悬停高亮反馈 + 切换零跳动）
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
                ToolbarIconButton(
                    isActive: state.activeTool == tool,
                    tooltip: tool.title
                ) {
                    if state.activeTool == tool && tool != .select {
                        state.activeTool = .select
                    } else {
                        state.activeTool = tool
                    }
                } content: {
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
            }

            Divider()
                .frame(height: 18)
                .padding(.horizontal, 3)

            if state.isWindowSelection {
                ToolbarIconButton(
                    isActive: false,
                    foreground: state.useRoundedWindowCorners ? Color.accentColor : Color.secondary,
                    tooltip: state.useRoundedWindowCorners ? "已启用窗口圆角裁剪（点击切换为直角）" : "直角窗口裁剪（点击启用圆角）"
                ) {
                    state.useRoundedWindowCorners.toggle()
                    AppSettings.shared.windowRoundedCorners = state.useRoundedWindowCorners
                } content: {
                    Image(systemName: state.useRoundedWindowCorners ? "square.on.circle.fill" : "square")
                        .font(.system(size: 13, weight: .medium))
                }
            }

            ToolbarIconButton(
                isActive: false,
                isDisabled: !state.canUndo,
                tooltip: "撤销 (⌘Z)",
                action: onUndo
            ) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .medium))
            }

            ToolbarIconButton(
                isActive: false,
                isDisabled: !state.canRedo,
                tooltip: "重做 (⌘⇧Z)",
                action: onRedo
            ) {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 13, weight: .medium))
            }

            Divider()
                .frame(height: 18)
                .padding(.horizontal, 3)

            ToolbarIconButton(
                isActive: false,
                tooltip: "保存为 PNG (⌘S)",
                action: onSave
            ) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 13.5, weight: .medium))
            }

            ToolbarIconButton(
                isActive: false,
                foreground: .red,
                tooltip: "取消截图 (Esc)",
                action: onCancel
            ) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
            }

            ToolbarFinishButton(action: onCopyAndFinish)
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
        HStack(spacing: 6) {
            // 3 档粗细/字号圆点（扩大满格 24x22 矩形热区）
            HStack(spacing: 2) {
                ForEach(StrokeSize.allCases) { size in
                    Button {
                        state.strokeSize = size
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(
                                    state.strokeSize == size ? Color.accentColor : Color.clear,
                                    lineWidth: 1.5
                                )
                                .frame(width: 20, height: 20)
                            Circle()
                                .fill(state.strokeSize == size ? Color.primary : Color.secondary.opacity(0.55))
                                .frame(width: size.dotDiameter, height: size.dotDiameter)
                        }
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ToolbarPressableStyle())
                }
            }

            if state.activeTool != .mosaic {
                Divider()
                    .frame(height: 14)

                // 颜色预设（扩大满格 22x22 矩形热区）
                HStack(spacing: 3) {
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
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ToolbarPressableStyle())
                        .help(color.name)
                    }
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
    }
}

/// 具有完整 28x28 无死角矩形点击热区、悬停高亮底色与按压反馈的工具栏按钮
private struct ToolbarIconButton<Content: View>: View {
    let isActive: Bool
    var isDisabled: Bool = false
    var foreground: Color? = nil
    let tooltip: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            content()
                .frame(width: 28, height: 28)
                .foregroundStyle(resolvedForeground)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(resolvedBackground)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarPressableStyle())
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.35 : 1.0)
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                NSCursor.arrow.set()
            }
        }
        .help(tooltip)
    }

    private var resolvedForeground: Color {
        if isActive {
            return .white
        }
        return foreground ?? .primary
    }

    private var resolvedBackground: Color {
        if isActive {
            return .accentColor
        }
        if isHovered && !isDisabled {
            return Color.primary.opacity(0.12)
        }
        return Color.white.opacity(0.001)
    }
}

/// 绿色「完成」主行动按钮（全区域点击响应 + 悬停微亮与按压反馈）
private struct ToolbarFinishButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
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
                                colors: isHovered
                                    ? [Color(red: 0.26, green: 0.85, blue: 0.42), Color(red: 0.18, green: 0.73, blue: 0.33)]
                                    : [Color(red: 0.22, green: 0.80, blue: 0.38), Color(red: 0.15, green: 0.68, blue: 0.30)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.45), Color.white.opacity(0.12)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                )
                .shadow(color: Color(red: 0.16, green: 0.72, blue: 0.32).opacity(0.32), radius: 4, y: 1.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarPressableStyle())
        .fixedSize(horizontal: true, vertical: false)
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                NSCursor.arrow.set()
            }
        }
        .help("复制到剪贴板并完成 (Enter / 双击)")
    }
}

/// 轻量按压反馈样式，强制整块矩形可点击，避免 .plain 样式在空心图形处漏点
private struct ToolbarPressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// 经典排版衬线「T」矢量文本工具图标（与 SF Symbols 13.5pt medium 线宽一致，且不受系统中文语言包影响）
private struct TextToolIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()

        p.move(to: CGPoint(x: w * 0.16, y: h * 0.31))
        p.addLine(to: CGPoint(x: w * 0.16, y: h * 0.15))
        p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.15))
        p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.31))

        p.move(to: CGPoint(x: w * 0.50, y: h * 0.15))
        p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.86))

        p.move(to: CGPoint(x: w * 0.33, y: h * 0.86))
        p.addLine(to: CGPoint(x: w * 0.67, y: h * 0.86))

        return p
    }
}
