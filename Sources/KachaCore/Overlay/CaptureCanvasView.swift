import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

/// 支持非激活悬浮面板下首次点击即响应按钮（不吞第一下点击）的 NSHostingView 子类
public final class ToolbarHostingView<Content: View>: NSHostingView<Content> {
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
public protocol CaptureCanvasViewDelegate: AnyObject {
    func canvasDidActivate(_ canvas: CaptureCanvasView)
    func canvasDidBeginSelection(_ canvas: CaptureCanvasView)
    func canvasRequestCopyAndFinish(
        _ canvas: CaptureCanvasView,
        selectionRect: CGRect,
        annotations: [AnnotationItem],
        pixellatedImage: CGImage?,
        roundCorners: Bool
    )
    func canvasRequestSave(
        _ canvas: CaptureCanvasView,
        selectionRect: CGRect,
        annotations: [AnnotationItem],
        pixellatedImage: CGImage?,
        roundCorners: Bool
    )
    func canvasRequestCancel(_ canvas: CaptureCanvasView)
    func canvasDidCopyColorHex(_ canvas: CaptureCanvasView, hex: String)
}

/// 承载单块屏幕冻结帧、窗口吸附、8 控制点选区、像素放大镜及全部矢量/马赛克标注交互的核心视图
@MainActor
public final class CaptureCanvasView: NSView, NSTextFieldDelegate {
    private enum Phase {
        case hoveringWindow
        case draggingNewSelection(start: CGPoint)
        case editing
        case resizingSelection(handle: ResizeHandle, initialRect: CGRect, start: CGPoint)
        case movingSelection(initialRect: CGRect, start: CGPoint)
        case drawingAnnotation(start: CGPoint)
        case movingAnnotation(id: UUID, lastPoint: CGPoint)
    }

    public let snapshot: ScreenSnapshot
    public weak var delegate: CaptureCanvasViewDelegate?

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var phase: Phase = .hoveringWindow
    private var cursorLocation: CGPoint?
    private var hoveredWindow: CapturedWindowInfo?
    public private(set) var selectionRect: CGRect = .zero

    // 标注与撤销管理
    public let toolbarState = AnnotationToolbarState()
    private let canvasUndoManager = UndoManager()
    private var annotations: [AnnotationItem] = []
    private var activeDraft: AnnotationItem?
    private var selectedAnnotationID: UUID?
    private var pixellatedCache: CGImage?

    // 内联文字编辑器
    private var activeTextField: NSTextField?
    private var activeTextOrigin: CGPoint = .zero

    // SwiftUI 毛玻璃浮动工具栏宿主视图
    private var toolbarHostingView: NSHostingView<FloatingToolbarView>?
    private var trackingArea: NSTrackingArea?
    private var cancellables = Set<AnyCancellable>()

