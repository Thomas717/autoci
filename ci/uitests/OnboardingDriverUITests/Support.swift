import XCTest

enum Driver {
    static var threema: XCUIApplication { XCUIApplication(bundleIdentifier: "ch.threema.onprem.iapp") }
    static var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    static func hittable(_ element: XCUIElement) -> Bool {
        guard let shot = try? element.snapshot(), !shot.frame.isEmpty, threema.frame.intersects(shot.frame) else {
            return false
        }
        return element.isHittable
    }

    static func tree() -> [any XCUIElementSnapshot]? {
        guard let root = try? threema.snapshot() else {
            return nil
        }
        var all: [any XCUIElementSnapshot] = []
        var stack: [any XCUIElementSnapshot] = [root]
        while let next = stack.popLast() {
            all.append(next)
            stack.append(contentsOf: next.children.reversed())
        }
        return all
    }

    static var composeButton: XCUIElement {
        threema.navigationBars.buttons.matching(NSPredicate(
            format: "label BEGINSWITH[c] %@ OR label CONTAINS[c] %@", "New message", "compose")).firstMatch
    }

    static func openChatList() {
        for _ in 0..<6 {
            if composeButton.exists && Driver.hittable(composeButton) {
                return
            }
            let chats = threema.buttons["Chats"]
            let back = threema.navigationBars.buttons["BackButton"]
            let backByLabel = threema.navigationBars.buttons.matching(
                NSPredicate(format: "label ENDSWITH %@ OR label == %@", "unread", "Back")).firstMatch
            if chats.exists && Driver.hittable(chats) {
                chats.tap()
            } else if back.exists && Driver.hittable(back) {
                back.tap()
            } else if backByLabel.exists && Driver.hittable(backByLabel) {
                backByLabel.tap()
            } else {
                threema.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4))
                    .press(forDuration: 0.05, thenDragTo: threema.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.4)))
            }
            sleep(2)
        }
    }

    static func contactCell(named name: String, timeout: TimeInterval) -> XCUIElement? {
        let own = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name). ")
        let row = threema.cells.matching(own).firstMatch
        return row.waitForExistence(timeout: timeout) ? row : nil
    }

    static func cell(containing texts: [String], timeout: TimeInterval) -> XCUIElement? {
        let parts = texts.map { NSPredicate(format: "label CONTAINS %@", $0) }
        let byLabel = threema.cells.matching(NSCompoundPredicate(andPredicateWithSubpredicates: parts)).firstMatch
        var query = threema.cells
        for part in parts {
            query = query.containing(part)
        }
        let byChildren = query.firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if byLabel.exists {
                return byLabel
            }
            if byChildren.exists {
                return byChildren
            }
            sleep(2)
        } while Date() < deadline
        return nil
    }

    static func inChat(timeout: TimeInterval) -> Bool {
        let placeholder = threema.textViews.containing(NSPredicate(format: "label == %@", "New Message")).firstMatch
        let back = threema.navigationBars.buttons["BackButton"]
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if placeholder.exists || back.exists {
                return true
            }
            usleep(500_000)
        } while Date() < deadline
        return false
    }

    @discardableResult
    static func open(_ cell: XCUIElement, attempts: Int = 3) -> Bool {
        for _ in 0..<attempts {
            if cell.exists && Driver.hittable(cell) {
                cell.tap()
            }
            if inChat(timeout: 10) {
                return true
            }
        }
        return inChat(timeout: 1)
    }

    @discardableResult
    static func selectTab(_ name: String) -> Bool {
        let tab = threema.tabBars.buttons[name]
        guard tab.waitForExistence(timeout: 15) else {
            return false
        }
        for _ in 0..<3 where !tab.isSelected {
            if Driver.hittable(tab) {
                tab.tap()
            }
            let deadline = Date().addingTimeInterval(5)
            while !tab.isSelected && Date() < deadline {
                usleep(300_000)
            }
        }
        return tab.isSelected
    }

    @discardableResult
    static func focus(_ element: XCUIElement) -> Bool {
        func focused() -> Bool { (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
        for _ in 0..<3 where !focused() {
            if element.exists && Driver.hittable(element) {
                element.tap()
            }
            let deadline = Date().addingTimeInterval(3)
            while !focused() && Date() < deadline {
                usleep(200_000)
            }
        }
        return focused()
    }

    static func shows(_ text: String, timeout: TimeInterval) -> Bool {
        threema.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
            .waitForExistence(timeout: timeout)
    }

    static func message(containing text: String) -> XCUIElement {
        threema.tables.children(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    static func composer() -> XCUIElement? {
        let placeholder = threema.textViews.containing(NSPredicate(format: "label == %@", "New Message")).firstMatch
        if placeholder.waitForExistence(timeout: 10) {
            return placeholder
        }
        return threema.textViews.allElementsBoundByIndex
            .filter { $0.exists && Driver.hittable($0) }
            .max { $0.frame.maxY < $1.frame.maxY }
    }

    static func send(_ text: String, tag: String? = nil) -> Bool {
        var found = composer()
        if found == nil {
            found = XCTContext.runActivity(named: "No composer: closing a tip over the chat") {
                (activity: XCTActivity) -> XCUIElement? in
                let tip = threema.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS %@", "Emoji Reaction")).firstMatch
                let before = tip.exists
                if let tag = tag {
                    keep(activity, "\(tag)-tip")
                    keep(activity, "\(tag)-tip-tree", text: threema.debugDescription)
                }
                let how = closeTip()
                let after = tip.exists
                let again = composer()
                if let tag = tag {
                    keep(activity, "\(tag)-tip-closed")
                    keep(activity, "\(tag)-tip", text: "Emoji Reaction tip before: \(before); closed by \(how); "
                        + "tip after: \(after); composer then: \(again != nil)")
                }
                return again
            }
        }
        guard let composer = found else {
            return false
        }
        focus(composer)
        composer.typeText(text)
        let send = threema.buttons["Send Message"]
        guard send.waitForExistence(timeout: 10) else {
            return false
        }
        send.tap()
        return threema.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: 30)
    }

    @discardableResult
    static func closeTip() -> String {
        for title in ["Close", "Dismiss"] {
            let button = threema.buttons[title]
            if button.exists && button.isHittable {
                button.tap()
                sleep(1)
                return "its \(title) button"
            }
        }
        threema.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.16)).tap()
        sleep(1)
        return "a tap at the top of the messages"
    }

    static func keep(_ activity: XCTActivity, _ name: String, text: String? = nil) {
        let attachment = text.map { XCTAttachment(string: $0) } ?? XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        activity.add(attachment)
    }
}

