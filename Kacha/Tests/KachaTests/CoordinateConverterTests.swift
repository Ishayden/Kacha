import CoreGraphics
import XCTest
@testable import KachaCore

final class CoordinateConverterTests: XCTestCase {
    func testQuartzAndAppKitRoundTripOnPrimaryAndSecondaryScreens() {
        // 主屏 1440x900，上方副屏 (0, 900, 1920, 1080)
        let primaryFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let upperFrame = CGRect(x: 0, y: 900, width: 1920, height: 1080)
        let primaryH = CoordinateConverter.primaryScreenHeight(screens: [primaryFrame, upperFrame])
        XCTAssertEqual(primaryH, 900)

        // 主屏左上角窗口 (100, 50, 400, 300) -> AppKit y = 900 - 50 - 300 = 550
        let qRect = CGRect(x: 100, y: 50, width: 400, height: 300)
        let appKitRect = CoordinateConverter.quartzToAppKit(qRect, primaryScreenHeight: primaryH)
        XCTAssertEqual(appKitRect, CGRect(x: 100, y: 550, width: 400, height: 300))
        XCTAssertEqual(CoordinateConverter.appKitToQuartz(appKitRect, primaryScreenHeight: primaryH), qRect)

        // 上方副屏中的窗口：Quartz y = -800（距副屏顶边 1080 - 800 = 280）
        let upperWindowQuartz = CGRect(x: 200, y: -800, width: 600, height: 400)
        let localUpper = CoordinateConverter.quartzGlobalToScreenLocalFlipped(
            upperWindowQuartz,
            screenAppKitFrame: upperFrame,
            primaryScreenHeight: primaryH
        )
        XCTAssertEqual(localUpper, CGRect(x: 200, y: 280, width: 600, height: 400))
    }

    func testRetinaPixelCropAlignmentAndClamping() {
        let viewSize = CGSize(width: 1512, height: 982)
        let pixelSize = CGSize(width: 3024, height: 1964) // 2x Retina
        let selection = CGRect(x: 100, y: 50, width: 320, height: 200)

        let crop = CoordinateConverter.localFlippedToPixelCropRect(
            selection,
            viewSize: viewSize,
            imagePixelSize: pixelSize
        )
        XCTAssertEqual(crop, CGRect(x: 200, y: 100, width: 640, height: 400))

        // 超出屏幕边界的选区应安全裁剪至物理像素范围内
        let overflow = CGRect(x: 1400, y: 900, width: 300, height: 200)
        let clampedCrop = CoordinateConverter.localFlippedToPixelCropRect(
            overflow,
            viewSize: viewSize,
            imagePixelSize: pixelSize
        )
        XCTAssertEqual(clampedCrop, CGRect(x: 2800, y: 1800, width: 224, height: 164))
    }
}