    public init(snapshot: ScreenSnapshot) {
        self.snapshot = snapshot
        super.init(frame: CGRect(origin: .zero, size: snapshot.screenFrame.size))
        setupToolbar()
        bindToolbarState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Setup

    private func setupToolbar() {
        let toolbarView = FloatingToolbarView(
            state: toolbarState,
            onUndo: { [weak self] in self?.performUndo() },
            onRedo: { [weak self] in self?.performRedo() },
            onSave: { [weak self] in self?.requestSave() },
            onCopyAndFinish: { [weak self] in self?.requestCopyAndFinish() },
            onCancel: { [weak self] in self?.delegate?.canvasRequestCancel(self!) }
        )
        let hosting = ToolbarHostingView(rootView: toolbarView)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.clipsToBounds = false
        hosting.isHidden = true
        addSubview(hosting)
        self.toolbarHostingView = hosting
    }

    private func bindToolbarState() {
        toolbarState.$activeTool
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.commitActiveTextEditorIfNeeded()
                self.selectedAnnotationID = nil
                self.needsDisplay = true
            }
            .store(in: &cancellables)

        toolbarState.$activeColor
            .receive(on: RunLoop.main)
            .sink { [weak self] newColor in
                guard let self = self else { return }
                self.activeTextField?.textColor = newColor.nsColor
                if let selectedID = self.selectedAnnotationID,
                   let idx = self.annotations.firstIndex(where: { $0.id == selectedID }) {
                    self.annotations[idx].color = newColor
                    self.needsDisplay = true
                }
            }
            .store(in: &cancellables)

        toolbarState.$strokeSize
            .receive(on: RunLoop.main)
            .sink { [weak self] newSize in
                guard let self = self else { return }
                if let tf = self.activeTextField {
                    tf.font = NSFont.systemFont(ofSize: newSize.fontSize, weight: .semibold)
                    self.resizeTextFieldToFit(tf)
                }
            }
            .store(in: &cancellables)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    /// 当用户在另一块显示器上开始选区时，重置当前显示器的选区状态
    public func clearSelectionFromOtherScreen() {
        commitActiveTextEditorIfNeeded()
        selectionRect = .zero
        hoveredWindow = nil
        cursorLocation = nil
        annotations.removeAll()
        activeDraft = nil
        selectedAnnotationID = nil
        canvasUndoManager.removeAllActions()
        syncUndoState()
        phase = .hoveringWindow
        toolbarHostingView?.isHidden = true
        needsDisplay = true
    }

    public func clearHoverState() {
        if case .hoveringWindow = phase {
            cursorLocation = nil
            hoveredWindow = nil
            needsDisplay = true
        }
    }

    // MARK: - Drawing

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. 绘制全屏静态冻结底图
        ctx.drawImageInFlippedContext(snapshot.cgImage, in: bounds)

        // 2. 确定当前高亮亮区（已建立的选区 或 悬停命中的窗口）
        let highlightRect: CGRect?
        switch phase {
        case .hoveringWindow:
            highlightRect = hoveredWindow?.localFrame
        default:
            highlightRect = selectionRect.width > 0 && selectionRect.height > 0 ? selectionRect : nil
        }

        // 3. 绘制压暗半透明遮罩（挖空亮区）
        ctx.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)
        if let clearRect = highlightRect {
            maskPath.addRect(clearRect)
        }
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.46).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        // 4. 绘制标注内容（仅在选区内渲染）
        if selectionRect.width > 0 && selectionRect.height > 0 {
            AnnotationRenderer.renderAll(
                items: annotations,
                activeDraft: activeDraft,
                selectedItemID: selectedAnnotationID,
                in: ctx,
                clipRect: selectionRect,
                canvasSize: bounds.size,
                pixellatedImage: pixellatedCache
            )
        }

        // 5. 绘制窗口吸附高亮框 或 选区边框 + 8 控制柄 + 尺寸胶囊
        switch phase {
        case .hoveringWindow:
            if let win = hoveredWindow {
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.systemCyan.cgColor)
                ctx.setLineWidth(2.0)
                ctx.stroke(win.localFrame.insetBy(dx: 1, dy: 1))
                ctx.restoreGState()
                drawWindowTitleBadge(for: win, in: ctx)
            }
            if let cursor = cursorLocation {
                LoupeRenderer.drawLoupe(
                    in: ctx,
                    cursorPoint: cursor,
                    canvasBounds: bounds,
                    snapshotImage: snapshot.cgImage,
                    activeSizeDisplay: hoveredWindow?.localFrame.size
                )
            }

        case .draggingNewSelection:
            drawSelectionFrameAndHandles(in: ctx, showHandles: false)
            LoupeRenderer.drawDimensionBadge(
                in: ctx,
                selection: selectionRect,
                scaleFactor: snapshot.scaleFactor,
                canvasBounds: bounds
            )
            if let cursor = cursorLocation {
                LoupeRenderer.drawLoupe(
                    in: ctx,
                    cursorPoint: cursor,
                    canvasBounds: bounds,
                    snapshotImage: snapshot.cgImage,
                    activeSizeDisplay: selectionRect.size
                )
            }

