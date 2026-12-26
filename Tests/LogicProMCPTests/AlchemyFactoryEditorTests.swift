import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryEditorTests {
    @Test @MainActor func onlyRestoreLostControlsWidthAtTheSameOrigin() throws {
        func layout(_ width: CGFloat, _ height: CGFloat = 931, x: CGFloat = 982,
                    title: String = "Controls") throws -> AlchemyNative.EditorLayout {
            try #require(AlchemyNative.EditorLayout(title: title, origin: CGPoint(x: x, y: 335),
                                                     size: CGSize(width: width, height: height)))
        }
        let wide = try layout(470)
        let narrow = try layout(430)
        #expect(AlchemyNative.narrowedControls(wide, narrow))
        #expect(!AlchemyNative.narrowedControls(narrow, wide))
        for other in try [wide, layout(430, 930), layout(430, x: 983), layout(430, title: "100%")] {
            #expect(!AlchemyNative.narrowedControls(wide, other))
        }
        let editor = try layout(470, title: "100%")
        #expect(!AlchemyNative.narrowedControls(editor, narrow))
    }

    @Test func factoryLoadRequiresTheSameSettingInEditor() {
        func accepts(_ initial: String, _ current: String, _ setting: String = "Manual") -> Bool {
            AlchemyNative.factoryEditorMatches(initial: initial, current: current,
                                               previousSetting: "Manual", currentSetting: setting)
        }
        for zoom in AlchemyNative.editorZoomTitles {
            #expect(accepts("Controls", zoom))
            #expect(accepts(zoom, zoom))
            #expect(!accepts("Controls", zoom, "Other"))
            #expect(!accepts(zoom, "Controls"))
            #expect(!accepts("Unknown", zoom))
            for other in AlchemyNative.editorZoomTitles where other != zoom {
                #expect(!accepts(zoom, other))
            }
        }
        #expect(!accepts("Controls", "Controls"))
        #expect(!accepts("Controls", "Editor"))
        #expect(!accepts("Controls", "100% ", "Manual"))
    }
}
