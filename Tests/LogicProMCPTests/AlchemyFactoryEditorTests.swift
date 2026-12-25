import Testing
@testable import LogicProMCP

struct AlchemyFactoryEditorTests {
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
