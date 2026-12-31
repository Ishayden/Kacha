import AppKit
import CoreGraphics
import SwiftUI
import XCTest
@testable import KachaCore

final class SelectionGeometryTests: XCTestCase {
    func testResizeHandlesAndHitTesting() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 150)
        XCTAssertEqual(
            SelectionGeometry.hitTestHandle(at: CGPoint(x: 102, y: 98), in: rect),
            .topLeft
        )
        XCTAssertEqual(
            SelectionGeometry.hitTestHandle(at: CGPoint(x: 300, y: 250), in: rect),
            .bottomRight
        )
        XCTAssertNil(SelectionGeometry.hitTestHandle(at: CGPoint(x: 200, y: 175), in: rect))
    }

    func testResizingAndMovingClampedWithinCanvas() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let initial = CGRect(x: 100, y: 100, width: 300, height: 200)

        let expanded = SelectionGeometry.resizedRect(
            initialRect: initial,
            handle: .bottomRight,
            delta: CGSize(width: 50, height: 80),
            in: bounds
        )
        XCTAssertEqual(expanded, CGRect(x: 100, y: 100, width: 350, height: 280))

        // 向左上溢出屏幕边缘时自动钳制在 (0, 0)
        let moved = SelectionGeometry.movedRect(
            initialRect: initial,
            delta: CGSize(width: -200, height: -150),
            in: bounds
        )
        XCTAssertEqual(moved, CGRect(x: 0, y: 0, width: 300, height: 200))
    }

    func testFloatingToolbarSmartFlipAndAnchorDirection() {
        let canvas = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let toolbarSize = CGSize(width: 420, height: 76)

        // 1. 普通中部选区 -> 严格放在选区正下方 8pt，且右边缘对齐 selection.maxX (300 + 500 = 800)
        let normalSelection = CGRect(x: 300, y: 200, width: 500, height: 300)
        let normalPlacement = SelectionGeometry.floatingToolbarPlacement(
            for: normalSelection,
            toolbarSize: toolbarSize,
            in: canvas
        )
        XCTAssertEqual(normalPlacement.origin.y, 508)
        XCTAssertEqual(normalPlacement.origin.x + toolbarSize.width, normalSelection.maxX)
        XCTAssertFalse(normalPlacement.expandUpward)

        // 2. 最大化到 Dock 上沿的窗口 (底边 y=840，下方剩 60pt 够放主栏 40pt) -> 主工具栏依然放在正下方 y=848 右对齐！
        let dockWindowSelection = CGRect(x: 200, y: 32, width: 1000, height: 808)
        let dockPlacement = SelectionGeometry.floatingToolbarPlacement(
            for: dockWindowSelection,
            toolbarSize: toolbarSize,
            in: canvas
        )
        XCTAssertTrue(dockPlacement.expandUpward)
        // 主栏在 76pt 盒子的底部 40pt，因此主栏顶边 = origin.y + (76 - 40) = 840 + 8 = 848
        XCTAssertEqual(dockPlacement.origin.y + (76 - 40), 848)
        XCTAssertEqual(dockPlacement.origin.x + toolbarSize.width, dockWindowSelection.maxX)

        // 3. 贴死屏幕物理最底边的选区 (y=890，正下方只剩 10pt 放不下主栏) -> 翻转到选区正上方右对齐
        let bottomEdgeSelection = CGRect(x: 300, y: 600, width: 500, height: 290)
        let flippedPlacement = SelectionGeometry.floatingToolbarPlacement(
            for: bottomEdgeSelection,
            toolbarSize: toolbarSize,
            in: canvas
        )
        XCTAssertTrue(flippedPlacement.expandUpward)
        XCTAssertEqual(flippedPlacement.origin.y + 76, 600 - 8)
        XCTAssertEqual(flippedPlacement.origin.x + toolbarSize.width, bottomEdgeSelection.maxX)
    }

    @MainActor
    func testToolbarHostingViewMeasuredWidthIsNonZeroAndFlushRightAligned() {
        let state = AnnotationToolbarState()
        let toolbar = FloatingToolbarView(
            state: state,
            onUndo: {},
            onRedo: {},
            onSave: {},
            onCopyAndFinish: {},
            onCancel: {}
        )
        let hosting = NSHostingView(rootView: toolbar)
        hosting.sizingOptions = [.intrinsicContentSize]

        let width = CaptureCanvasView.measureToolbarWidth(hosting, fallbackWindowMode: false)
        // 验证测量出的真实宽度在合理区间（绝不为 0，否则会导致中心点骑在选区右边线上）
        XCTAssertGreaterThan(width, 320)
        XCTAssertLessThan(width, 600)

        let canvas = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let selection = CGRect(x: 200, y: 150, width: 541, height: 268)
        let placement = SelectionGeometry.floatingToolbarPlacement(
            for: selection,
            toolbarSize: CGSize(width: width, height: FloatingToolbarView.reservedTotalHeight),
            in: canvas
        )
        let frame = CGRect(
            origin: placement.origin,
            size: CGSize(width: width, height: FloatingToolbarView.reservedTotalHeight)
        )
        // 工具栏最右侧边缘必须与截图区域最右侧边缘严格相等
        XCTAssertEqual(frame.maxX, selection.maxX, accuracy: 0.5)
    }
}
