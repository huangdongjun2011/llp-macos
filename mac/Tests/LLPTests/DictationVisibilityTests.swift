import AppKit
import XCTest
@testable import LLP

@MainActor
final class DictationVisibilityTests: XCTestCase {
    func testDictationEditorAndControlsAreHiddenOnLaunch() throws {
        _ = NSApplication.shared
        let controller = PlayerViewController(playbackController: AVAudioPlaybackController())
        controller.loadView()
        let visibleViews = descendants(of: controller.view).filter { !$0.isHiddenOrHasHiddenAncestor }
        XCTAssertFalse(visibleViews.contains { ($0 as? NSTextView)?.isRichText == true })
        XCTAssertFalse(visibleViews.contains { $0 is TextColorPicker })
        let visibleButtons = visibleViews.compactMap { $0 as? NSButton }
        XCTAssertFalse(visibleButtons.contains { $0.title == "Save Text" || $0.title == "Load Text" })
        XCTAssertFalse(visibleButtons.contains { $0.title == "Hide Listening Area" })
        let toggle = try XCTUnwrap(visibleButtons.first { $0.title == "Show Listening Area" })
        let action = try XCTUnwrap(toggle.action)
        XCTAssertTrue(NSApp.sendAction(action, to: toggle.target, from: toggle))

        let views = descendants(of: controller.view)
        let editor = try XCTUnwrap(views.compactMap { $0 as? NSTextView }.first { $0.isRichText })
        let picker = try XCTUnwrap(views.compactMap { $0 as? TextColorPicker }.first)
        let buttons = views.compactMap { $0 as? NSButton }
        XCTAssertFalse(buttons.contains { $0.title == "Copy" || $0.title == "Clear" })
        XCTAssertEqual(buttons.filter { $0.title == "Save Text" }.count, 1)
        XCTAssertEqual(buttons.filter { $0.title == "Load Text" }.count, 1)
        let save = try XCTUnwrap(buttons.first { $0.title == "Save Text" })
        let load = try XCTUnwrap(buttons.first { $0.title == "Load Text" })
        XCTAssertTrue(editor.isEditable)
        for control in [editor, picker, save, load] as [NSView] {
            XCTAssertFalse(control.isHiddenOrHasHiddenAncestor)
        }

        XCTAssertTrue(NSApp.sendAction(action, to: toggle.target, from: toggle))
        let attachedViews = descendants(of: controller.view)
        for control in [editor, picker, save, load] as [NSView] {
            XCTAssertTrue(control.isHiddenOrHasHiddenAncestor || !attachedViews.contains { $0 === control })
        }
        XCTAssertEqual(toggle.title, "Show Listening Area")
        XCTAssertFalse(toggle.isHiddenOrHasHiddenAncestor)
    }

    func testEditorTabsShowOneEditorAndPreserveDraftsWhenSwitching() throws {
        _ = NSApplication.shared
        let controller = PlayerViewController(playbackController: AVAudioPlaybackController())
        controller.loadView()
        let toggle = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? NSButton }.first { $0.title == "Show Listening Area" })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(toggle.action), to: toggle.target, from: toggle))
        let layout = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? NSSegmentedControl }.first {
            $0.segmentCount == 2 && $0.label(forSegment: 0) == "Dictation" && $0.label(forSegment: 1) == "Transcript"
        })
        let action = try XCTUnwrap(layout.action)
        let dictation = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? NSTextView }.first { $0.isRichText })
        XCTAssertFalse(dictation.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(dictation.isEditable)
        XCTAssertTrue(dictation.enclosingScrollView?.verticalRulerView is LineNumberRuler)
        dictation.string = "Dictation draft"

        layout.selectedSegment = 1
        XCTAssertTrue(NSApp.sendAction(action, to: layout.target, from: layout))
        let transcript = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? NSTextView }.first { !$0.isRichText })
        XCTAssertFalse(transcript.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(dictation.isHiddenOrHasHiddenAncestor || !descendants(of: controller.view).contains { $0 === dictation })
        XCTAssertTrue(transcript.isEditable)
        XCTAssertTrue(transcript.enclosingScrollView?.verticalRulerView is LineNumberRuler)
        transcript.string = "Transcript draft"

        layout.selectedSegment = 0
        XCTAssertTrue(NSApp.sendAction(action, to: layout.target, from: layout))
        XCTAssertFalse(dictation.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(transcript.isHiddenOrHasHiddenAncestor || !descendants(of: controller.view).contains { $0 === transcript })
        XCTAssertEqual(dictation.string, "Dictation draft")
        XCTAssertEqual(transcript.string, "Transcript draft")
    }

    func testManualTextControlsFollowListeningAreaInEveryEditorLayout() throws {
        _ = NSApplication.shared
        let controller = PlayerViewController(playbackController: AVAudioPlaybackController())
        controller.loadView()
        let toggle = try XCTUnwrap(descendants(of: controller.view).compactMap { $0 as? NSButton }.first { $0.title == "Show Listening Area" })
        let toggleAction = try XCTUnwrap(toggle.action)
        XCTAssertTrue(NSApp.sendAction(toggleAction, to: toggle.target, from: toggle))
        let views = descendants(of: controller.view)
        let layout = try XCTUnwrap(views.compactMap { $0 as? NSSegmentedControl }.first {
            $0.segmentCount == 2 && $0.label(forSegment: 0) == "Dictation" && $0.label(forSegment: 1) == "Transcript"
        })
        let buttons = views.compactMap { $0 as? NSButton }
        let save = try XCTUnwrap(buttons.first { $0.title == "Save Text" })
        let load = try XCTUnwrap(buttons.first { $0.title == "Load Text" })
        let layoutAction = try XCTUnwrap(layout.action)

        for segment in [0, 1] {
            layout.selectedSegment = segment
            XCTAssertTrue(NSApp.sendAction(layoutAction, to: layout.target, from: layout))
            XCTAssertFalse(save.isHidden)
            XCTAssertFalse(load.isHidden)

            XCTAssertTrue(NSApp.sendAction(toggleAction, to: toggle.target, from: toggle))
            XCTAssertTrue(save.isHidden)
            XCTAssertTrue(load.isHidden)

            XCTAssertTrue(NSApp.sendAction(toggleAction, to: toggle.target, from: toggle))
            XCTAssertFalse(save.isHidden)
            XCTAssertFalse(load.isHidden)
        }
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }
}