        case .resizingSelection:
            drawSelectionFrameAndHandles(in: ctx, showHandles: true)
            LoupeRenderer.drawDimensionBadge(
                in: ctx,
                selection: selectionRect,
                scaleFactor: snapshot.scaleFactor,
                canvasBounds: bounds
            )
            if let cursor = cursorLocation {
                LoupeRenderer.drawLoupe(
                    in: ctx,
                    cursorPoint: cursor,
                    canvasBounds: bounds,
                    snapshotImage: snapshot.cgImage,
                    activeSizeDisplay: selectionRect.size
                )
            }

        case .editing, .movingSelection, .drawingAnnotation, .movingAnnotation:
            drawSelectionFrameAndHandles(in: ctx, showHandles: true)
            LoupeRenderer.drawDimensionBadge(
                in: ctx,
                selection: selectionRect,
                scaleFactor: snapshot.scaleFactor,
                canvasBounds: bounds
            )
        }
    }

    private func drawSelectionFrameAndHandles(in ctx: CGContext, showHandles: Bool) {
        guard selectionRect.width > 0, selectionRect.height > 0 else { return }
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(selectionRect)

        if showHandles {
            let handleRadius: CGFloat = 4.5
            for handle in ResizeHandle.allCases {
                let pt = handle.point(in: selectionRect)
                let dotRect = CGRect(
                    x: pt.x - handleRadius,
                    y: pt.y - handleRadius,
                    width: handleRadius * 2,
                    height: handleRadius * 2
                )
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: dotRect)
                ctx.setStrokeColor(NSColor.systemBlue.cgColor)
                ctx.setLineWidth(1.2)
                ctx.strokeEllipse(in: dotRect)
            }
        }
        ctx.restoreGState()
    }

    private func drawWindowTitleBadge(for win: CapturedWindowInfo, in ctx: CGContext) {
        let w = Int(win.localFrame.width.rounded())
        let h = Int(win.localFrame.height.rounded())
        let label = win.ownerName.isEmpty ? "\(w) × \(h)" : "\(win.ownerName)  \(w) × \(h)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (label as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 9
        let padY: CGFloat = 4
        let bw = size.width + padX * 2
        let bh = size.height + padY * 2
        var bx = win.localFrame.minX + 8
        var by = win.localFrame.minY + 8
        bx = min(max(bx, bounds.minX + 6), bounds.maxX - bw - 6)
        by = min(max(by, bounds.minY + 6), bounds.maxY - bh - 6)

        let badgeRect = CGRect(x: bx, y: by, width: bw, height: bh)
        let path = CGPath(roundedRect: badgeRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.88).cgColor)
        ctx.fillPath()
        (label as NSString).draw(at: CGPoint(x: bx + padX, y: by + padY), withAttributes: attrs)
        ctx.restoreGState()
    }

    // MARK: - Mouse Events

    public override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorLocation = pt
        delegate?.canvasDidActivate(self)

        switch phase {
        case .hoveringWindow:
            hoveredWindow = snapshot.topWindow(at: pt)
            NSCursor.crosshair.set()
            needsDisplay = true

        case .editing:
            updateCursorForEditing(at: pt)

        default:
            break
        }
    }

    public override func mouseExited(with event: NSEvent) {
        clearHoverState()
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        delegate?.canvasDidActivate(self)

        let pt = convert(event.locationInWindow, from: nil)
        cursorLocation = pt

        // 若有正在编辑的内联文字框，点击外部先固化提交
        if activeTextField != nil {
            commitActiveTextEditorIfNeeded()
            return
        }

        switch phase {
        case .hoveringWindow:
            hoveredWindow = snapshot.topWindow(at: pt)
            phase = .draggingNewSelection(start: pt)
            toolbarHostingView?.isHidden = true

        case .editing:
            // 0. 若点击落在浮动工具栏周边安全区内，不触发选区重置
            if isPointOverToolbar(pt) {
                NSCursor.arrow.set()
                return
            }

            // 1. 优先检查是否点中 8 个选区缩放控制柄
            if let handle = SelectionGeometry.hitTestHandle(at: pt, in: selectionRect) {
                phase = .resizingSelection(handle: handle, initialRect: selectionRect, start: pt)
                toolbarHostingView?.isHidden = true
                return
            }

            // 2. 若点击在选区外部空白处，允许重新拉框选区
            if !selectionRect.contains(pt) {
                clearAnnotationsForNewSelection()
                phase = .draggingNewSelection(start: pt)
                toolbarHostingView?.isHidden = true
                needsDisplay = true
                return
            }

            // 3. 选区内部点击：根据当前激活的工具分支处理
            handleMouseDownInsideSelection(at: pt, clickCount: event.clickCount)

        default:
            break
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorLocation = pt

        switch phase {
        case .draggingNewSelection(let start):
            if hypot(pt.x - start.x, pt.y - start.y) >= 3.0 || selectionRect != .zero {
                if selectionRect == .zero {
                    delegate?.canvasDidBeginSelection(self)
                }
                selectionRect = CoordinateConverter.clampedSelectionRect(from: start, to: pt, in: bounds)
                toolbarState.isWindowSelection = false
                needsDisplay = true
            }

        case .resizingSelection(let handle, let initialRect, let start):
            let delta = CGSize(width: pt.x - start.x, height: pt.y - start.y)
            selectionRect = SelectionGeometry.resizedRect(
                initialRect: initialRect,
                handle: handle,
                delta: delta,
                in: bounds
            )
            toolbarState.isWindowSelection = false
            needsDisplay = true

        case .movingSelection(let initialRect, let start):
            NSCursor.closedHand.set()
            let delta = CGSize(width: pt.x - start.x, height: pt.y - start.y)
            let newRect = SelectionGeometry.movedRect(initialRect: initialRect, delta: delta, in: bounds)
            if abs(newRect.minX - initialRect.minX) > 0.5 || abs(newRect.minY - initialRect.minY) > 0.5 {
                toolbarState.isWindowSelection = false
            }
            selectionRect = newRect
            needsDisplay = true

        case .drawingAnnotation(let start):
            updateDraftAnnotation(from: start, to: pt)
            needsDisplay = true

        case .movingAnnotation(let id, let lastPoint):
            if let idx = annotations.firstIndex(where: { $0.id == id }) {
                let delta = CGSize(width: pt.x - lastPoint.x, height: pt.y - lastPoint.y)
                annotations[idx].translate(by: delta)
                phase = .movingAnnotation(id: id, lastPoint: pt)
                needsDisplay = true
            }

        default:
            break
        }
    }

    public override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorLocation = pt

        switch phase {
        case .draggingNewSelection(let start):
            let dragDist = hypot(pt.x - start.x, pt.y - start.y)
            if dragDist < 3.0 {
                // 单击：若有悬停命中的窗口则一键锁定该窗口；双击无窗口桌面则选中全屏
                if let win = hoveredWindow {
                    delegate?.canvasDidBeginSelection(self)
                    selectionRect = win.localFrame
                    toolbarState.isWindowSelection = true
                    enterEditingPhase()
                } else if event.clickCount >= 2 {
                    delegate?.canvasDidBeginSelection(self)
                    selectionRect = bounds
                    toolbarState.isWindowSelection = false
                    enterEditingPhase()
                } else {
                    selectionRect = .zero
                    phase = .hoveringWindow
                }
            } else if selectionRect.width >= 6 && selectionRect.height >= 6 {
                enterEditingPhase()
            } else {
                selectionRect = .zero
                phase = .hoveringWindow
            }
            needsDisplay = true

        case .resizingSelection, .movingSelection:
            enterEditingPhase()
            needsDisplay = true

        case .drawingAnnotation:
            if let draft = activeDraft, isMeaningfulAnnotation(draft) {
                appendAnnotationWithUndo(draft)
            }
            activeDraft = nil
            enterEditingPhase()
            needsDisplay = true

        case .movingAnnotation:
            enterEditingPhase()
            needsDisplay = true

        default:
            break
        }
    }

    public override func rightMouseDown(with event: NSEvent) {
        if activeTextField != nil {
            commitActiveTextEditorIfNeeded()
            return
        }
        delegate?.canvasRequestCancel(self)
    }

    // MARK: - Annotation Interaction Helpers

    private func handleMouseDownInsideSelection(at pt: CGPoint, clickCount: Int) {
        // 双击选区空白处（在 select 工具下或尚未添加标注时）快速完成复制
        if clickCount == 2 && (toolbarState.activeTool == .select || annotations.isEmpty) && toolbarState.activeTool != .counter && toolbarState.activeTool != .text {
            requestCopyAndFinish()
            return
        }

        // 在选择工具下：支持点选已有矢量标注进行拖拽移动，否则拖拽移动整个选区
        if toolbarState.activeTool == .select {
            if let hit = annotations.reversed().first(where: { $0.hitTest(pt) }) {
                selectedAnnotationID = hit.id
                phase = .movingAnnotation(id: hit.id, lastPoint: pt)
                needsDisplay = true
            } else {
                selectedAnnotationID = nil
                NSCursor.closedHand.set()
                phase = .movingSelection(initialRect: selectionRect, start: pt)
                toolbarHostingView?.isHidden = true
                needsDisplay = true
            }
            return
        }

        // 若点中已有序号徽章或文字，也允许直接拖动微调位置
        if let hit = annotations.reversed().first(where: {
            if case .text = $0.payload { return $0.hitTest(pt) }
            if case .counter = $0.payload { return $0.hitTest(pt) }
            return false
        }), toolbarState.activeTool != .mosaic {
            selectedAnnotationID = hit.id
            phase = .movingAnnotation(id: hit.id, lastPoint: pt)
            needsDisplay = true
            return
        }

        selectedAnnotationID = nil

        switch toolbarState.activeTool {
        case .select:
            break

        case .counter:
            let nextNum = nextCounterNumber()
            let item = AnnotationItem(
                color: toolbarState.activeColor,
                lineWidth: toolbarState.strokeSize.lineWidth,
                payload: .counter(
                    center: pt,
                    number: nextNum,
                    radius: toolbarState.strokeSize.badgeRadius
                )
            )
            appendAnnotationWithUndo(item)
            needsDisplay = true

        case .text:
            beginInlineTextEditing(at: pt)

        case .mosaic:
            ensurePixellatedCache()
            activeDraft = AnnotationItem(
                color: toolbarState.activeColor,
                lineWidth: toolbarState.strokeSize.lineWidth,
                payload: .mosaic(points: [pt], brushWidth: toolbarState.strokeSize.mosaicBrushWidth)
            )
            toolbarHostingView?.isHidden = true
            phase = .drawingAnnotation(start: pt)
            needsDisplay = true

        case .rectangle, .ellipse, .arrow:
            toolbarHostingView?.isHidden = true
            phase = .drawingAnnotation(start: pt)
        }
    }

    private func updateDraftAnnotation(from start: CGPoint, to current: CGPoint) {
        let clamped = CGPoint(
            x: min(max(current.x, selectionRect.minX), selectionRect.maxX),
            y: min(max(current.y, selectionRect.minY), selectionRect.maxY)
        )

        switch toolbarState.activeTool {
        case .rectangle:
            let rect = CoordinateConverter.clampedSelectionRect(from: start, to: clamped, in: selectionRect)
            activeDraft = AnnotationItem(
                color: toolbarState.activeColor,
                lineWidth: toolbarState.strokeSize.lineWidth,
                payload: .rectangle(rect)
            )

        case .ellipse:
            let rect = CoordinateConverter.clampedSelectionRect(from: start, to: clamped, in: selectionRect)
            activeDraft = AnnotationItem(
                color: toolbarState.activeColor,
                lineWidth: toolbarState.strokeSize.lineWidth,
                payload: .ellipse(rect)
            )

        case .arrow:
            activeDraft = AnnotationItem(
                color: toolbarState.activeColor,
                lineWidth: toolbarState.strokeSize.lineWidth,
                payload: .arrow(start: start, end: clamped)
            )

        case .mosaic:
            if var draft = activeDraft, case .mosaic(var pts, let width) = draft.payload {
                if let last = pts.last, hypot(clamped.x - last.x, clamped.y - last.y) >= 2.5 {
                    pts.append(clamped)
                    draft.payload = .mosaic(points: pts, brushWidth: width)
                    activeDraft = draft
                }
            }

        default:
            break
        }
    }

    private func isMeaningfulAnnotation(_ item: AnnotationItem) -> Bool {
        switch item.payload {
        case .rectangle(let r), .ellipse(let r):
            return r.width >= 3 && r.height >= 3
        case .arrow(let s, let e):
            return hypot(e.x - s.x, e.y - s.y) >= 6
        case .mosaic(let pts, _):
            return !pts.isEmpty
        case .counter, .text:
            return true
        }
    }

    private func nextCounterNumber() -> Int {
        let existingNumbers = annotations.compactMap { item -> Int? in
            if case .counter(_, let num, _) = item.payload { return num }
            return nil
        }
        return (existingNumbers.max() ?? 0) + 1
    }

    private func ensurePixellatedCache() {
        guard pixellatedCache == nil else { return }
        pixellatedCache = AnnotationRenderer.generatePixellatedImage(
            from: snapshot.cgImage,
            pixelScale: 18.0 * snapshot.scaleFactor
        )
    }

    private func enterEditingPhase() {
        phase = .editing
        repositionToolbar()
        toolbarHostingView?.isHidden = false
        if let cursor = cursorLocation {
            updateCursorForEditing(at: cursor)
        }
        // 下一轮主线程微校准一次宽度（应对首次切换窗口圆角按钮后 SwiftUI intrinsic 宽度更新），确保严格右对齐
        DispatchQueue.main.async { [weak self] in
            guard let self = self, case .editing = self.phase else { return }
            self.repositionToolbar()
        }
    }

    public static func measureToolbarWidth(_ hosting: NSHostingView<FloatingToolbarView>, fallbackWindowMode: Bool) -> CGFloat {
        let fitting = hosting.fittingSize
        if fitting.width > 100 && fitting.width < 1500 {
            return ceil(fitting.width)
        }
        let intrinsic = hosting.intrinsicContentSize
        if intrinsic.width > 100 && intrinsic.width < 1500 {
            return ceil(intrinsic.width)
        }
        return fallbackWindowMode ? 416 : 384
    }

    private func repositionToolbar() {
        guard let hosting = toolbarHostingView,
              selectionRect.width > 0,
              selectionRect.height > 0 else {
            return
        }
        hosting.layoutSubtreeIfNeeded()
        let exactWidth = Self.measureToolbarWidth(hosting, fallbackWindowMode: toolbarState.isWindowSelection)
        let size = CGSize(
            width: exactWidth,
            height: FloatingToolbarView.reservedTotalHeight
        )
        let placement = SelectionGeometry.floatingToolbarPlacement(
            for: selectionRect,
            toolbarSize: size,
            mainBarHeight: FloatingToolbarView.mainBarHeight,
            in: bounds
        )
        if toolbarState.expandUpward != placement.expandUpward {
            toolbarState.expandUpward = placement.expandUpward
            hosting.layoutSubtreeIfNeeded()
        }
        hosting.frame = CGRect(origin: placement.origin, size: size)
    }

    private func clearAnnotationsForNewSelection() {
        commitActiveTextEditorIfNeeded()
        annotations.removeAll()
        activeDraft = nil
        selectedAnnotationID = nil
        toolbarState.activeTool = .select
        canvasUndoManager.removeAllActions()
        syncUndoState()
    }

    private func isPointOverToolbar(_ pt: CGPoint) -> Bool {
        guard let hosting = toolbarHostingView, !hosting.isHidden else {
            return false
        }
        if toolbarState.activeTool == .select {
            // 在移动模式下仅主工具栏一行可见（高约 42pt），根据展开方向定位可见行区域，预留空白区不拦截画布点击
            let barH = min(FloatingToolbarView.mainBarHeight + 2, hosting.frame.height)
            let visibleY = toolbarState.expandUpward
                ? (hosting.frame.maxY - barH)
                : hosting.frame.minY
            let mainBarRect = CGRect(
                x: hosting.frame.minX,
                y: visibleY,
                width: hosting.frame.width,
                height: barH
            )
            return mainBarRect.insetBy(dx: -6, dy: -6).contains(pt)
        }
        return hosting.frame.insetBy(dx: -6, dy: -6).contains(pt)
    }

    private func updateCursorForEditing(at pt: CGPoint) {
        if isPointOverToolbar(pt) {
            NSCursor.arrow.set()
            return
        }
        if let tf = activeTextField, tf.frame.contains(pt) {
            NSCursor.iBeam.set()
            return
        }
        if let handle = SelectionGeometry.hitTestHandle(at: pt, in: selectionRect) {
            handle.cursor.set()
        } else if selectionRect.contains(pt) {
            switch toolbarState.activeTool {
            case .select:
                NSCursor.openHand.set()
            case .text:
                NSCursor.iBeam.set()
            default:
                NSCursor.crosshair.set()
            }
        } else {
            // 已建立选区后，移出选区外部（含前往下方工具栏途中）统一显示标准箭头光标，不再显示十字架
            NSCursor.arrow.set()
        }
    }

    // MARK: - Inline Text Editor

    private func beginInlineTextEditing(at pt: CGPoint) {
        commitActiveTextEditorIfNeeded()
        let fontSize = toolbarState.strokeSize.fontSize
        let origin = CGPoint(x: pt.x, y: max(selectionRect.minY + 2, pt.y - fontSize * 0.6))
        activeTextOrigin = origin

        let tf = NSTextField(frame: CGRect(x: origin.x, y: origin.y, width: 160, height: fontSize + 10))
        tf.isBordered = false
        tf.drawsBackground = true
        tf.backgroundColor = NSColor.black.withAlphaComponent(0.35)
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        tf.textColor = toolbarState.activeColor.nsColor
        tf.placeholderString = "输入文字…"
        tf.delegate = self
        addSubview(tf)
        window?.makeFirstResponder(tf)
        activeTextField = tf
    }

    public func controlTextDidChange(_ obj: Notification) {
        if let tf = activeTextField {
            resizeTextFieldToFit(tf)
        }
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        commitActiveTextEditorIfNeeded()
    }

    private func resizeTextFieldToFit(_ tf: NSTextField) {
        let font = tf.font ?? NSFont.systemFont(ofSize: 20, weight: .semibold)
        let text = tf.stringValue.isEmpty ? "输入文字…" : tf.stringValue
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let maxW = max(selectionRect.maxX - activeTextOrigin.x - 4, 80)
        tf.frame.size = CGSize(
            width: min(max(textSize.width + 24, 90), maxW),
            height: textSize.height + 8
        )
    }

    private func commitActiveTextEditorIfNeeded() {
        guard let tf = activeTextField else { return }
        activeTextField = nil
        let content = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let fontSize = tf.font?.pointSize ?? toolbarState.strokeSize.fontSize
        tf.removeFromSuperview()
        window?.makeFirstResponder(self)

        if !content.isEmpty {
            let item = AnnotationItem(
                color: toolbarState.activeColor,
                lineWidth: toolbarState.strokeSize.lineWidth,
                payload: .text(origin: activeTextOrigin, content: content, fontSize: fontSize)
            )
            appendAnnotationWithUndo(item)
            needsDisplay = true
        }
    }

    // MARK: - Undo / Redo

    private func appendAnnotationWithUndo(_ item: AnnotationItem) {
        annotations.append(item)
        canvasUndoManager.registerUndo(withTarget: self) { target in
            target.removeAnnotationWithUndo(id: item.id)
        }
        syncUndoState()
    }

    private func removeAnnotationWithUndo(id: UUID) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        let removed = annotations.remove(at: idx)
        if selectedAnnotationID == id {
            selectedAnnotationID = nil
        }
        canvasUndoManager.registerUndo(withTarget: self) { target in
            target.insertAnnotationWithUndo(removed, at: min(idx, target.annotations.count))
        }
        syncUndoState()
        needsDisplay = true
    }

    private func insertAnnotationWithUndo(_ item: AnnotationItem, at index: Int) {
        annotations.insert(item, at: min(index, annotations.count))
        canvasUndoManager.registerUndo(withTarget: self) { target in
            target.removeAnnotationWithUndo(id: item.id)
        }
        syncUndoState()
        needsDisplay = true
    }

    public func performUndo() {
        commitActiveTextEditorIfNeeded()
        if canvasUndoManager.canUndo {
            canvasUndoManager.undo()
            syncUndoState()
            needsDisplay = true
        }
    }

    public func performRedo() {
        commitActiveTextEditorIfNeeded()
        if canvasUndoManager.canRedo {
            canvasUndoManager.redo()
            syncUndoState()
            needsDisplay = true
        }
    }

    private func syncUndoState() {
        toolbarState.canUndo = canvasUndoManager.canUndo
        toolbarState.canRedo = canvasUndoManager.canRedo
    }

    // MARK: - Keyboard Shortcuts

    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Esc 取消
        if event.keyCode == 53 {
            delegate?.canvasRequestCancel(self)
            return
        }

        // Enter / Return 完成并复制
        if (event.keyCode == 36 || event.keyCode == 76), selectionRect.width > 0 {
            requestCopyAndFinish()
            return
        }

        // Delete / Backspace 删除选中的标注项
        if event.keyCode == 51 || event.keyCode == 117 {
            if let selectedID = selectedAnnotationID {
                removeAnnotationWithUndo(id: selectedID)
                return
            }
        }

        // 悬停取色阶段按 C 直接复制光标处 HEX 色值
        if case .hoveringWindow = phase, flags.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "c" {
            if let cursor = cursorLocation,
               let sample = LoupeRenderer.samplePixel(at: cursor, viewSize: bounds.size, in: snapshot.cgImage) {
                delegate?.canvasDidCopyColorHex(self, hex: sample.hexString)
                return
            }
        }

        if flags == [.command] {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z":
                performUndo()
                return
            case "s":
                if selectionRect.width > 0 {
                    requestSave()
                    return
                }
            case "c":
                if selectionRect.width > 0 {
                    requestCopyAndFinish()
                    return
                }
            default:
                break
            }
        } else if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
            performRedo()
            return
        }

        super.keyDown(with: event)
    }

    // MARK: - Export Triggers

    private func shouldRoundExportCorners() -> Bool {
        toolbarState.isWindowSelection && toolbarState.useRoundedWindowCorners
    }

    public func requestCopyAndFinish() {
        commitActiveTextEditorIfNeeded()
        guard selectionRect.width >= 2, selectionRect.height >= 2 else { return }
        if annotations.contains(where: \.isMosaic) {
            ensurePixellatedCache()
        }
        delegate?.canvasRequestCopyAndFinish(
            self,
            selectionRect: selectionRect,
            annotations: annotations,
            pixellatedImage: pixellatedCache,
            roundCorners: shouldRoundExportCorners()
        )
    }

    public func requestSave() {
        commitActiveTextEditorIfNeeded()
        guard selectionRect.width >= 2, selectionRect.height >= 2 else { return }
        if annotations.contains(where: \.isMosaic) {
            ensurePixellatedCache()
        }
        delegate?.canvasRequestSave(
            self,
            selectionRect: selectionRect,
            annotations: annotations,
            pixellatedImage: pixellatedCache,
            roundCorners: shouldRoundExportCorners()
        )
    }
}