extension XCTestCase {
    func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func attachText(_ name: String, _ text: String) {
        let note = XCTAttachment(string: text)
        note.name = name
        note.lifetime = .keepAlways
        add(note)
    }

    func handleAlerts(prefix: String) {
        for _ in 0..<4 {
            let system = Driver.springboard.alerts.firstMatch
            if system.waitForExistence(timeout: 1) {
                attachScreenshot("\(prefix)-alert-system")
                var tapped = false
                for title in ["Allow", "Allow While Using App", "Allow Full Access", "OK", "Continue"]
                    where system.buttons[title].exists {
                    system.buttons[title].tap()
                    tapped = true
                    break
                }
                if !tapped && system.buttons.firstMatch.exists {
                    system.buttons.firstMatch.tap()
                }
                continue
            }
            let own = Driver.threema.alerts.firstMatch
            if own.exists {
                attachScreenshot("\(prefix)-alert-app")
                attachText("\(prefix)-alert-app-text",
                           own.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
                if answerRogueAlert(own, prefix: prefix, via: "handleAlerts") {
                    continue
                }
                if own.buttons.firstMatch.exists {
                    own.buttons.firstMatch.tap()
                }
                continue
            }
            return
        }
    }

    static func tapOKBesideMoreInformation(_ alert: XCUIElement) -> Bool {
        guard alert.buttons["More Information"].exists, alert.buttons["OK"].exists else { return false }
        alert.buttons["OK"].tap()
        return true
    }

    func answerRogueAlert(_ alert: XCUIElement, prefix: String, via: String) -> Bool {
        guard alert.buttons["More Information"].exists, alert.buttons["OK"].exists else { return false }
        let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | ")
        attachScreenshot("\(prefix)-rogue-alert")
        guard XCTestCase.tapOKBesideMoreInformation(alert) else { return false }
        sleep(1)
        attachScreenshot("\(prefix)-rogue-ok")
        attachText("\(prefix)-rogue-ok", "OK tapped (\(via)): \(text); still shown: \(alert.exists)")
        return true
    }

    func attachTree(_ name: String) {
        attachText(name, Driver.threema.debugDescription)
    }
}

