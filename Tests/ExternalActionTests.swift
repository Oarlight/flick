import AppKit
import XCTest
@testable import Flick

@MainActor
final class ExternalActionTests: XCTestCase {
    func testBothSchemesRequireExplicitOneTimeApproval() async throws {
        let action = QuickAction(title: "检查", .showToast(text: "ok"), .shell(script: "hidden payload"))
        for scheme in ["flick", "quickpad"] {
            let url = try XCTUnwrap(URL(string: "\(scheme)://run?name=%E6%A3%80%E6%9F%A5"))
            XCTAssertEqual(ExternalActionRequest.resolve(url, actions: [action]), action)
            for response: NSApplication.ModalResponse in [.alertFirstButtonReturn, .cancel, .abort, .alertSecondButtonReturn, .cancel] {
                var prompts = 0
                let allowed = ExternalActionRequest.authorize(action) { alert in
                    prompts += 1
                    XCTAssertTrue(alert.messageText.contains(action.title))
                    XCTAssertTrue(alert.informativeText.contains("Shell"))
                    XCTAssertFalse(alert.informativeText.contains("hidden payload"))
                    XCTAssertEqual(alert.buttons.map(\.keyEquivalent), ["\r", ""])
                    XCTAssertEqual(alert.buttons.map(\.title), ["取消", "仅运行一次"])
                    return response
                }
                XCTAssertEqual(prompts, 1)
                XCTAssertEqual(allowed, response == .alertSecondButtonReturn)
            }
        }
    }

    func testMissingMalformedAndAmbiguousActionsFailClosed() async throws {
        let action = QuickAction(title: "test", .showToast(text: "ok"))
        for raw in ["flick://run", "quickpad://run?name=", "flick://run?name=missing",
                    "flick://run?name=test&name=test", "quickpad://run?name=test&confirm=1",
                    "flick://run/path?name=test", "other://run?name=test", "flick://panel?name=test"] {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertNil(ExternalActionRequest.resolve(url, actions: [action]))
        }
        let url = try XCTUnwrap(URL(string: "flick://run?name=test"))
        XCTAssertNil(ExternalActionRequest.resolve(url, actions: [action, QuickAction(title: "test", .screenOCR)]))
    }
}

extension ExternalActionTests {
    func testActualModalKeyboardAndButtonResponses() async {
        let action = QuickAction(title: "测试", .showToast(text: "ok"))
        for key in ["\r", "\u{1b}", "click"] {
            let allowed = ExternalActionRequest.authorize(action) { alert in
                let trigger = Timer(timeInterval: 0.2, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        if key == "click" {
                            alert.buttons[1].performClick(nil)
                        } else if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: alert.window.windowNumber,
                            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                            keyCode: key == "\r" ? 36 : 53) {
                            NSApp.sendEvent(event)
                        }
                    }
                }
                let timeout = Timer(timeInterval: 2, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        XCTFail("Dialog did not respond to input: \(key.debugDescription)")
                        NSApp.abortModal()
                    }
                }
                for timer in [trigger, timeout] { RunLoop.main.add(timer, forMode: .modalPanel) }
                defer { trigger.invalidate(); timeout.invalidate() }
                return alert.runModal()
            }
            XCTAssertEqual(allowed, key == "click", key.debugDescription)
        }
    }
}
