import CoreGraphics
import Foundation

@main
struct CoreChecks {
    static func main() {
        checkLayouts()
        checkCustomLayout()
        checkZoneNames()
        checkSharedWindowEdges()
        checkWorkspaceProfiles()
        checkDisplayAssignments()
        checkLayoutChange()
        checkHomes()
        checkZoneNavigation()
        checkStacks()
        checkStackPill()
        checkPillPosition()
        checkStackFrames()
        checkKeptSizeFrames()
        checkIsPlaced()
        checkFills()
        checkTabStrip()
        checkZoneSplit()
        checkCombineZones()
        checkStackCover()
        checkMemberBehind()
        checkTabAnchor()
        checkMergeRejoin()
        checkPressTarget()
        checkSplitBlocks()
        checkFocusIntent()
        checkUnconfirmedSwitch()
        checkAbandonedSwitch()
        checkTabLift()
        checkStackReliability()
        checkDockOverlap()
        checkDockReveal()
        checkShrinkLeaves()
        checkLanding()
        checkAskedSizes()
        checkShownMembers()
        checkMembersElsewhere()
        checkEventTapOrder()
        checkDragSizeWatch()
        checkAppWork()
        checkTouchPill()
        checkDisplayLayouts()
        checkMenuDisplay()
        checkAudioOwners()
        checkAppExceptionMigration()
        checkScreenLock()
        checkPointerResize()
        checkHoldKeys()
        checkStackMemory()
        checkDrag()
        checkMultiZoneDrag()
        checkDisplayRecovery()
        checkMaximizedStacks()
        checkTitleBarClicks()
        checkMaximizeToggle()
        checkFrameAnimation()
        checkUnassignedDisplays()
        checkZoneShapes()
        checkUpdateConfiguration()
        checkWindowAccess()
        checkPermissionGuide()
        print("Multisway geometry, stack, tab bar, drag, resize, hold key, stack memory, split, combine, screen lock and display recovery, maximized window, title-bar click, update configuration and permission checks passed.")
    }

    /// The permission: macOS 27.3 calls an app trusted that may control only one other app, and each of the three
    /// names of its page in System Settings belongs to its own systems.
    static func checkWindowAccess() {
        precondition(WindowAccess(everyApp: nil, trusted: true) == .all)
        precondition(WindowAccess(everyApp: nil, trusted: false) == .none)
        precondition(WindowAccess(everyApp: true, trusted: true) == .all)
        precondition(WindowAccess(everyApp: false, trusted: true) == .someApps)
        precondition(WindowAccess(everyApp: false, trusted: false) == .none)
        for (major, minor, page) in [(14, 0, "Accessibility"), (15, 7, "Accessibility"), (26, 5, "Accessibility"),
                                     (27, 0, "Device Control and Data Access"), (27, 2, "Device Control and Data Access"),
                                     (27, 3, "System & App Protection Override"), (28, 0, "System & App Protection Override")] {
            let text = PermissionText(major: major, minor: minor)
            precondition(text.page == page && text.addsApps == ((major, minor) >= (27, 3)))
        }
    }

    /// The guide beside System Settings: the step follows its windows, and the guide its place.
    static func checkPermissionGuide() {
        typealias Scene = PermissionGuide.Scene
        let window = CGRect(x: 400, y: 100, width: 740, height: 810)
        let page = Scene(window: window), menu = Scene(window: window, menu: true)
        func sheet(_ width: CGFloat, _ height: CGFloat) -> Scene {
            Scene(window: window, sheet: CGRect(x: window.midX - width / 2, y: 150, width: width, height: height))
        }
        let password = Scene(window: window, password: true)

        // macOS 27.3, the usual way.
        var guide = PermissionGuide(addsApps: true, access: .none)
        var now = 0.0
        func then(_ scene: Scene, _ access: WindowAccess = .none, after seconds: Double = 0.2) -> PermissionGuide.Step {
            now += seconds
            guide.update(scene, access: access, now: now)
            return guide.step
        }
        precondition(guide.clicks == [.add, .choose, .override, .confirm] && guide.next == 0)
        precondition(then(page) == .add)
        precondition(then(menu) == .choose && guide.next == 1)
        precondition(then(sheet(540, 338)) == .override && guide.next == 2)
        precondition(then(sheet(540, 795)) == .confirm && guide.next == 3)
        // Between two windows there is a moment without any: the step doesn't jump back.
        precondition(then(page) == .confirm)
        precondition(then(password) == .password && guide.next == 3)
        // The yes can take a while. If it never comes, a restart helps.
        precondition(then(page, after: 4) == .password)
        precondition(then(page, after: 4) == .restart && then(page) == .restart && guide.next == 4)
        precondition(then(page, .all) == .done && guide.next == 4)
        // The sheet is seen once more while it closes: that isn't the start of a new round.
        guide = PermissionGuide(addsApps: true, access: .none)
        precondition(then(sheet(540, 795)) == .confirm && then(password) == .password && then(sheet(540, 795)) == .confirm)
        precondition(then(page, after: 3) == .confirm && then(page, after: 3) == .restart)
        precondition(then(menu) == .choose && then(page, after: 2) == .add)

        // Cancelled: back to the start after a moment.
        guide = PermissionGuide(addsApps: true, access: .none)
        precondition(then(menu) == .choose && then(page) == .choose)
        precondition(then(sheet(540, 338)) == .override && then(page) == .override)
        precondition(then(page, after: PermissionGuide.pause) == .add)
        // The app is chosen as a file, or Choose Apps was clicked.
        precondition(then(Scene(window: window, files: CGRect(x: 300, y: 200, width: 880, height: 448))) == .file && guide.next == 1)
        precondition(then(sheet(460, 343)) == .back && guide.next == 2)
        // That way ends with some apps only. Then the entry goes first, for which macOS asks for the password.
        precondition(then(page, .someApps, after: 2) == .remove && guide.clicks.count == 5 && guide.next == 0)
        precondition(then(sheet(460, 343), .someApps) == .back && guide.next == 0)
        precondition(then(page, .someApps, after: 2) == .remove)
        precondition(then(password, .someApps) == .password && guide.next == 0)
        precondition(then(page, after: 2) == .add && guide.next == 1)
        // A small window is the question for the password only after a click that needs it.
        let alert = Scene(window: window, alert: true)
        precondition(then(alert) == .add)
        precondition(then(sheet(540, 795)) == .confirm && then(alert) == .password)

        // Up to macOS 27.2 there is one switch.
        guide = PermissionGuide(addsApps: false, access: .none)
        precondition(guide.clicks == [.turnOn] && then(menu) == .turnOn && then(sheet(540, 338)) == .turnOn)
        precondition(then(password) == .password && then(page, after: 2) == .password && then(page, .all) == .done)
        // The password is cancelled, or was for taking an old entry out: the switch is still the next click.
        guide = PermissionGuide(addsApps: false, access: .none)
        precondition(then(password) == .password && then(page, after: 6) == .turnOn && then(alert) == .password && then(page, after: 6) == .turnOn)

        // Its place: right of the window, else left, else at the screen's edge. Always on the window's screen.
        let size = CGSize(width: 262, height: 330), large = CGRect(x: 0, y: 25, width: 1512, height: 900)
        precondition(PermissionGuide.place(size, beside: window, screens: [large]) == CGPoint(x: 1152, y: 152))
        let atRight = window.offsetBy(dx: 372, dy: 0)
        precondition(PermissionGuide.place(size, beside: atRight, screens: [large]) == CGPoint(x: 498, y: 152))
        let small = CGRect(x: 0, y: 25, width: 1024, height: 700)
        precondition(PermissionGuide.place(size, beside: CGRect(x: 140, y: 60, width: 740, height: 600), screens: [small]) == CGPoint(x: 750, y: 383))
        let second = CGRect(x: -1800, y: 451, width: 1800, height: 1130)
        precondition(PermissionGuide.place(size, beside: window.offsetBy(dx: -1700, dy: 600), screens: [large, second]).x == -548)
        // Never off the bottom or the top.
        precondition(PermissionGuide.place(size, beside: window.offsetBy(dx: 0, dy: 700), screens: [large]).y == 583)
        precondition(PermissionGuide.place(size, beside: window.offsetBy(dx: 0, dy: -400), screens: [large]).y == 37)
    }

    static func checkUpdateConfiguration() {
        let key = Data(repeating: 7, count: 32).base64EncodedString()
        func problem(_ feed: String?, _ key: String?) -> UpdateConfiguration.Problem? {
            if case .failure(let problem) = UpdateConfiguration.validate(feedURL: feed, publicKey: key) { return problem }
            return nil
        }
        // A build that isn't a release has no feed address, which keeps the updater off.
        precondition(problem("", key) == .missingFeed)
        precondition(problem(nil, key) == .missingFeed)
        precondition(problem("$(SPARKLE_FEED_URL)", key) == .missingFeed)
        precondition(problem("http://multisway.com/appcast.xml", key) == .insecureFeed)
        precondition(problem("https://multisway.com/appcast.xml", "") == .missingKey)
        precondition(problem("https://multisway.com/appcast.xml", "$(SPARKLE_PUBLIC_ED_KEY)") == .missingKey)
        precondition(problem("https://multisway.com/appcast.xml", "not base64!") == .malformedKey)
        precondition(problem("https://multisway.com/appcast.xml", Data(count: 16).base64EncodedString()) == .malformedKey)
        guard case .success(let configuration) = UpdateConfiguration.validate(
            feedURL: " https://multisway.com/appcast.xml ", publicKey: key) else { preconditionFailure() }
        precondition(configuration.feedURL.absoluteString == "https://multisway.com/appcast.xml")
        precondition(configuration.publicKey == key)
    }

    static func checkLayouts() {
        let usable = CGRect(x: -137, y: 44, width: 1001, height: 743)
        for (layout, leftWidth) in [(WindowLayout.halves, 500.0), (.wideRight, 400.0)] {
            let left = layout.frame(for: "left", in: usable)!
            let right = layout.frame(for: "right", in: usable)!
            precondition(left == CGRect(x: -137, y: 44, width: leftWidth, height: 743))
            precondition(right == CGRect(x: left.maxX, y: 44, width: 1001 - leftWidth, height: 743))
            precondition(left.union(right) == usable)
            precondition(left.maxX == right.minX)
        }
    }

    static func checkSharedWindowEdges() {
        let bounds = CGRect(x: -1000, y: 28, width: 1000, height: 800)
        let layout = WindowLayout.threeZones
        let left = layout.frame(for: "left", in: bounds)!
        let right = layout.frame(for: "right", in: bounds)!
        let lower = layout.frame(for: "lower-right", in: bounds)!
        let display = WindowDisplay(id: "one", bounds: bounds, usableBounds: bounds)
        precondition(layout.resizeSeams(on: display, occupied: ["left"]).isEmpty)
        let upperSeam = layout.resizeSeams(on: display, occupied: ["left", "right"])
        precondition(upperSeam.count == 1 && upperSeam[0].span == right.minY...right.maxY)
        precondition(upperSeam[0].distance(to: CGPoint(x: left.maxX, y: lower.midY)) == nil)
        let allSeams = layout.resizeSeams(on: display, occupied: ["left", "right", "lower-right"])
        precondition(allSeams.count == 3)
        precondition(allSeams.contains {
            !$0.vertical && $0.first.id == "right" && $0.second.id == "lower-right"
        })
        let columns = layout.sharedEdge(at: CGPoint(x: left.maxX - 1, y: left.midY), of: left, zone: ["left"], in: bounds)!
        precondition(columns.divider.axis == .columns && !columns.leading)
        let grown = CGRect(x: left.minX, y: left.minY, width: 641, height: left.height)
        let fraction = columns.fraction(afterResizeFrom: left, to: grown)!
        let resized = DisplayLayouts(fallback: layout).resizing(display: "one", divider: columns.divider.id, fraction: fraction)!
        precondition(resized.0.layout(for: "one").frame(for: "left", in: bounds) == grown)
        // Another display keeps its layout, also when it is the same one.
        precondition(resized.0.layout(for: "two") == layout)
        let mixed = DisplayLayouts(fallback: .rows, assigned: ["one": layout, "two": layout]).resizing(display: "one", divider: columns.divider.id, fraction: fraction)!.0
        precondition(mixed.layout(for: "two") == layout && mixed.layout(for: "one") == resized.1)
        precondition(columns.fraction(afterResizeFrom: left, to: left.offsetBy(dx: 25, dy: 0)) == nil)
        let rows = layout.sharedEdge(at: CGPoint(x: lower.midX, y: lower.minY + 1), of: lower, zone: ["lower-right"], in: bounds)!
        precondition(rows.divider.axis == .rows && rows.leading)
        let shrunk = CGRect(x: lower.minX, y: lower.minY + 70, width: lower.width, height: lower.height - 70)
        let rowFraction = rows.fraction(afterResizeFrom: lower, to: shrunk)!
        let rowLayout = DisplayLayouts(fallback: layout).resizing(display: "one", divider: rows.divider.id, fraction: rowFraction)!
        precondition(rowLayout.1.frame(for: "lower-right", in: bounds) == shrunk)
        precondition(rowLayout.1.frame(for: "right", in: bounds)?.maxY == shrunk.minY)
        precondition(layout.sharedEdge(at: CGPoint(x: right.maxX - 1, y: right.midY), of: right, zone: ["right"], in: bounds) == nil)
        precondition(layout.sharedEdge(at: CGPoint(x: right.minX + 1, y: right.maxY - 1), of: right, zone: ["right"], in: bounds) == nil)

        // A window spanning the two right-hand zones (upper and lower right) next to one in the left zone.
        let span = right.union(lower)
        let spanKeys = ["right", "lower-right"]
        let spanSeams = layout.resizeSeams(on: display, groups: [["left"], spanKeys])
        // The divider beside it is one seam along the spanning window's whole edge; the one inside it, none.
        precondition(spanSeams.count == 1 && spanSeams[0].vertical && spanSeams[0].first.id == "left")
        precondition(spanSeams[0].second.id == "right+lower-right" && spanSeams[0].span == span.minY...span.maxY)
        // The user's case the other way round: two windows (upper and lower left) beside one spanning both
        // right-hand zones of a layout split the same way on both sides. Two seams, one per window pair,
        // but one continuous edge: both carry the full height, so the grip sits in its middle.
        let mirrored = WindowLayout(id: "m", name: "M", root: .split(id: "main", axis: .columns, fraction: 0.5,
            first: .split(id: "l", axis: .rows, fraction: 0.5, first: .zone("ul"), second: .zone("ll")),
            second: .split(id: "r", axis: .rows, fraction: 0.5, first: .zone("ur"), second: .zone("lr"))))
        let edgeSeams = mirrored.resizeSeams(on: display, groups: [["ul"], ["ll"], ["ur", "lr"]])
        let main = edgeSeams.filter { $0.divider.id == "main" }
        precondition(main.count == 2 && main.allSatisfy { $0.edge == bounds.minY...bounds.maxY })
        precondition(main.map(\.span.upperBound).min()! < bounds.maxY)
        // Separate windows on both sides are separate edges, each with its own grip.
        let separate = mirrored.resizeSeams(on: display, groups: [["ul"], ["ll"], ["ur"], ["lr"]]).filter { $0.divider.id == "main" }
        precondition(separate.count == 2 && separate.allSatisfy { $0.edge == $0.span })
        // Below a row divider the check looks under a tab bar's strip.
        let row = layout.resizeSeams(on: display, occupied: ["right", "lower-right"]).first { !$0.vertical }!
        let (above, below) = row.pointsBeside(CGPoint(x: row.span.lowerBound + 50, y: row.divider.coordinate))
        precondition(above.y == row.divider.coordinate - 14 && below.y == row.divider.coordinate + 14 + StackFrames.tabBarHeight)
        precondition(layout.resizeSeams(on: display, groups: [spanKeys]).isEmpty)
        // A window in the upper zone plus the span: still no seam between upper and lower.
        precondition(!layout.resizeSeams(on: display, groups: [["right"], spanKeys, ["left"]]).contains { !$0.vertical })
        // The single-key form is unchanged.
        precondition(layout.resizeSeams(on: display, groups: [["left"], ["right"], ["lower-right"]]).count == 3)

        // The span window's own left edge moves the divider, and the whole span follows.
        let spanEdge = layout.sharedEdge(at: CGPoint(x: span.minX + 1, y: span.midY), of: span, zone: spanKeys, in: bounds)!
        precondition(spanEdge.divider.axis == .columns && spanEdge.leading)
        let narrower = CGRect(x: span.minX + 60, y: span.minY, width: span.width - 60, height: span.height)
        let spanFraction = spanEdge.fraction(afterResizeFrom: span, to: narrower)!
        let spanLayout = DisplayLayouts(fallback: layout).resizing(display: "one", divider: spanEdge.divider.id,
                                                                  fraction: spanFraction)!.1
        precondition(spanLayout.region(ZoneID(display: "one", keys: spanKeys), in: bounds)?.frame == narrower)
        precondition(spanLayout.frame(for: "left", in: bounds)?.maxX == narrower.minX)
        // Its bottom edge lies on no divider, and the divider inside it isn't an edge of the window.
        precondition(layout.sharedEdge(at: CGPoint(x: span.midX, y: right.maxY), of: span, zone: spanKeys, in: bounds) == nil)
        // Zones that aren't in this layout have no edges.
        precondition(layout.sharedEdge(at: CGPoint(x: span.minX + 1, y: span.midY), of: span, zone: ["right", "gone"], in: bounds) == nil)
        // Below a tab bar: the window starts 30 pt down and is still found.
        let insetSpan = CGRect(x: span.minX, y: span.minY + 30, width: span.width, height: span.height - 30)
        let insetEdge = layout.sharedEdge(at: CGPoint(x: insetSpan.minX + 1, y: insetSpan.midY), of: insetSpan, zone: spanKeys, in: bounds, inset: 30)
        precondition(insetEdge?.divider.axis == .columns && insetEdge?.leading == true)

        // A window that isn't where its zone ends any more, narrower or wider than it: its own edge takes the divider along,
        // from where that edge is. Where the zone ends there is nothing to grab.
        for off in [CGFloat(-90), -20, 3, 25, 140] {
            let window = CGRect(x: right.minX + off, y: right.minY, width: right.width - off, height: right.height)
            let edge = layout.sharedEdge(at: CGPoint(x: window.minX + 1, y: window.midY), of: window, zone: ["right"], in: bounds)!
            precondition(edge.divider.axis == .columns && edge.leading)
            if abs(off) > 9 { precondition(layout.sharedEdge(at: CGPoint(x: right.minX + 1, y: window.midY), of: window, zone: ["right"], in: bounds) == nil) }
            let pulled = CGRect(x: window.minX - 40, y: window.minY, width: window.width + 40, height: window.height)
            let fraction = edge.fraction(afterResizeFrom: window, to: pulled)!
            let followed = DisplayLayouts(fallback: layout).resizing(display: "one", divider: edge.divider.id, fraction: fraction)!.1
            precondition(abs(followed.frame(for: "right", in: bounds)!.minX - pulled.minX) <= 1)
            precondition(abs(followed.frame(for: "left", in: bounds)!.maxX - pulled.minX) <= 1)
        }
        // Four quarters: the upper left window's lower edge goes with the divider on its own side, not with the other one at
        // the same height. A window across both upper zones takes the one under the pointer.
        let quarters = WindowLayout.quarters, wide = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let upper = quarters.frame(for: "left", in: wide)!, both = upper.union(quarters.frame(for: "right", in: wide)!)
        precondition(quarters.sharedEdge(at: CGPoint(x: upper.midX, y: upper.maxY - 2), of: upper, zone: ["left"], in: wide)?.divider.id == "left-split")
        for (x, id) in [(CGFloat(300), "left-split"), (1300, "right-split")] {
            precondition(quarters.sharedEdge(at: CGPoint(x: x, y: both.maxY + 3), of: both, zone: ["left", "right"], in: wide)?.divider.id == id)
        }
        // Resized without a divider following along (by a corner, or from anywhere): the dividers its zone ends on at the
        // edges that moved go there afterwards. An edge at the border of the display has none.
        let corner = CGRect(x: 0, y: 0, width: upper.width + 130, height: upper.height - 70)
        let taken = quarters.dividersResized(zone: ["left"], from: upper, to: corner, in: wide)
        precondition(taken.map(\.divider) == ["main", "left-split"])
        var pulled = DisplayLayouts(fallback: quarters)
        for (id, fraction) in taken { pulled = pulled.resizing(display: "one", divider: id, fraction: fraction)!.0 }
        precondition(pulled.layout(for: "one").frame(for: "left", in: wide) == corner)
        precondition(pulled.layout(for: "one").frame(for: "right", in: wide)!.minX == corner.maxX)
        precondition(quarters.dividersResized(zone: ["left"], from: upper, to: upper.offsetBy(dx: 60, dy: 40), in: wide).isEmpty)
        precondition(quarters.dividersResized(zone: ["left"], from: upper, to: upper, in: wide).isEmpty)
        // Pulled at that corner, both follow. By the edge between them, only that one. The pointer went as far as the edges.
        for (point, ids) in [(CGPoint(x: upper.maxX + 3, y: upper.maxY - 6), ["main", "left-split"]), (CGPoint(x: upper.maxX - 4, y: 200), ["main"]),
                             (CGPoint(x: 300, y: 12), []), (CGPoint(x: 300, y: 2), [])] {
            let pull = EdgePull(start: point, end: CGPoint(x: point.x + 130, y: point.y - 70))
            precondition(quarters.dividersResized(zone: ["left"], from: upper, to: corner, pull: pull, in: wide).map(\.divider) == ids)
            precondition(pull.resized(from: upper, to: corner) == !ids.isEmpty)
        }
        // A window that stops at its smallest size stays behind the pointer.
        let stopped = EdgePull(start: CGPoint(x: upper.maxX, y: 200), end: CGPoint(x: 200, y: 200))
        precondition(stopped.resized(from: upper, to: CGRect(x: 0, y: 0, width: 500, height: upper.height)))
        // A lower window zooms from a double-click on its title bar, or a menu tiles it: its upper edge moves, close to where it
        // was pressed. The pointer stays where it is, or goes elsewhere.
        let under = quarters.frame(for: "lower-right", in: wide)!, title = CGPoint(x: under.minX + 200, y: under.minY + 12)
        for grown in [wide, CGRect(x: under.minX, y: 0, width: under.width, height: 900), CGRect(x: under.minX, y: 300, width: under.width, height: 600)] {
            for end in [title, CGPoint(x: title.x + 2, y: title.y - 1), CGPoint(x: title.x + 300, y: title.y), CGPoint(x: title.x, y: title.y + 90),
                        CGPoint(x: title.x, y: title.y - 60)] {
                let pull = EdgePull(start: title, end: end)
                precondition(!pull.resized(from: under, to: grown))
                precondition(quarters.dividersResized(zone: ["lower-right"], from: under, to: grown, pull: pull, in: wide).isEmpty)
            }
        }
        // The same window held close to its top and thrown at the screen's upper edge, where macOS makes it fill the screen: its
        // title bar was held, and no edge. Right at the edge, or by a corner, it is a pull.
        let thrown = CGRect(x: under.minX, y: 0, width: under.width, height: 900)
        for (depth, isPull) in [(CGFloat(3), true), (9, false), (14, false)] {
            let start = CGPoint(x: under.minX + 200, y: under.minY + depth)
            precondition(EdgePull(start: start, end: CGPoint(x: start.x, y: 2)).resized(from: under, to: thrown) == isPull, "\(depth)")
        }
        precondition(EdgePull(start: CGPoint(x: under.minX + 6, y: under.minY + 12), end: CGPoint(x: under.minX + 6, y: 12)).resized(from: under, to: thrown))
        // What goes with the pointer: exactly, a little off, or stopped short. Not what goes without it, against it or far ahead.
        for (delta, travel, slack, follows) in [(CGFloat(100), CGFloat(100), CGFloat(16), true), (-90, -100, 16, true), (112, 100, 16, true), (30, 400, 16, true),
                                                (0, 0, 16, true), (-3, 6, 16, true), (-120, 0, 16, false), (-120, 2, 16, false), (120, -100, 16, false),
                                                (300, 100, 16, false), (300, 200, 240, true), (-300, 4, 44, false)] {
            precondition(EdgePull.follows(delta, pointer: travel, slack: slack) == follows, "\(delta) \(travel) \(slack)")
        }
        // The edge between two zones by itself: how far it was pulled, and nothing for a window moved as a whole.
        let seam = quarters.sharedEdge(at: CGPoint(x: under.midX, y: under.minY + 2), of: under, zone: ["lower-right"], in: wide)!
        precondition(seam.pulled(from: under, to: CGRect(x: under.minX, y: under.minY - 80, width: under.width, height: under.height + 80)) == -80)
        precondition(seam.pulled(from: under, to: under.offsetBy(dx: 30, dy: -80)) == nil && seam.pulled(from: under, to: under) == 0)
        precondition(seam.travel(from: CGPoint(x: 10, y: 500), to: CGPoint(x: 400, y: 420)) == -80)
        // Moved as a whole, or by nobody.
        precondition(!EdgePull(start: title, end: CGPoint(x: title.x, y: title.y - 80)).resized(from: under, to: under.offsetBy(dx: 0, dy: -80)))
        precondition(!EdgePull(start: title, end: title).resized(from: under, to: under))
        let fromBorder = CGRect(x: 200, y: 0, width: upper.width - 200, height: upper.height)
        precondition(quarters.dividersResized(zone: ["left"], from: upper, to: fromBorder, in: wide).isEmpty)
        // Both halves of a row split follow a window across them, and a window below a tab bar brings its strip along.
        precondition(quarters.dividersResized(zone: ["left", "right"], from: both, to: CGRect(x: 0, y: 0, width: 1600, height: 500), in: wide).map(\.divider)
            == ["left-split", "right-split"])
        let lowest = quarters.frame(for: "lower-left", in: wide)!, underTabs = StackFrames.windowFrame(zone: lowest, style: .tabBar, members: 2)
        let higher = CGRect(x: underTabs.minX, y: underTabs.minY - 90, width: underTabs.width, height: underTabs.height + 90)
        let up = quarters.dividersResized(zone: ["lower-left"], from: underTabs, to: higher, in: wide, inset: StackFrames.tabBarHeight)
        precondition(up.count == 1 && abs(up[0].fraction * wide.height - (lowest.minY - 90)) < 0.01)
        // The corners belong to nobody: two edges move there.
        precondition(quarters.sharedEdge(at: CGPoint(x: upper.maxX - 2, y: upper.maxY - 3), of: upper, zone: ["left"], in: wide) == nil)
        // One window over everything has no divider at its edges.
        precondition(quarters.sharedEdge(at: CGPoint(x: 1599, y: 450), of: wide, zone: ZoneID.screen("").keys, in: wide) == nil)
    }

    /// A zone's name says where it is, and no two zones of a layout have the same one.
    static func checkZoneNames() {
        func names(_ root: ZoneNode) -> [String] { WindowLayout(id: "x", name: "X", root: root).zones.map(\.title) }
        func split(_ axis: SplitAxis, _ first: ZoneNode, _ second: ZoneNode) -> ZoneNode {
            .split(id: UUID().uuidString, axis: axis, fraction: 0.5, first: first, second: second)
        }
        /// `count` zones along `axis`, each split off the rest.
        func row(_ axis: SplitAxis, _ count: Int) -> ZoneNode {
            count == 1 ? .zone(UUID().uuidString) : split(axis, .zone(UUID().uuidString), row(axis, count - 1))
        }
        let zone = ZoneNode.zone("zone")
        let builtIn: [(WindowLayout, [String])] = [
            (.fullScreen, ["Whole Screen"]), (.halves, ["Left", "Right"]), (.wideRight, ["Left", "Right"]), (.wideLeft, ["Left", "Right"]),
            (.thirds, ["Left", "Center", "Right"]), (.centerFocus, ["Left", "Center", "Right"]),
            (.threeZones, ["Left", "Top Right", "Bottom Right"]), (.twoLeftWideRight, ["Top Left", "Bottom Left", "Right"]),
            (.quarters, ["Top Left", "Bottom Left", "Top Right", "Bottom Right"]),
            (.rows, ["Top", "Bottom"]), (.mainAndStrip, ["Top", "Bottom"]),
            (.sixGrid, ["Top Left", "Bottom Left", "Top Center", "Bottom Center", "Top Right", "Bottom Right"])
        ]
        precondition(Set(builtIn.map(\.0.id)) == Set(WindowLayout.presets.map(\.id)))
        for (layout, expected) in builtIn { precondition(names(layout.root) == expected, "\(layout.name): \(names(layout.root))") }
        let own: [(ZoneNode, [String])] = [
            (row(.rows, 3), ["Top", "Middle", "Bottom"]),
            (row(.columns, 4), ["Left", "Center Left", "Center Right", "Right"]),
            // The same four columns, made by halving both halves.
            (split(.columns, row(.columns, 2), row(.columns, 2)), ["Left", "Center Left", "Center Right", "Right"]),
            (row(.rows, 4), ["Top", "Top Middle", "Bottom Middle", "Bottom"]),
            (row(.columns, 5), ["Left", "Center Left", "Center", "Center Right", "Right"]),
            (row(.columns, 6), ["Left", "Center 1", "Center 2", "Center 3", "Center 4", "Right"]),
            // Three rows between two columns.
            (split(.columns, zone, split(.columns, row(.rows, 3), zone)),
             ["Left", "Top Center", "Middle Center", "Bottom Center", "Right"]),
            // The lower right in two: the first of them is not at the left edge.
            (split(.columns, zone, split(.rows, zone, row(.columns, 2))), ["Left", "Top Right", "Bottom Center", "Bottom Right"]),
            // Four above two.
            (split(.columns, split(.rows, row(.columns, 2), zone), split(.rows, row(.columns, 2), zone)),
             ["Top Left", "Top Center Left", "Bottom Left", "Top Center Right", "Top Right", "Bottom Right"])
        ]
        for (root, expected) in own { precondition(names(root) == expected, "\(expected): \(names(root))") }

        // Whatever somebody builds, the name goes by the edges of the screen that the zone touches.
        var seed: UInt64 = 7
        func roll(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Int((seed >> 33) % UInt64(count))
        }
        func random(_ zones: Int) -> ZoneNode {
            guard zones > 1 else { return .zone(UUID().uuidString) }
            let first = 1 + roll(zones - 1)
            return .split(id: UUID().uuidString, axis: roll(2) == 0 ? .columns : .rows, fraction: 0.3 + Double(roll(5)) / 10,
                          first: random(first), second: random(zones - first))
        }
        for _ in 0..<2_000 {
            let layout = WindowLayout(id: "x", name: "X", root: random(1 + roll(WindowLayout.maximumZones)))
            let zones = layout.zones, titles = zones.map(\.title)
            precondition(Set(titles).count == titles.count, "\(titles)")
            for zone in zones {
                func check(_ start: Bool, _ end: Bool, _ first: String, _ between: String, _ last: String) {
                    let words = zone.title.split(separator: " ").map(String.init)
                    let expected = start && end ? [] : start ? [first] : end ? [last] : [between]
                    // One that lies between others can also be the first or the last of those.
                    let found = [first, between, last].filter(words.contains)
                    precondition(expected == [between] ? found.contains(between) : found == expected, "\(zone.title) in \(titles)")
                }
                check(zone.frame.minX == 0, zone.frame.maxX == 1_000, "Left", "Center", "Right")
                check(zone.frame.minY == 0, zone.frame.maxY == 1_000, "Top", "Middle", "Bottom")
            }
            // The menu and the preview on a real display say the same.
            precondition(layout.geometry(in: CGRect(x: -137, y: 44, width: 1001, height: 743)).zones.map(\.title) == titles)
        }
    }

    /// Where a window in the zones `keys` of `old` goes when `new` takes over.
    static func goal(of keys: [String], from old: WindowLayout, to new: WindowLayout) -> [String] {
        let place = old.place(of: ZoneID(display: "display", keys: keys))!
        return new.zones(for: [place])[place]!
    }

    static func checkCustomLayout() {
        let bounds = CGRect(x: -137, y: 44, width: 1001, height: 743)
        let preset = WindowLayout.threeZones
        let original = preset.geometry(in: bounds)
        let left = original.zones[0]
        let upper = original.zones[1]
        let lower = original.zones[2]
        precondition(left.frame.width == 600 && left.frame.height == 743)
        precondition(upper.frame.maxY == lower.frame.minY)
        precondition(preset.zone(at: CGPoint(x: lower.frame.midX, y: lower.frame.minY), in: bounds)?.id == lower.id)
        precondition(goal(of: [lower.id], from: preset, to: .halves) == [upper.id])
        // Merging: siblings merge directly; zones in different subtrees merge their smallest common subtree.
        precondition(preset.root.mergeGroup("right", "lower-right") == ["right", "lower-right"])
        let mergedRight = WindowLayout(id: "m", name: "M", root: preset.root.merging("lower-right", "right")!)
        precondition(mergedRight.isValid && mergedRight.zones.map(\.id) == ["left", "lower-right"])
        precondition(mergedRight.frame(for: "lower-right", in: bounds) == upper.frame.union(lower.frame))
        precondition(preset.root.mergeGroup("left", "lower-right") == ["left", "right", "lower-right"])
        // Everything can merge down to a single full-screen zone.
        let single = WindowLayout(id: "x", name: "X", root: preset.root.merging("left", "right")!)
        precondition(single.isValid && single.zones.count == 1 && single.zones[0].title == "Whole Screen")
        precondition(single.frame(for: "left", in: bounds) == bounds && single.geometry(in: bounds).dividers.isEmpty)
        precondition(goal(of: ["lower-right"], from: preset, to: single) == ["left"])
        // Every built-in preset is valid, has unique IDs and tiles the screen exactly.
        precondition(Set(WindowLayout.presets.map(\.id)).count == WindowLayout.presets.count)
        precondition(Set(WindowLayout.presets.map(\.name)).count == WindowLayout.presets.count)
        for layout in WindowLayout.presets {
            precondition(layout.isValid, layout.name)
            let zones = layout.geometry(in: bounds).zones
            precondition(zones.map(\.frame).reduce(CGRect.null) { $0.union($1) } == bounds, layout.name)
            precondition(zones.map { $0.frame.width * $0.frame.height }.reduce(0, +) == bounds.width * bounds.height, layout.name)
        }
        precondition(WindowLayout.thirds.zones.map(\.id) == ["left", "center", "right"])
        precondition(WindowLayout.sixGrid.zones.count == 6 && WindowLayout.fullScreen.zones.count == 1)
        // Presets can be customized in place and reset; old libraries without `overrides` still decode.
        var presetLibrary = LayoutLibrary()
        var custom = WindowLayout.halves
        custom.name = "My Halves"
        custom.root = custom.root.resizing("main", to: 0.3)
        presetLibrary.update(custom, select: false)
        precondition(presetLibrary.isCustomized("equal-halves") && presetLibrary.layouts[0] == custom && presetLibrary.saved.isEmpty)
        let reloaded = LayoutLibrary.restore(from: try! JSONEncoder().encode(presetLibrary))
        precondition(reloaded.layouts[0] == custom)
        presetLibrary.update(.halves, select: false)
        precondition(!presetLibrary.isCustomized("equal-halves") && presetLibrary.layouts[0] == .halves)
        presetLibrary.update(single)
        presetLibrary.remove("x")
        precondition(presetLibrary.saved.isEmpty && presetLibrary.selectedID == WindowLayout.halves.id)
        let legacy = Data(#"{"saved":[],"selectedID":"wide-right"}"#.utf8)
        precondition(LayoutLibrary.restore(from: legacy).selectedID == "wide-right")
        precondition(preset.root.mergeGroup("left", "left") == nil)

        var edited = WindowLayout(id: "custom", name: "Reading and Notes", root: preset.root)
        edited.root = edited.root.resizing(original.dividers[1].id, to: 0.65)
        let resized = edited.geometry(in: bounds)
        precondition(resized.zones.map(\.id) == original.zones.map(\.id))
        precondition(resized.zones[0].frame == left.frame)
        precondition(resized.zones[1].frame.height == 482)
        precondition(resized.zones[1].frame.union(resized.zones[2].frame) == upper.frame.union(lower.frame))
        edited.root = edited.root.replacingZone(lower.id, axis: .columns)
        precondition(edited.zones.count == 4 && edited.zones[2].id == lower.id)

        var library = LayoutLibrary()
        library.update(edited)
        let loaded = LayoutLibrary.restore(from: try! JSONEncoder().encode(library))
        precondition(loaded.selected == edited)
        precondition(loaded.layouts.map { $0.id } == WindowLayout.presets.map { $0.id } + [edited.id])
        precondition(LayoutLibrary.restore(from: nil, legacyName: WindowLayout.wideRight.name).selected == .wideRight)
        // One that can't be read, because a later version has stored something new in it, doesn't take the others along.
        library.update(custom, select: false)
        var stored = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(library)) as! [String: Any]
        let unknown: [String: Any] = ["id": "new", "name": "From later", "root": ["grid": ["rows": 2]]]
        stored["saved"] = [unknown] + (stored["saved"] as! [Any])
        stored["overrides"] = (stored["overrides"] as! [String: Any]).merging([WindowLayout.wideRight.id: unknown]) { $1 }
        let readable = LayoutLibrary.restore(from: try! JSONSerialization.data(withJSONObject: stored))
        precondition(readable.saved == [edited] && readable.overrides == [custom.id: custom] && readable.selected == edited)
        library.update(.halves, select: false)
        // The welcome screen draws every built-in layout as three columns with two parts each.
        for layout in WindowLayout.presets {
            let shape = LayoutShape(layout), cells = zip(shape.cells, shape.numbers).filter { $0.1 != nil }
            precondition(cells.count == layout.zones.count, layout.name)
            for (zone, cell) in zip(layout.zones, cells) {
                precondition(abs(zone.frame.minX - cell.0.minX * 1000) < 1.5 && abs(zone.frame.minY - cell.0.minY * 1000) < 1.5
                    && abs(zone.frame.width - cell.0.width * 1000) < 1.5 && abs(zone.frame.height - cell.0.height * 1000) < 1.5, layout.name)
            }
            // On the way to any other one the zones fill the picture, without a gap and without lying on each other.
            for other in WindowLayout.presets {
                let way = shape.path(to: LayoutShape(other))
                for step in 0...4 {
                    let cells = way.from.mixed(with: way.to, Double(step) / 4).cells
                    precondition(cells.allSatisfy { $0.width > -0.001 && $0.height > -0.001 })
                    precondition(abs(cells.reduce(0) { $0 + $1.width * $1.height } - 1) < 0.000001)
                }
            }
        }
        // One that somebody has changed is shown as it was, if it can't be drawn like that.
        var changed = WindowLayout.halves
        changed.root = changed.root.replacingZone("left", axis: .rows)
        precondition(LayoutShape(changed).numbers.compactMap { $0 }.count == 3)
        changed.root = changed.root.replacingZone("left", axis: .rows)
        precondition(LayoutShape(changed) == LayoutShape(.halves))
        // The first start, and the one after Reset Multisway: Equal Halves on every display.
        precondition(LayoutLibrary.restore(from: nil).selected == .halves)
        precondition(WorkspaceLibrary.restore(from: nil).layouts(in: .restore(from: nil)).layout(for: "any display") == .halves)
        var invalid = edited
        invalid.root = .split(id: "split", axis: .rows, fraction: 0.5, first: .zone("same"), second: .zone("same"))
        library.update(invalid)
        precondition(LayoutLibrary.restore(from: try! JSONEncoder().encode(library)).selected == .halves)

        var stacks = WindowStacks()
        let zone = ZoneID(display: "primary", key: upper.id)
        let safari = WindowID()
        let notes = WindowID()
        stacks.place(safari, in: zone, frame: upper.frame)
        stacks.place(notes, in: zone, frame: upper.frame)
        for id in [safari, notes] {
            let updated = resized.zones[1].frame
            stacks.updateFrame(of: id, in: zone, to: updated)
            stacks.reconcile(id, observedFrame: updated)
        }
        precondition(stacks.members(in: zone).map(\.id) == [safari, notes])
        precondition(stacks.selectedWindow(in: zone) == notes)
        precondition(stacks.candidate(in: zone, from: notes, direction: .next, skipping: []) == safari)
    }

    static func checkWorkspaceProfiles() {
        let laptop = WindowDisplay(id: "laptop", bounds: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                   usableBounds: CGRect(x: 0, y: 40, width: 1600, height: 860))
        let externalID = "disconnected"
        var catalog = LayoutLibrary()
        let named = WindowLayout(id: "saved", name: "Reading", root: WindowLayout.threeZones.root)
        catalog.update(named, select: false)
        let reading = WorkspaceProfile(name: "Reading", assignments: [laptop.id: named.id, externalID: WindowLayout.wideRight.id])
        var library = WorkspaceLibrary(assignments: reading.assignments, profiles: [reading])
        precondition(library.capturedAssignments(for: [laptop], fallback: catalog.selectedID)[externalID] == WindowLayout.wideRight.id)
        precondition(!library.nameAvailable("reading") && library.nameAvailable("Reading", excluding: reading.id))
        library = WorkspaceLibrary.restore(from: try! JSONEncoder().encode(library))
        precondition(library.profiles == [reading])
        let layouts = library.layouts(in: catalog)
        precondition(layouts.layout(for: laptop.id) == named)
        precondition(layouts.layout(for: externalID) == .wideRight)
        precondition(layouts.layout(for: "new-display") == .halves)
        library.assignments = [laptop.id: WindowLayout.halves.id, externalID: "unknown-layout"]
        let simpler = library.layouts(in: catalog)
        precondition(goal(of: ["lower-right"], from: named, to: simpler.layout(for: laptop.id)) == ["right"])
        precondition(simpler.layout(for: externalID) == .halves)
        precondition(library.profiles[0].assignments[externalID] == WindowLayout.wideRight.id)

        let upper = ZoneID(display: laptop.id, key: "right")
        let lower = ZoneID(display: laptop.id, key: "lower-right")
        var stacks = WindowStacks()
        let safari = WindowID()
        let notes = WindowID()
        let other = WindowID()
        stacks.place(safari, in: upper, frame: named.region(upper, in: laptop.usableBounds)!.frame)
        stacks.place(notes, in: upper, frame: named.region(upper, in: laptop.usableBounds)!.frame)
        stacks.place(other, in: lower, frame: named.region(lower, in: laptop.usableBounds)!.frame)
        // Two stacks become one: each keeps its order, and the window used last is in front.
        var none: [WindowID: ZoneID] = [:]
        stacks.change(on: laptop.id, from: named, to: simpler.layout(for: laptop.id), of: laptop.id, returns: &none)
        precondition(stacks.members(in: upper).map(\.id) == [safari, notes, other])
        precondition(stacks.selectedWindow(in: upper) == other)
        precondition(stacks.cycleZone(focused: nil, display: laptop.id) == upper)
    }

    static func checkDisplayAssignments() {
        // Each display keeps its own layout, connected or not, and a divider adjustment only applies
        // while that display still uses the layout it was made on.
        var workspace = WorkspaceLibrary()
        workspace.assignments = ["built-in": "three-columns", "external": "wide-left"]
        let library = LayoutLibrary()
        var tweaked = WindowLayout.wideLeft
        tweaked.root = tweaked.root.resizing("main", to: 0.7)
        let layouts = workspace.layouts(in: library, adjusted: ["external": tweaked])
        precondition(layouts.layout(for: "built-in") == .thirds && layouts.layout(for: "external") == tweaked)
        precondition(layouts.layout(for: "never-seen") == .halves)
        workspace.assignments["external"] = "four-quarters"
        precondition(workspace.layouts(in: library, adjusted: ["external": tweaked]).layout(for: "external") == .quarters)
        let restored = WorkspaceLibrary.restore(from: try! JSONEncoder().encode(workspace))
        precondition(restored.assignments == workspace.assignments)
        let adjustments = try! JSONDecoder().decode([String: WindowLayout].self, from: JSONEncoder().encode(["external": tweaked]))
        precondition(adjustments["external"] == tweaked)
    }

    /// Another layout: where the windows of the zones before go.
    static func checkLayoutChange() {
        func places(_ layout: WindowLayout) -> [ZonePlace] { layout.zones.map { layout.place(of: ZoneID(display: "d", key: $0.id))! } }
        func goals(_ old: WindowLayout, _ new: WindowLayout) -> [String] {
            let goals = new.zones(for: places(old))
            return places(old).map { place in new.zones.first { [$0.id] == goals[place]! }!.title }
        }
        precondition(goals(.halves, .rows) == ["Top", "Bottom"] && goals(.rows, .halves) == ["Left", "Right"])
        precondition(goals(.halves, .thirds) == ["Left", "Right"] && goals(.thirds, .halves) == ["Left", "Right", "Right"])
        precondition(goals(.rows, .thirds) == ["Left", "Right"] && goals(.thirds, .rows) == ["Top", "Bottom", "Bottom"])
        precondition(goals(.rows, .threeZones) == ["Left", "Bottom Right"] && goals(.threeZones, .thirds) == ["Left", "Right", "Center"])
        precondition(goals(.quarters, .rows) == ["Top", "Bottom", "Top", "Bottom"])
        precondition(goals(.sixGrid, .fullScreen) == Array(repeating: "Whole Screen", count: 6))
        for old in WindowLayout.presets {
            for new in WindowLayout.presets where old.id != new.id {
                let goals = new.zones(for: places(old)), pair = "\(old.name) to \(new.name)"
                func zone(_ place: ZonePlace) -> WindowLayout.Zone { new.zones.first { [$0.id] == goals[place]! }! }
                func isStranger(_ place: ZonePlace) -> Bool { !new.zones.contains { [$0.id] == place.keys } }
                for place in places(old) {
                    precondition(isStranger(place) ? !place.frame.intersection(zone(place).frame).isEmpty : [zone(place).id] == place.keys, pair)
                }
                // An empty zone was out of reach, or the only one who reached it has a zone to itself.
                for empty in new.zones where !goals.values.contains([empty.id]) {
                    for place in places(old) where isStranger(place) && place.share(of: empty.frame) > 0 {
                        let beside = places(old).filter { goals[$0]! == goals[place]! && $0.share(of: place.frame) == 0 }
                        precondition(beside.isEmpty, "\(pair): \(empty.title) stays empty")
                    }
                }
            }
        }

        // Stacks come together: the windows stand in the order they came, and the one used last is in front.
        let bounds = CGRect(x: 0, y: 0, width: 1200, height: 800), ids = (0..<5).map { _ in WindowID() }
        func zone(_ key: String, on display: String = "d") -> ZoneID { ZoneID(display: display, key: key) }
        var stacks = WindowStacks(), away: [WindowID: ZoneID] = [:]
        for (id, key) in zip(ids, ["right", "left", "right", "left"]) { stacks.place(id, in: zone(key), frame: bounds) }
        stacks.select(ids[1], in: zone("left"))
        stacks.change(on: "d", from: .halves, to: .fullScreen, of: "d", returns: &away)
        precondition(stacks.members(in: zone("main")).map(\.id) == Array(ids[0..<4]))
        precondition(stacks.selectedWindow(in: zone("main")) == ids[1] && stacks.cycleZone(focused: nil, display: "d") == zone("main"))
        // The same layout with a zone split off: whoever was in it joins the zone that takes its place.
        let split = try! WindowLayout.halves.splitting("left", side: .below, newKey: "new", splitID: "s", in: bounds).get()
        stacks = WindowStacks()
        stacks.place(ids[0], in: zone("left"), frame: bounds)
        stacks.place(ids[1], in: zone("new"), frame: bounds)
        stacks.place(ids[2], in: zone("right"), frame: bounds)
        stacks.change(on: "d", from: split, to: .halves, of: "d", returns: &away)
        precondition(stacks.members(in: zone("left")).map(\.id) == [ids[0], ids[1]] && stacks.selectedWindow(in: zone("left")) == ids[1])
        precondition(stacks.members(in: zone("right")).map(\.id) == [ids[2]])
        // The display is gone: its windows go to the other one. One of them is maximized, and comes back to the zone that took
        // the place of its own.
        stacks.place(ids[3], in: zone("left", on: "gone"), frame: bounds)
        stacks.place(ids[4], in: .screen("gone"), frame: bounds)
        away = [ids[4]: zone("right", on: "gone")]
        stacks.change(on: "gone", from: .halves, to: .rows, of: "d", returns: &away)
        precondition(stacks.members(in: zone("upper")).map(\.id) == [ids[3]] && away == [ids[4]: zone("lower")])
        precondition(stacks.zone(of: ids[4]) == .screen("gone") && stacks.members(in: zone("left")).count == 2)
        // The windows that are there already stay, and their zones aren't empty for the ones that come.
        stacks = WindowStacks()
        stacks.place(ids[0], in: zone("left"), frame: bounds)
        stacks.place(ids[1], in: zone("right", on: "gone"), frame: bounds)
        stacks.place(ids[2], in: zone("center", on: "gone"), frame: bounds)
        stacks.change(on: "gone", from: .sixGrid, to: .halves, of: "d", returns: &away)
        precondition(stacks.members(in: zone("left")).map(\.id) == [ids[0]] && stacks.members(in: zone("right")).map(\.id) == [ids[1], ids[2]])
    }

    /// Every window has a home, the zone where the user left it. Another layout only borrows it.
    static func checkHomes() {
        let bounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        func zone(_ key: String) -> ZoneID { ZoneID(display: "d", key: key) }
        /// Which windows are where, in which order, and which one is in front.
        func seen(_ stacks: WindowStacks) -> [ZoneID: [WindowID?]] {
            Dictionary(uniqueKeysWithValues: stacks.occupiedZones.map { ($0, stacks.members(in: $0).map(\.id) + [stacks.selectedWindow(in: $0)]) })
        }
        func change(_ stacks: inout WindowStacks, _ away: inout [WindowID: ZoneID], _ path: WindowLayout...) {
            for (old, new) in zip(path, path.dropFirst()) { stacks.change(on: "d", from: old, to: new, of: "d", returns: &away) }
        }
        var none: [WindowID: ZoneID] = [:]
        // There and back between all built-in layouts, also over a third one: everything is as it was.
        for old in WindowLayout.presets {
            var stacks = WindowStacks()
            let ids = (0..<old.zones.count * 2).map { _ in WindowID() }
            for (index, id) in ids.enumerated() { stacks.place(id, in: zone(old.zones[index % old.zones.count].id), frame: bounds) }
            stacks.select(ids[0], in: stacks.zone(of: ids[0])!)
            let before = seen(stacks)
            for first in WindowLayout.presets where first.id != old.id {
                for second in WindowLayout.presets {
                    var copy = stacks
                    change(&copy, &none, old, first, second, old)
                    precondition(seen(copy) == before, "\(old.name), \(first.name), \(second.name)")
                }
            }
        }
        // Two or three windows on the right and none on the left: that is how it comes back.
        for count in 2...3 {
            var stacks = WindowStacks()
            for _ in 0..<count { stacks.place(WindowID(), in: zone("right"), frame: bounds) }
            let before = seen(stacks)
            for first in WindowLayout.presets {
                for second in WindowLayout.presets {
                    change(&stacks, &none, .halves, first, second, .halves)
                    precondition(seen(stacks) == before && stacks.members(in: zone("left")).isEmpty, "\(first.name), \(second.name)")
                }
            }
        }
        // Moved by hand meanwhile: that window has a new home, and the other ones go back to theirs.
        var stacks = WindowStacks()
        let mail = WindowID(), notes = WindowID(), safari = WindowID()
        stacks.place(mail, in: zone("left"), frame: bounds)
        stacks.place(notes, in: zone("left"), frame: bounds)
        stacks.place(safari, in: zone("right"), frame: bounds)
        change(&stacks, &none, .halves, .quarters)
        stacks.place(notes, in: zone("lower-left"), frame: bounds)
        change(&stacks, &none, .quarters, .halves)
        precondition(stacks.members(in: zone("left")).map(\.id) == [mail, notes] && stacks.zone(of: safari) == zone("right"))
        change(&stacks, &none, .halves, .quarters)
        precondition(stacks.zone(of: mail) == zone("left") && stacks.zone(of: notes) == zone("lower-left"))
        // Put on a stack, it goes along with the window in front, wherever that one is at home.
        stacks.place(notes, in: zone("right"), frame: bounds)
        for (old, new) in zip([.quarters] + WindowLayout.presets, WindowLayout.presets) {
            change(&stacks, &none, old, new)
            precondition(stacks.zone(of: notes) == stacks.zone(of: safari), new.name)
        }
        // A line dragged, or another window closed, is nothing that the others have to do with.
        stacks = WindowStacks()
        for (id, key) in [(mail, "left"), (notes, "center"), (safari, "right")] { stacks.place(id, in: zone(key), frame: bounds) }
        change(&stacks, &none, .thirds, .halves)
        var dragged = WindowLayout.halves
        dragged.root = dragged.root.resizing("main", to: 0.7)
        change(&stacks, &none, .halves, dragged)
        stacks.remove(mail)
        change(&stacks, &none, dragged, .thirds)
        precondition(stacks.zone(of: notes) == zone("center") && stacks.zone(of: safari) == zone("right"))
        // Zones merged: their windows belong together from then on, whatever home they had before.
        var merged = WindowLayout.quarters
        merged.root = merged.root.merging("left", "lower-left")!
        stacks = WindowStacks()
        stacks.place(mail, in: zone("upper"), frame: bounds)
        stacks.place(notes, in: zone("lower"), frame: bounds)
        change(&stacks, &none, .rows, .quarters)
        precondition(stacks.zone(of: mail) == zone("left") && stacks.zone(of: notes) == zone("lower-left"))
        stacks.combine([zone("left"), zone("lower-left")], into: zone("left"), selecting: notes)
        change(&stacks, &none, .quarters, merged)
        change(&stacks, &none, merged, .rows)
        precondition(stacks.members(in: zone("upper")).map(\.id) == [mail, notes] && stacks.selectedWindow(in: zone("upper")) == notes)
        // Maximized meanwhile: it goes with the others, and comes back to its home.
        stacks = WindowStacks()
        var away: [WindowID: ZoneID] = [:]
        stacks.place(mail, in: zone("left"), frame: bounds)
        stacks.place(safari, in: zone("right"), frame: bounds)
        change(&stacks, &away, .halves, .rows)
        away[safari] = zone("lower")
        stacks.place(safari, in: .screen("d"), frame: bounds)
        change(&stacks, &away, .rows, .thirds)
        precondition(away[safari] == zone("right") && stacks.zone(of: safari) == .screen("d") && stacks.zone(of: mail) == zone("left"))
        // Taken from there to another zone by hand: it moves like any other, the zone it came from counts no more.
        stacks.place(safari, in: zone("center"), frame: bounds)
        change(&stacks, &away, .thirds, .fullScreen)
        precondition(stacks.members(in: zone("main")).map(\.id) == [mail, safari])

        // Used like a person does, at random: every window is at home in the layout where it was put, and the ones that were put
        // together stay together.
        var state: UInt64 = 11
        func roll(_ count: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((value ^ (value >> 31)) % UInt64(count))
        }
        func layout() -> WindowLayout { WindowLayout.presets[roll(WindowLayout.presets.count)] }
        for round in 0..<400 {
            var stacks = WindowStacks(), current = layout(), ids: [WindowID] = [], homes: [WindowID: [String]] = [:]
            for step in 0..<10 {
                // One thing by hand: a new window, one moved, one used, one closed.
                switch ids.isEmpty ? 0 : roll(5) {
                case let hand where hand < 3:
                    if hand == 0 { ids.append(WindowID()) }
                    let id = hand == 0 ? ids.last! : ids[roll(ids.count)], target = current.zones[roll(current.zones.count)].id
                    if stacks.zone(of: id) != zone(target) {
                        homes[id] = stacks.selectedWindow(in: zone(target)).flatMap { homes[$0] } ?? [current.id, target]
                    }
                    stacks.place(id, in: zone(target), frame: bounds)
                case 3: let id = ids[roll(ids.count)]; stacks.select(id, in: stacks.zone(of: id)!)
                default: stacks.remove(ids.remove(at: roll(ids.count)))
                }
                for zone in stacks.occupiedZones where stacks.selectedWindow(in: zone) == nil {
                    stacks.mark(stacks.members(in: zone)[0].id, in: zone)
                }
                for _ in 0..<(1 + roll(3)) {
                    let next = layout()
                    change(&stacks, &none, current, next)
                    current = next
                }
                for id in ids {
                    precondition(homes[id]![0] != current.id || stacks.zone(of: id) == zone(homes[id]![1]), "round \(round), step \(step): \(current.name)")
                    precondition(ids.allSatisfy { homes[$0] != homes[id] || stacks.zone(of: $0) == stacks.zone(of: id) }, "round \(round), step \(step): \(current.name)")
                }
                // Without a hand in between, a layout looks the same every time.
                let left = seen(stacks)
                change(&stacks, &none, current, layout(), layout(), current)
                precondition(seen(stacks) == left, "round \(round), step \(step): \(current.name)")
            }
        }
    }

    static func checkZoneNavigation() {
        let bounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let three = WindowLayout.threeZones          // left | (right over lower-right)
        func zone(_ key: String) -> ZoneID { ZoneID(display: "d", key: key) }
        precondition(three.neighbor(of: zone("left"), toward: .right, in: bounds) == "right")   // tie → upper
        precondition(three.farthestZone(toward: .right, through: CGPoint(x: 300, y: 600), in: bounds) == "lower-right")
        // Odd heights round one zone a point taller; that must still count as a tie.
        precondition(three.neighbor(of: zone("left"), toward: .right, in: CGRect(x: 0, y: 39, width: 1800, height: 1073)) == "right")
        precondition(three.farthestZone(toward: .left, through: CGPoint(x: 1000, y: 100), in: bounds) == "left")
        precondition(WindowLayout.thirds.farthestZone(toward: .right, through: CGPoint(x: 600, y: 400), in: bounds) == "right")
        precondition(WindowLayout.thirds.farthestZone(toward: .down, through: CGPoint(x: 600, y: 400), in: bounds) == "center")
        precondition(three.neighbor(of: zone("right"), toward: .left, in: bounds) == "left")
        precondition(three.neighbor(of: zone("lower-right"), toward: .left, in: bounds) == "left")
        precondition(three.neighbor(of: zone("right"), toward: .down, in: bounds) == "lower-right")
        precondition(three.neighbor(of: zone("lower-right"), toward: .up, in: bounds) == "right")
        precondition(three.neighbor(of: zone("left"), toward: .left, in: bounds) == nil)
        precondition(three.neighbor(of: zone("right"), toward: .right, in: bounds) == nil)
        let six = WindowLayout.sixGrid
        precondition(six.neighbor(of: zone("left"), toward: .right, in: bounds) == "center")
        precondition(six.neighbor(of: zone("center"), toward: .down, in: bounds) == "lower-center")
        precondition(six.neighbor(of: zone("lower-right"), toward: .left, in: bounds) == "lower-center")
        // A span moves as a whole: the two right zones together have the left zone as their neighbour.
        precondition(three.neighbor(of: ZoneID(display: "d", keys: ["right", "lower-right"]), toward: .left, in: bounds) == "left")
        // Entering a display from the left lands in a zone on its left edge, at the same height.
        precondition(three.entryZone(movingToward: .left, along: 0.2, in: bounds) == "right")
        precondition(three.entryZone(movingToward: .left, along: 0.8, in: bounds) == "lower-right")
        precondition(three.entryZone(movingToward: .right, along: 0.5, in: bounds) == "left")
        precondition(WindowLayout.fullScreen.entryZone(movingToward: .up, along: 0.5, in: bounds) == "main")
        // Displays: right of the built-in screen, then nothing further right.
        let main = WindowDisplay(id: "main", bounds: CGRect(x: 0, y: 0, width: 1800, height: 1169), usableBounds: bounds)
        let right = WindowDisplay(id: "right", bounds: CGRect(x: 1800, y: -200, width: 2560, height: 1440), usableBounds: bounds)
        let above = WindowDisplay(id: "above", bounds: CGRect(x: 200, y: -1080, width: 1920, height: 1080), usableBounds: bounds)
        let all = [main, right, above]
        precondition(WindowDisplay.neighbor(of: main, toward: .right, among: all)?.id == "right")
        precondition(WindowDisplay.neighbor(of: right, toward: .left, among: all)?.id == "main")
        precondition(WindowDisplay.neighbor(of: main, toward: .up, among: all)?.id == "above")
        precondition(WindowDisplay.neighbor(of: right, toward: .right, among: all) == nil)
        precondition(WindowDisplay.neighbor(of: main, toward: .down, among: all) == nil)
    }

    static func checkStacks() {
        let left = ZoneID(display: "primary", key: "left")
        let right = ZoneID(display: "primary", key: "right")
        let frame = CGRect(x: 0, y: 24, width: 400, height: 650)
        let pdf = WindowID()
        let safari1 = WindowID()
        let notes = WindowID()
        let safari2 = WindowID()
        var stacks = WindowStacks()

        func candidate(_ from: WindowID?, _ direction: StackDirection,
                       skipping: Set<WindowID> = []) -> WindowID? {
            stacks.candidate(in: right, from: from, direction: direction, skipping: skipping)
        }

        stacks.place(pdf, in: left, frame: frame)
        let restoreSize = CGSize(width: 360, height: 480)
        stacks.place(safari1, in: right, frame: frame, restoreSize: restoreSize)
        stacks.place(notes, in: right, frame: frame)
        stacks.place(safari2, in: right, frame: frame)
        precondition(candidate(safari2, .next) == safari1)
        precondition(candidate(safari2, .previous) == notes)
        precondition(candidate(safari1, .next, skipping: [notes]) == safari2)
        precondition(candidate(safari1, .next, skipping: [safari1, safari2, notes]) == nil)
        precondition(stacks.cycleZone(focused: pdf, display: "primary") == left)
        precondition(stacks.cycleZone(focused: nil, display: "primary") == right)
        precondition(stacks.cycleZone(focused: nil, display: "external") == nil)
        precondition(stacks.switcherZones(focused: pdf, display: "primary") == [right])
        precondition(stacks.switcherZones(focused: pdf, display: "external").isEmpty)

        stacks.place(notes, in: right, frame: frame)
        precondition(stacks.members(in: right).map(\.id) == [safari1, notes, safari2])
        stacks.remove(notes)
        precondition(candidate(nil, .next) == safari2)
        precondition(candidate(nil, .previous) == safari1)
        precondition(candidate(safari1, .next) == safari2)
        precondition(candidate(safari1, .previous) == safari2)

        stacks.reconcile(safari2, observedFrame: frame.offsetBy(dx: 1, dy: 0))
        precondition(stacks.zone(of: safari2) == right)
        stacks.reconcile(safari2, observedFrame: frame.offsetBy(dx: 60, dy: 0))
        precondition(stacks.zone(of: safari2) == nil)
        precondition(candidate(nil, .next) == safari1)

        let wider = frame.insetBy(dx: -20, dy: 0)
        stacks.updateFrame(of: safari1, in: right, to: wider)
        stacks.reconcile(safari1, observedFrame: wider)
        precondition(stacks.zone(of: safari1) == right)
        precondition(stacks.members(in: left).map(\.id) == [pdf])
        precondition(stacks.members(in: left).first?.frame == frame)

        stacks.place(safari1, in: left, frame: frame)
        precondition(stacks.members(in: right).isEmpty)
        precondition(stacks.members(in: left).map(\.id) == [pdf, safari1])
        precondition(stacks.selectedWindow(in: left) == safari1)
        precondition(stacks.member(safari1)?.restoreSize == restoreSize)
        precondition(stacks.switcherZones(focused: safari1, display: "primary") == [left])

        let zoomed = CGRect(x: 0, y: 24, width: 900, height: 700)
        stacks.reconcile(safari1, observedFrame: zoomed)
        precondition(stacks.member(safari1)?.isResized == true)
        precondition(stacks.candidate(in: left, from: pdf, direction: .next, skipping: []) == pdf)
        stacks.reconcile(safari1, observedFrame: frame)
        precondition(stacks.member(safari1)?.isResized == false)
        precondition(stacks.candidate(in: left, from: pdf, direction: .next, skipping: []) == safari1)
        precondition(stacks.members(in: left).map(\.id) == [pdf, safari1])
    }

    static func checkStackFrames() {
        let zone = CGRect(x: 910, y: 39, width: 890, height: 1072)
        let bar = StackFrames.tabBarHeight
        // Pill style, or a single window: the window fills the zone.
        precondition(StackFrames.windowFrame(zone: zone, style: .pill, members: 3) == zone)
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: 1) == zone)
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: 0) == zone)
        // Tab bar with two or more: the window starts right below the strip, and the two never overlap.
        let below = StackFrames.windowFrame(zone: zone, style: .tabBar, members: 2)
        precondition(below == CGRect(x: 910, y: 39 + bar, width: 890, height: 1072 - bar))
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: 5) == below)
        let strip = StackFrames.tabBarFrame(zone: zone)
        precondition(strip == CGRect(x: 910, y: 39, width: 890, height: bar))
        precondition(strip.maxY == below.minY && strip.union(below) == zone && !strip.intersects(below))
        // A very short zone keeps its full height.
        let short = CGRect(x: 0, y: 0, width: 400, height: StackFrames.minimumInsetZoneHeight - 1)
        precondition(StackFrames.windowFrame(zone: short, style: .tabBar, members: 2) == short)
        // Auto-join accepts the zone and, in tab bar style, the space below the strip, within 2 pt.
        precondition(StackFrames.matchesZone(zone.insetBy(dx: 1, dy: 1), zone: zone, style: .pill))
        precondition(StackFrames.matchesZone(below.offsetBy(dx: 0, dy: 1.5), zone: zone, style: .tabBar))
        precondition(!StackFrames.matchesZone(below, zone: zone, style: .pill))
        precondition(!StackFrames.matchesZone(below.offsetBy(dx: 0, dy: 6), zone: zone, style: .tabBar))
        // A span is a zone too.
        let layout = WindowLayout.thirds
        let display = WindowDisplay(id: "d", bounds: CGRect(x: 0, y: 0, width: 1500, height: 900),
                                    usableBounds: CGRect(x: 0, y: 25, width: 1500, height: 875))
        let span = layout.region(ZoneID(display: "d", keys: ["left", "center"]), in: display.usableBounds)!.frame
        precondition(StackFrames.windowFrame(zone: span, style: .tabBar, members: 2).minY == span.minY + bar)

        // Linked resizing below a tab bar: the lower zone of Top and Bottom.
        let rows = WindowLayout.rows
        let bounds = CGRect(x: 0, y: 25, width: 1200, height: 800)
        let lowerZone = rows.frame(for: "lower", in: bounds)!
        let lowerWindow = StackFrames.windowFrame(zone: lowerZone, style: .tabBar, members: 2)
        let edge = rows.sharedEdge(at: CGPoint(x: lowerWindow.midX, y: lowerWindow.minY + 1), of: lowerWindow,
                                   zone: ["lower"], in: bounds, inset: bar)!
        precondition(edge.leading && edge.inset == bar)
        // Dragging the window's top edge up 50 pt moves the divider up 50 pt.
        let grown = CGRect(x: lowerWindow.minX, y: lowerWindow.minY - 50, width: lowerWindow.width, height: lowerWindow.height + 50)
        let fraction = edge.fraction(afterResizeFrom: lowerWindow, to: grown)!
        let moved = DisplayLayouts(fallback: rows).resizing(display: "d", divider: edge.divider.id, fraction: fraction)!.1
        let movedZone = moved.frame(for: "lower", in: bounds)!
        precondition(abs(movedZone.minY - (lowerZone.minY - 50)) <= 1)
        // The pointer at the zone's own top edge (on the strip) is not the window's edge.
        precondition(rows.sharedEdge(at: CGPoint(x: lowerWindow.midX, y: lowerZone.minY - 1), of: lowerWindow,
                                     zone: ["lower"], in: bounds, inset: bar) == nil)

        // A window behind the one in front, while a line is dragged. Inside its room it is left alone, whatever its size.
        let room = CGRect(x: 800, y: 100, width: 600, height: 900)
        precondition(StackFrames.tucked(room, into: room, least: .zero) == nil)
        precondition(StackFrames.tucked(CGRect(x: 900, y: 100, width: 500, height: 900), into: room, least: .zero) == nil)
        // Its left side has to come in: that side goes a sixth further, and there is time until it sticks out again.
        let tucked = StackFrames.tucked(CGRect(x: 790, y: 100, width: 610, height: 900), into: room, least: .zero)!
        precondition(tucked == CGRect(x: 900, y: 100, width: 500, height: 900))
        precondition(StackFrames.tucked(tucked, into: CGRect(x: 895, y: 100, width: 505, height: 900), least: .zero) == nil)
        precondition(StackFrames.tucked(tucked, into: CGRect(x: 920, y: 100, width: 480, height: 900), least: .zero) == CGRect(x: 1000, y: 100, width: 400, height: 900))
        // The bottom, and a corner.
        precondition(StackFrames.tucked(CGRect(x: 800, y: 100, width: 600, height: 940), into: room, least: .zero) == CGRect(x: 800, y: 100, width: 600, height: 750))
        precondition(StackFrames.tucked(CGRect(x: 780, y: 60, width: 620, height: 940), into: room, least: .zero) == CGRect(x: 900, y: 250, width: 500, height: 750))
        // Not below the smallest size it is known to have.
        precondition(StackFrames.tucked(CGRect(x: 790, y: 100, width: 610, height: 900), into: room, least: CGSize(width: 560, height: 0)) == CGRect(x: 840, y: 100, width: 560, height: 900))
        precondition(StackFrames.tucked(CGRect(x: 790, y: 100, width: 610, height: 900), into: room, least: CGSize(width: 700, height: 0)) == room)
    }

    static func checkScreenLock() {
        // Password required: saver starts, screen locks, saver stops (lock screen still up), unlock.
        var state = ScreenLockState()
        precondition(state.apply("com.apple.screensaver.didstart") == true)
        precondition(state.apply("com.apple.screenIsLocked") == nil && state.isLocked)
        precondition(state.apply("com.apple.screensaver.didstop") == nil && state.isLocked)
        precondition(state.apply("com.apple.screenIsUnlocked") == false && !state.isLocked)
        // No password: the saver alone.
        precondition(state.apply("com.apple.screensaver.didstart") == true)
        precondition(state.apply("com.apple.screensaver.didstop") == false)
        // The saver's "didstop" can go missing (the display slept meanwhile): the unlock clears it too.
        precondition(state.apply("com.apple.screensaver.didstart") == true)
        precondition(state.apply("com.apple.screenIsLocked") == nil)
        precondition(state.apply("com.apple.screenIsUnlocked") == false && !state.isLocked)
        // A missed unlock is corrected from the system's state; an accurate state is left alone.
        precondition(state.apply("com.apple.screensaver.didstart") == true)
        precondition(state.confirm(systemLocked: false, screenSaverRunning: true) == nil && state.isLocked)
        precondition(state.confirm(systemLocked: false, screenSaverRunning: false) == false && !state.isLocked)
        precondition(state.confirm(systemLocked: false, screenSaverRunning: false) == nil)
        // Lock from the menu or keyboard, without the saver; unrelated names change nothing.
        precondition(state.apply("com.apple.screenIsLocked") == true)
        precondition(state.apply("com.apple.something.else") == nil && state.isLocked)
        precondition(state.apply("com.apple.screenIsUnlocked") == false)
        precondition(state.apply("com.apple.screenIsUnlocked") == nil)
    }

    /// A divider dragged on the desktop, step by step: the window code has to be exactly where the app is after each, or the
    /// app doesn't take the next one, and the tabs stay behind while the windows go on.
    static func checkDraggedLayouts() {
        let own = WindowLayout(id: "own", name: "Mine", root: .split(id: "a", axis: .columns, fraction: 0.4, first: .zone("x"),
                                                                    second: .split(id: "b", axis: .rows, fraction: 0.5, first: .zone("y"), second: .zone("z"))))
        for layout in WindowLayout.presets + [own] where layout.zones.count > 1 {
            // Alone, beside a display with another layout or with the same one, and on a display that has none of its own.
            var uses: [[String: String]] = [["one": layout.id], ["one": layout.id, "two": layout.id], ["one": layout.id, "two": "top-bottom", "three": layout.id]]
            if layout.id == WorkspaceLibrary.unassignedID { uses += [[:], ["two": layout.id]] }
            for assignments in uses {
                var library = LayoutLibrary()
                library.update(own, select: false)
                let workspaces = WorkspaceLibrary(assignments: assignments)
                var settled = workspaces.layouts(in: library), adjusted: [String: WindowLayout] = [:]
                precondition(settled.layout(for: "one").id == layout.id)
                var taken = 0
                for step in 1...24 {
                    let all = layout.geometry(in: CGRect(x: 0, y: 0, width: 1600, height: 1000)).dividers
                    let fraction = 0.3 + 0.012 * Double(step % 17)
                    guard let (next, changed) = settled.resizing(display: "one", divider: all[step / 6 % all.count].id, fraction: fraction) else { continue }
                    // As the app takes it (`acceptLinkedLayout`).
                    precondition(workspaces.layouts(in: library, adjusted: adjusted) == settled)
                    adjusted["one"] = changed
                    settled = next
                    taken += 1
                    precondition(workspaces.layouts(in: library, adjusted: adjusted) == settled, "\(layout.name), \(assignments), step \(step)")
                }
                precondition(taken > 15)
                precondition(settled.layout(for: "two") == workspaces.layouts(in: library).layout(for: "two"))
            }
        }
    }

    static func checkDisplayLayouts() {
        checkDraggedLayouts()
        // The user's two displays: each keeps its own layout by UUID. With the external display unplugged,
        // the laptop still resolves to its own layout; the external display's assignment stays stored and
        // comes back with it. A display Multisway hasn't seen uses Equal Halves (no longer the selected layout).
        let laptop = "37D8832A-2D66-02CA-B9F7-8F30A301B230", external = "738AE299-1D5F-4E6D-A189-EC3BA1529632"
        let library = LayoutLibrary(selectedID: "wide-right")
        let workspaces = WorkspaceLibrary(assignments: [external: "wide-right", laptop: "wide-left"])
        let layouts = workspaces.layouts(in: library)
        precondition(layouts.layout(for: laptop).id == "wide-left")
        precondition(layouts.layout(for: external).id == "wide-right")
        precondition(layouts.layout(for: "unknown").id == WindowLayout.halves.id)
        // Only the laptop connected: its zones are its own layout's, and nothing of the other's.
        let usable = CGRect(x: 0, y: 39, width: 1800, height: 1073)
        let laptopLayout = layouts.layout(for: laptop)
        let frames = laptopLayout.zones.compactMap { laptopLayout.region(ZoneID(display: laptop, key: $0.id), in: usable)?.frame }
        precondition(frames.count == laptopLayout.zones.count && frames.allSatisfy { usable.contains($0) })
        // Wide Left / Narrow Right: two zones side by side, and only those.
        precondition(frames.count == 2 && frames[0].minX == 0 && frames[0].maxX == frames[1].minX && frames[1].maxX == 1800)
        // Reconnecting changes nothing stored: the same UUID resolves to the same layout.
        precondition(WorkspaceLibrary(assignments: workspaces.assignments).layouts(in: library).layout(for: external).id == "wide-right")
    }

    /// Which display the Layout menu and Settings start with.
    static func checkMenuDisplay() {
        let one = ["a"], two = ["a", "b"], three = ["a", "b", "c"]
        precondition(MenuDisplay.inUse(window: "a", pointer: "a", among: one) == "a")
        precondition(MenuDisplay.inUse(window: nil, pointer: nil, among: one) == "a")
        precondition(MenuDisplay.inUse(window: "a", pointer: "a", among: []) == nil)
        // The one with the window, or without a window the one with the pointer. One that is gone counts for neither.
        precondition(MenuDisplay.inUse(window: "b", pointer: "a", among: two) == "b")
        precondition(MenuDisplay.inUse(window: "c", pointer: "b", among: three) == "c")
        precondition(MenuDisplay.inUse(window: nil, pointer: "b", among: three) == "b")
        precondition(MenuDisplay.inUse(window: "gone", pointer: "b", among: three) == "b")
        precondition(MenuDisplay.inUse(window: "gone", pointer: nil, among: three) == "a")

        var menu = MenuDisplay()
        func opened(_ window: String?, at time: Double, among displays: [String] = three) -> String? {
            menu.open(window: window, pointer: "a", among: displays, at: time)
            return menu.id
        }
        // The one in use, each time the menu opens.
        precondition(opened("b", at: 0) == "b" && opened("c", at: 1) == "c" && opened(nil, at: 2) == "a")
        // One picked by hand stays as long as the menu opens again within a minute, also when the app in front answers late.
        menu.pick("b", at: 10)
        precondition(menu.id == "b" && opened(nil, at: 12) == "b" && opened("c", at: 12.4) == "b")
        precondition(opened("c", at: 70) == "b" && opened("c", at: 129) == "b")
        precondition(opened("c", at: 190) == "c" && opened("a", at: 191) == "a")
        // Unplugged: the one in use, also once it is back.
        menu.pick("b", at: 200)
        precondition(opened("c", at: 201, among: ["a", "c"]) == "c" && opened("a", at: 202) == "a")
    }

    /// The user's Mac on November 23: one 1800 × 1169 display, usable area y 39…1112, Narrow Left / Wide
    /// Right (left zone 603 wide), Tab bar style.
    static func checkStackReliability() {
        let usable = CGRect(x: 0, y: 39, width: 1800, height: 1073)
        let left = CGRect(x: 0, y: 39, width: 603, height: 1073)
        let right = CGRect(x: 603, y: 39, width: 1197, height: 1073)
        let rightTarget = StackFrames.windowFrame(zone: right, style: .tabBar, members: 3)
        precondition(rightTarget == CGRect(x: 603, y: 69, width: 1197, height: 1043))
        let edge = CGRect(x: 607, y: 69, width: 1193, height: 1072)      // 29 pt under the Dock
        let claude = CGRect(x: 607, y: 69, width: 1193, height: 1053)    // 10 pt under
        let finder = CGRect(x: 603, y: 69, width: 1197, height: 1043)
        let telegram = CGRect(x: 0, y: 69, width: 607, height: 1042)     // its minimum width
        let terminal = CGRect(x: 0, y: 69, width: 604, height: 1036)     // character grid
        let leftTarget = StackFrames.windowFrame(zone: left, style: .tabBar, members: 3)

        // Dock overlap. The old refit only touched windows `isPlaced` at the corner, so Edge and Claude, 4 pt
        // off it and past the Dock, were never fitted again. Now every window in its zone that is off its
        // frame or past the usable area is.
        precondition(!StackFrames.isPlaced(edge, zone: right) && !StackFrames.isPlaced(claude, zone: right))
        precondition(StackFrames.overflows(edge, usable: usable) && StackFrames.overflows(claude, usable: usable))
        precondition(StackFrames.shouldRefit(edge, goal: rightTarget, zone: right, usable: usable))
        precondition(StackFrames.shouldRefit(claude, goal: rightTarget, zone: right, usable: usable))
        precondition(!StackFrames.shouldRefit(finder, goal: rightTarget, zone: right, usable: usable))
        precondition(!StackFrames.shouldRefit(terminal, goal: leftTarget, zone: left, usable: usable))   // its own steps
        // Telegram is asked for the zone, and once its minimum is known, left at it.
        precondition(StackFrames.shouldRefit(telegram, goal: leftTarget, zone: left, usable: usable))
        let telegramGoal = CGRect(x: 0, y: 69, width: 607, height: 1043)
        precondition(!StackFrames.shouldRefit(telegram, goal: telegramGoal, zone: left, usable: usable))
        // A window elsewhere is not pulled back by a refit.
        precondition(!StackFrames.shouldRefit(CGRect(x: 100, y: 300, width: 640, height: 400), goal: rightTarget,
                                              zone: right, usable: usable))

        // In its zone: at least 70 % of it inside. Maximized over the display is elsewhere, in either zone (it
        // would otherwise be taken back as in its zone, and Maximize couldn't return it).
        let full = usable
        precondition(!StackFrames.isInZone(full, zone: left) && !StackFrames.isInZone(full, zone: right))
        var maximized = WindowStacks()
        let m = WindowID()
        maximized.place(m, in: ZoneID(display: "d", key: "left"), frame: telegram)
        precondition(maximized.reconcile(m, observedFrame: full, zoneFrame: left, movedByUser: false) == .outOfRotation)
        precondition(maximized.member(m)?.frame == telegram && maximized.member(m)?.isResized == true)
        for frame in [edge, claude, finder] { precondition(StackFrames.isInZone(frame, zone: right)) }
        for frame in [telegram, terminal] { precondition(StackFrames.isInZone(frame, zone: left)) }
        precondition(!StackFrames.isInZone(edge, zone: left) && !StackFrames.isInZone(telegram, zone: right))
        precondition(StackFrames.isInZone(CGRect(x: 650, y: 200, width: 900, height: 700), zone: right))
        precondition(!StackFrames.isInZone(CGRect(x: 0, y: 200, width: 900, height: 700), zone: right))

        // Divider grips: a stack counted only when a member `approximates` its frame, which Telegram (4 pt too
        // wide) and Edge or Claude (4 pt off the corner) never did. In its zone is enough now.
        precondition(!telegram.approximates(leftTarget) && !edge.approximates(rightTarget))
        precondition(StackFrames.isInZone(telegram, zone: left) && StackFrames.isInZone(edge, zone: right))

        // Membership. A window that settled a few points off, or at a size of its own, in its zone stays a
        // member at that frame; it used to be removed (same size, moved) and the stack fell apart.
        var stacks = WindowStacks()
        let zone = ZoneID(display: "d", key: "right")
        let a = WindowID(), b = WindowID()
        stacks.place(a, in: zone, frame: finder)
        stacks.place(b, in: zone, frame: finder)
        var old = stacks
        old.reconcile(a, observedFrame: finder.offsetBy(dx: 4, dy: 0))
        precondition(old.zone(of: a) == nil)                                   // before: gone
        precondition(stacks.reconcile(a, observedFrame: finder.offsetBy(dx: 4, dy: 0), zoneFrame: right,
                                      movedByUser: false) == .keptInZone)
        precondition(stacks.zone(of: a) == zone && stacks.member(a)?.frame == finder.offsetBy(dx: 4, dy: 0))
        precondition(stacks.member(a)?.isResized == false)
        // A late or refused resize in the zone: kept, in rotation.
        precondition(stacks.reconcile(b, observedFrame: edge, zoneFrame: right, movedByUser: false) == .keptInZone)
        precondition(stacks.candidate(in: zone, from: a, direction: .next, skipping: []) == b)
        // An app that reverts its window to where it was before the snap: out of rotation, still a member.
        let away = CGRect(x: 200, y: 300, width: 640, height: 452)
        precondition(stacks.reconcile(b, observedFrame: away, zoneFrame: right, movedByUser: false) == .outOfRotation)
        precondition(stacks.zone(of: b) == zone && stacks.member(b)?.isResized == true)
        precondition(stacks.reconcile(b, observedFrame: away.offsetBy(dx: 0, dy: 0), zoneFrame: right,
                                      movedByUser: false) == .outOfRotation)
        // Not even a move at the same size takes it out when nobody dragged it.
        precondition(stacks.reconcile(a, observedFrame: CGRect(x: 100, y: 500, width: 1197, height: 1043),
                                      zoneFrame: right, movedByUser: false) == .outOfRotation)
        precondition(stacks.zone(of: a) == zone)
        // Back in place: in rotation again.
        precondition(stacks.reconcile(a, observedFrame: finder.offsetBy(dx: 4, dy: 0), zoneFrame: right,
                                      movedByUser: false) == .inPlace)
        precondition(stacks.member(a)?.isResized == false)
        // The user dragged it out: it leaves.
        precondition(stacks.reconcile(a, observedFrame: CGRect(x: 100, y: 500, width: 1197, height: 1043),
                                      zoneFrame: right, movedByUser: true) == .removed)
        precondition(stacks.zone(of: a) == nil)

        // Saved stacks: the user's `savedStacks` listed Finder #11838 in both zones (a Downloads tab in
        // the left stack, Recents in the right one). Finder tabs share one frame, and a member's number was
        // read by process and frame, so the hidden tab took the visible tab's number.
        func saved(_ title: String, _ number: UInt32?, _ frame: CGRect) -> SavedStackWindow {
            SavedStackWindow(bundleID: "com.apple.finder", pid: 699, windowNumber: number, title: title,
                             frame: frame, restoreSize: frame.size)
        }
        let downloads = saved("Downloads", 11838, CGRect(x: 0, y: 69, width: 603, height: 1043))
        let recents = saved("Recents", 11838, CGRect(x: 607, y: 69, width: 1193, height: 1043))
        let openRecents = OpenWindow(bundleID: "com.apple.finder", pid: 699, windowNumber: 11838, title: "Recents", frame: finder)
        let openDownloads = OpenWindow(bundleID: "com.apple.finder", pid: 699, windowNumber: nil, title: "Downloads", frame: finder)
        // Before: the first listed (the left stack) took #11838, and restoring moved the Finder window left.
        precondition(StackMemory.score(downloads, openRecents) != nil)
        // Now the one that agrees with the window wins even with the number, and repair clears the number.
        precondition(StackMemory.score(recents, openRecents)! > StackMemory.score(downloads, openRecents)!)
        precondition(StackMemory.match([downloads, recents], to: [openRecents])[1] == 0)
        let file = SavedStacks(stacks: [
            SavedStack(display: "d", keys: ["left"], windows: [downloads], selected: 0),
            SavedStack(display: "d", keys: ["right"], windows: [recents, saved("Edge", 10178, edge)], selected: 0)])
        let (repaired, report) = StackMemory.repair(file, usable: ["d": usable])
        precondition(report.ambiguousNumbers == 2 && report.clampedFrames == 1)
        precondition(repaired.stacks[0].windows[0].windowNumber == nil && repaired.stacks[1].windows[0].windowNumber == nil)
        precondition(repaired.stacks[1].windows[1].windowNumber == 10178)
        precondition(repaired.stacks[1].windows[1].frame == CGRect(x: 607, y: 69, width: 1193, height: 1043))
        let flat = repaired.stacks.flatMap(\.windows)
        let pairs = StackMemory.match(flat, to: [openRecents, openDownloads])
        precondition(pairs[0] == 1 && pairs[1] == 0)
        // The Downloads tab sits in the right zone now: the left stack must not take it from there.
        precondition(StackMemory.belongsElsewhere(openDownloads.frame, savedZone: left, others: [right]))
        precondition(!StackMemory.belongsElsewhere(openRecents.frame, savedZone: right, others: [left]))
        // On the user's Mac the right zone starts at 607 and Finder sat at 603: 4 pt off its corner, still there.
        let right607 = CGRect(x: 607, y: 39, width: 1193, height: 1072), left607 = CGRect(x: 0, y: 39, width: 607, height: 1072)
        precondition(!StackFrames.isPlaced(finder, zone: right607))
        precondition(StackMemory.belongsElsewhere(finder, savedZone: left607, others: [right607]))
        precondition(!StackMemory.belongsElsewhere(CGRect(x: 100, y: 300, width: 640, height: 400), savedZone: left,
                                                   others: [right]))
        // Saving: a number goes only to the one member it can belong to.
        precondition(StackMemory.uniqueNumbers([[11838], [11838], [10295], [], [1, 2]]) == [nil, nil, 10295, nil, nil])
        precondition(StackMemory.clamp(CGRect(x: -20, y: 10, width: 400, height: 2000), to: usable)
                     == CGRect(x: 0, y: 39, width: 400, height: 1073))
    }

    /// Stacked windows under the Dock (Part 36), with this Mac's geometry: usable area 0,39 1800x1073 with
    /// the Dock shown, 0,39 1800x1130 with it hidden; left zone 607 wide.
    static func checkTouchPill() {
        // Sizes: collapsed is the same by mouse and by touch; open by touch, rows are 44 pt, each app 176 pt,
        // the hide and style buttons 36 pt. The mouse's sizes don't change.
        let mouse = TouchPill.metrics(scale: 1, expansion: 1, touch: 0)
        precondition(mouse == TouchPill.Metrics(row: 34, tab: 130, control: 24))
        precondition(TouchPill.metrics(scale: 1, expansion: 0, touch: 0) == TouchPill.Metrics(row: 30, tab: 30, control: 0))
        precondition(TouchPill.metrics(scale: 1, expansion: 0, touch: 1) == TouchPill.metrics(scale: 1, expansion: 0, touch: 0))
        let finger = TouchPill.metrics(scale: 1, expansion: 1, touch: 1)
        precondition(finger.row == TouchPill.rowHeight && finger.row == 44)
        precondition(finger.tab == TouchPill.tabWidth && finger.control == TouchPill.target && finger.control >= 36)
        // Between the two, and growing all the way: no jump when touch fades in or out.
        let half = TouchPill.metrics(scale: 1, expansion: 1, touch: 0.5)
        precondition(half.row == 39 && half.tab == 153 && half.control == 30)
        var last: CGFloat = 0
        for step in 0...10 {
            let row = TouchPill.metrics(scale: 1, expansion: CGFloat(step) / 10, touch: 1).row
            precondition(row >= last)
            last = row
        }
        // A large pill size keeps its own, larger, expanded size by touch too.
        let large = TouchPill.metrics(scale: 1.5, expansion: 1, touch: 1)
        precondition(large.row == 51 && large.tab == 195 && large.control == 36)
        precondition(TouchPill.target >= 36 && TouchPill.rowHeight >= 44)

        // The tabs have the same room before and after them at every size (on an open pill the two buttons follow) and,
        // docked, on both sides. (A docked pill's tabs started at its left edge, with an empty strip on the right.)
        for scale in [0.6, 0.8, 0.9, 1, 1.35] as [CGFloat] {
            for (expansion, touch) in [(0, 0), (0.25, 0), (0.5, 0), (0.75, 0), (1, 0), (0.5, 1), (1, 1)] as [(CGFloat, CGFloat)] {
                let metrics = TouchPill.metrics(scale: scale, expansion: expansion, touch: touch)
                for vertical in [false, true] {
                    let ends = metrics.controls(vertical: vertical) + 8 * scale
                    let size = vertical ? CGSize(width: metrics.tab + 8 * scale, height: 3 * metrics.row + ends)
                        : CGSize(width: 3 * metrics.tab + ends, height: metrics.row)
                    let tabs = TouchPill.tabs(in: size, vertical: vertical, count: 3, metrics: metrics, scale: scale)
                    let along = vertical ? size.height : size.width, across = vertical ? size.width : size.height
                    precondition(abs(2 * tabs.side + tabs.across - across) < 0.001)
                    precondition(abs(2 * tabs.start + 3 * tabs.step + metrics.controls(vertical: vertical) - along) < 0.001)
                    precondition(abs(tabs.across - (vertical ? metrics.tab : metrics.row)) < 0.001)
                    // The style button and the one that hides the pill lie side by side after the last tab, at the end, or in
                    // the middle of a row of their own. They never lie on a tab, on each other or outside the pill.
                    let buttons = TouchPill.buttons(in: size, vertical: vertical, count: 3, metrics: metrics, scale: scale)
                    precondition(buttons.style.size == buttons.hide.size && abs(buttons.hide.minX - buttons.style.maxX) < 0.001)
                    precondition(CGRect(origin: .zero, size: size).insetBy(dx: -0.001, dy: -0.001).contains(buttons.style.union(buttons.hide)))
                    let end = 2 * tabs.start + 3 * tabs.step
                    precondition((vertical ? buttons.style.minY : buttons.style.minX) >= end - 0.001)
                    precondition(vertical ? buttons.style.minY == buttons.hide.minY && abs(buttons.hide.minX - size.width / 2) < 0.001
                        : abs(buttons.hide.maxX - size.width) < 0.001 && buttons.hide.height == size.height)
                    // By touch each is a finger's size on the open pill.
                    precondition(touch < 1 || expansion < 1 || min(buttons.hide.width, buttons.hide.height) >= TouchPill.target)
                }
            }
        }
        // Too many for the zone: narrower tabs, still between the same ends.
        let crowded = TouchPill.tabs(in: CGSize(width: 208, height: 30), vertical: false, count: 10,
                                     metrics: TouchPill.metrics(scale: 1, expansion: 0, touch: 0), scale: 1)
        precondition(crowded == TouchPill.Tabs(start: 4, step: 20, side: 0, across: 30))

        // An app's × by touch: only where the app keeps as wide a target beside it. (With 8 apps in a 504 pt zone, or 5 in
        // 341 pt, it lay over the icon, and a tap on the icon closed the window.)
        precondition(TouchPill.closeTarget(in: CGSize(width: 176, height: 44), scale: 1) == 36)
        precondition(TouchPill.closeTarget(in: CGSize(width: 82.4, height: 44), scale: 1) == 36)
        for cell in [34.3, 49.8, 51.5, 68.2, 73.9] as [CGFloat] {
            precondition(TouchPill.closeTarget(in: CGSize(width: cell, height: 44), scale: 1) == nil)
        }
        for scale in [0.8, 0.9, 1, 1.35] as [CGFloat] {
            for width in stride(from: 30 as CGFloat, through: 180, by: 0.5) {
                guard let target = TouchPill.closeTarget(in: CGSize(width: width, height: 44), scale: scale) else { continue }
                let left = width - 2 * scale - target
                precondition(target == TouchPill.target && left >= TouchPill.target && left >= 25 * scale) // the icon ends at 25
            }
        }
        // On a docked pill's low rows it is no higher than its row. (It reached into the next one and closed that app's window.)
        precondition(TouchPill.closeTarget(in: CGSize(width: 176, height: 27.5), scale: 1) == 27.5)
        // A double tap on the closed pill, or on a tab: the × that has just appeared under the finger takes no tap yet.
        var twice = TouchPill.State()
        precondition(twice.takesClose(at: 5))
        twice.open(at: 10)
        precondition(!twice.takesClose(at: 10.12) && !twice.takesClose(at: 10.45) && twice.takesClose(at: 10.6))
        twice.close()
        precondition(twice.takesClose(at: 10.3))

        // Opened at 10: it shrinks after 4 s with no touch; each touch starts that over.
        var state = TouchPill.State()
        precondition(state.deadline == nil && !state.shouldClose(at: 100))
        state.open(at: 10)
        precondition(state.isOpen && state.deadline == 14)
        precondition(!state.shouldClose(at: 13.9) && state.shouldClose(at: 14))
        state.touched(at: 12)
        precondition(state.deadline == 16)
        // The tap that opened it reaches an app's button too: not a choice. A later tap is.
        precondition(state.isOpeningTap(at: 10.2) && !state.isOpeningTap(at: 10.5))
        // A finger down (drag or long press): it doesn't shrink; lifted, the 4 s start again.
        state.pressBegan(at: 13)
        precondition(state.deadline == nil && !state.shouldClose(at: 30))
        state.pressEnded(at: 30)
        precondition(state.deadline == 34)
        // A tap on an app: it shrinks 1 s later.
        state.chose(at: 31)
        precondition(state.deadline == 32 && state.shouldClose(at: 32) && !state.shouldClose(at: 31.9))
        // The mouse moved (or a timer shrank it): closed, nothing pending; touches while closed do nothing.
        state.close()
        precondition(!state.isOpen && state.deadline == nil)
        state.touched(at: 40)
        state.chose(at: 40)
        state.pressBegan(at: 40)
        precondition(state == TouchPill.State() || (!state.isOpen && state.deadline == nil))
        precondition(!state.isOpeningTap(at: 40))

        // A tap somewhere else brings another app forward, or another window of one: the open pill shrinks.
        var focus = TouchPill.State()
        precondition(!focus.closes(forFocusOf: 7, at: 0))
        focus.open(at: 100)
        precondition(focus.closes(forFocusOf: 7, at: 101))
        // Its own choices don't: chained taps half a second apart, each switching apps, each app confirming
        // up to 0.65 s later and the cover passes after that.
        focus.chose(at: 101)
        focus.acted(on: [7], at: 101)
        precondition(!focus.closes(forFocusOf: 7, at: 101.65))
        focus.chose(at: 101.5)
        focus.acted(on: [8], at: 101.5)
        precondition(!focus.closes(forFocusOf: 7, at: 101.9) && !focus.closes(forFocusOf: 8, at: 102.1))
        precondition(focus.ownAction(8, at: 102.1).map { abs($0 - 0.6) < 1e-9 } == true)
        // Meanwhile a third app is still a tap elsewhere; so is the chosen app once its action is old.
        precondition(focus.closes(forFocusOf: 9, at: 101.9))
        precondition(focus.closes(forFocusOf: 7, at: 103.1) && focus.ownAction(7, at: 103.1) == nil)
        // A finger down (a drag, or the menu open): nothing closes it meanwhile.
        focus.pressBegan(at: 104)
        precondition(!focus.closes(forFocusOf: 9, at: 104.5))
        focus.pressEnded(at: 105)
        precondition(focus.closes(forFocusOf: 9, at: 105.1))
        // A drop moves a window of app 9 to another zone and focuses it: its own.
        focus.acted(on: [9], at: 105.2)
        precondition(!focus.closes(forFocusOf: 9, at: 105.9))
        // Shrunk and opened again by a tap: what it just did is still its own.
        focus.close()
        precondition(!focus.isOpen && !focus.closes(forFocusOf: 9, at: 106) && focus.ownAction(9, at: 106) != nil)
        focus.open(at: 106)
        precondition(!focus.closes(forFocusOf: 9, at: 106.5) && focus.closes(forFocusOf: 9, at: 107.3))
        // Old actions are forgotten.
        focus.acted(on: [10], at: 200)
        precondition(focus.own.keys.sorted() == [10])

        // One menu per hold: the long press and macOS's right-click for the same finger ask within moments,
        // before the menu shows; a request while it is open, or queued until just after it closes, is that hold.
        var gate = TouchPill.MenuGate()
        precondition(gate.request(at: 10))
        precondition(!gate.request(at: 10.1))
        gate.opened()
        precondition(gate.isOpen && !gate.request(at: 12))
        gate.closed(at: 13)
        precondition(!gate.request(at: 13.2))
        precondition(gate.request(at: 13.7))
        precondition(!gate.request(at: 14))
        precondition(gate.request(at: 14.4))
    }

    /// Whether something becomes so. It only takes the whole time when it doesn't.
    private static func soon(_ isSo: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(30)
        while !isSo() {
            if Date() > end { return false }
            usleep(500)
        }
        return true
    }

    /// What waits for an app: the newest of each window, those in front first, and nothing any more once someone else has the window.
    ///
    /// It runs on several threads, and a busy machine can hold up any of them for as long as it likes. So what has to come is waited for
    /// (`next`, `soon`). A fixed time is only there to give something the chance to come that mustn't.
    static func checkAppWork() {
        struct Window: AppWindow {
            let pid: pid_t, number: Int
        }
        final class Notes: @unchecked Sendable {
            private let lock = NSLock()
            private var all: [String] = []
            func add(_ note: String) { lock.withLock { all.append(note) } }
            /// What has been noted since the last time.
            func now() -> [String] { lock.withLock { defer { all.removeAll() }; return all } }
            /// The same, once there is so much of it.
            func next(_ count: Int) -> [String] {
                _ = CoreChecks.soon { self.lock.withLock { self.all.count } >= count }
                return now()
            }
        }
        let notes = Notes(), free = DispatchSemaphore(value: 0), awake = DispatchSemaphore(value: 0), askedInVain = DispatchSemaphore(value: 0)
        let quits = DispatchSemaphore(value: 0)
        // The first app answers when it is free, the third is too busy, the fourth has no such window, the fifth sleeps for a while, and the
        // sixth quits before it answers.
        let work = AppWork<Window> { window in
            switch window.pid {
            case 1: free.wait(); return .frame(.zero)
            case 3: notes.add("asked"); return window.number < 2 ? .frame(.zero) : .none
            case 4: return .gone
            case 5:
                if awake.wait(timeout: .now() + 0.005) == .success { return .frame(.zero) }
                askedInVain.signal()
                return .none
            case 6: quits.wait(); return .frame(.zero)
            default: return .frame(CGRect(x: 1, y: 2, width: 3, height: 4))
            }
        }
        func want(_ window: Window, _ name: String, behind: Bool = false) {
            work.want(of: window, behind: behind) { _, _, _ in notes.add(name); return true }
        }
        let front = Window(pid: 1, number: 1), neighbour = Window(pid: 1, number: 2), behind = Window(pid: 1, number: 3)
        let elsewhere = Window(pid: 2, number: 1)

        // While an app is busy only the newest of each window is kept, and other apps go on.
        want(front, "front 1")
        want(behind, "behind 1", behind: true)
        for step in 2...9 { want(front, "front \(step)"); want(behind, "behind \(step)", behind: true) }
        want(neighbour, "neighbour")
        work.want(of: elsewhere) { frame, _, _ in notes.add("elsewhere at \(Int(frame.minX))"); return true }
        precondition(notes.next(1) == ["elsewhere at 1"] && work.has(front) && soon { !work.has(elsewhere) })
        for _ in 0..<3 { free.signal() }
        precondition(notes.next(3) == ["front 9", "neighbour", "behind 9"] && !work.has(front) && soon { !work.has(behind) })

        // A window in front that wants one size after the other leaves the others their turn: each in front, then one behind.
        @Sendable func again(_ left: Int) {
            work.want(of: front) { _, _, isWanted in
                notes.add("front")
                if left > 1 { again(left - 1) }
                // The next one doesn't break off what is under way.
                precondition(isWanted())
                return true
            }
        }
        again(4)
        want(neighbour, "neighbour")
        want(behind, "behind", behind: true)
        want(Window(pid: 1, number: 4), "last", behind: true)
        for _ in 0..<7 { free.signal() }
        precondition(notes.next(7) == ["front", "neighbour", "behind", "front", "last", "front", "front"])

        // Whoever takes a window over waits for what is under way, and nothing comes after that.
        let begun = DispatchSemaphore(value: 0), goOn = DispatchSemaphore(value: 0)
        work.want(of: elsewhere) { _, _, isWanted in
            notes.add("moved")
            begun.signal()
            goOn.wait()
            if isWanted() { notes.add("resized") }
            notes.add("over")
            return true
        }
        begun.wait()
        work.drop(elsewhere)
        precondition(!work.has(elsewhere) && notes.next(1) == ["moved"])
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { goOn.signal() }
        work.stop(elsewhere)
        precondition(notes.now() == ["over"])
        // What is dropped before it has begun never begins. If it did, it would come before the one behind.
        want(front, "front")
        want(neighbour, "neighbour")
        work.drop(neighbour)
        work.drop(front)
        want(behind, "behind", behind: true)
        for _ in 0..<3 { free.signal() }
        precondition(notes.next(1) == ["behind"])

        // An app that doesn't answer is asked again, as long as something is wanted. For a window that is gone nothing is.
        let slow = Window(pid: 3, number: 2), gone = Window(pid: 4, number: 1)
        want(slow, "slow")
        want(gone, "gone")
        let asked = notes.next(3)
        precondition(asked.count >= 3 && asked.allSatisfy { $0 == "asked" } && work.has(slow) && soon { !work.has(gone) })
        work.stop(slow)
        _ = notes.now()
        // The stopped one is gone: the app is asked once for the window beside it, and that one has its turn. Otherwise it would be asked
        // for the stopped one in between.
        want(Window(pid: 3, number: 1), "its neighbour")
        precondition(notes.next(2) == ["asked", "its neighbour"])
        // Nothing waits any more for an app that has quit.
        let last = [Window(pid: 6, number: 1), Window(pid: 6, number: 2)]
        for window in last { want(window, "too late") }
        work.forget(6)
        for _ in 0..<3 { quits.signal() }
        usleep(20_000)
        precondition(notes.now().isEmpty && !last.contains(where: work.has))

        // A window that isn't there yet is looked at again until it is. Its app has nothing to do for it meanwhile.
        let late = Window(pid: 2, number: 2)
        final class Looks: @unchecked Sendable { var left = 3 }
        let looks = Looks()
        work.want(of: late) { _, _, _ in
            notes.add("look")
            looks.left -= 1
            return looks.left == 0
        }
        precondition(soon { !work.has(late) } && notes.now() == ["look", "look", "look"])
        // Not once something else is wanted of it, or someone else has it.
        for isTaken in [false, true] {
            work.want(of: late) { _, _, _ in
                notes.add("look")
                // Its app's next turn, so right after this look.
                work.want(of: elsewhere) { _, _, _ in
                    notes.add(work.has(late) && !work.isAtWork(on: late) ? "free" : "busy")
                    return true
                }
                return false
            }
            precondition(Array(notes.next(2).prefix(2)) == ["look", "free"])
            if isTaken {
                work.stop(late)
                _ = notes.now()
            } else {
                // One more look may have been under way.
                want(late, "something else")
                precondition(soon { !work.has(late) } && notes.now().contains("something else"))
            }
            usleep(80_000)
            precondition(soon { !work.has(elsewhere) } && !notes.now().contains("look") && !work.has(late))
        }

        // A size read when an app wakes up says nothing about the time before. The next one does.
        for name in ["woke up", "awake"] {
            if name == "awake" { awake.signal() }
            work.want(of: Window(pid: 5, number: 1)) { _, wasSilent, _ in notes.add("\(name) \(wasSilent)"); return true }
            if name == "woke up" { askedInVain.wait(); awake.signal() }
            precondition(notes.next(1) == ["\(name) \(name == "woke up")"])
        }
    }

    static func checkDragSizeWatch() {
        // Edge in the user's log: asked for less on every step, it answers after about half a second. Never a minimum.
        var edge = DragSizeWatch(size: CGSize(width: 1113, height: 1043), at: 0)
        var t = 0.0, width: CGFloat = 1113
        for step in 1...40 {
            t += 0.03
            if step % 15 == 0 { width -= 20 }            // a late answer lands now and then
            precondition(edge.observe(CGSize(width: width, height: 1043), asked: CGSize(width: width - 30, height: 1043), at: t) == nil)
        }
        // A window at its minimum (560): asked for less, it never changes. After 1.2 s, that is its minimum.
        var minimum = DragSizeWatch(size: CGSize(width: 560, height: 1043), at: 0)
        var found: CGSize?
        t = 0
        while found == nil, t < 3 {
            t += 0.03
            found = minimum.observe(CGSize(width: 560, height: 1043), asked: CGSize(width: 540, height: 1043), at: t)
        }
        precondition(found == CGSize(width: 560, height: 0) && t >= 1.2 && t < 1.3)
        // Asked for more (the zone grows) or for the same size: never a minimum, however long it stays.
        var growing = DragSizeWatch(size: CGSize(width: 900, height: 1043), at: 0)
        for i in 1...80 { precondition(growing.observe(CGSize(width: 900, height: 1043), asked: CGSize(width: 950, height: 1043), at: Double(i) * 0.03) == nil) }
        // Terminal's rows: asked a few points less than its row, it stays; that isn't asking for less (within 2 pt).
        var rows = DragSizeWatch(size: CGSize(width: 700, height: 1039), at: 0)
        for i in 1...80 { precondition(rows.observe(CGSize(width: 700, height: 1039), asked: CGSize(width: 700, height: 1040), at: Double(i) * 0.03) == nil) }
        // The pointer rests (no step for over a second): the last ask stands, so a window that keeps its size keeps
        // its clock. Asked for less at 0.8 and still unchanged 1.2 s later: at its minimum, whether the next look
        // is a step or the look when the drag ends.
        let at560 = CGSize(width: 560, height: 1043), ask540 = CGSize(width: 540, height: 1043)
        var paused = DragSizeWatch(size: at560, at: 0)
        precondition(paused.observe(at560, asked: ask540, at: 0.8) == nil)
        precondition(abs(paused.decision(at: 0.8)! - 2.0) < 1e-9)
        precondition(paused.observe(at560, asked: ask540, at: 1.95) == nil)
        precondition(paused.observe(at560, asked: ask540, at: 2.05) == CGSize(width: 560, height: 0))
        // One that took a size while the pointer rested (a slow window catching up) starts over from that look.
        var caught = DragSizeWatch(size: CGSize(width: 900, height: 1043), at: 0)
        precondition(caught.observe(CGSize(width: 900, height: 1043), asked: CGSize(width: 800, height: 1043), at: 0.8) == nil)
        precondition(caught.observe(CGSize(width: 850, height: 1043), asked: CGSize(width: 800, height: 1043), at: 2.0) == nil)
        precondition(abs(caught.decision(at: 2.0)! - 3.2) < 1e-9)
        precondition(caught.observe(CGSize(width: 850, height: 1043), asked: CGSize(width: 800, height: 1043), at: 3.15) == nil)
        precondition(caught.observe(CGSize(width: 850, height: 1043), asked: CGSize(width: 800, height: 1043), at: 3.25) == CGSize(width: 850, height: 0))
        // A pause longer than `rest` (it may span two drags) starts over; the looks after a drag keep the clock.
        var long = DragSizeWatch(size: at560, at: 0)
        precondition(long.observe(at560, asked: ask540, at: 0.8) == nil)
        var released = long
        precondition(long.observe(at560, asked: ask540, at: 5.0) == nil)
        precondition(abs(long.decision(at: 5.0)! - 6.2) < 1e-9)
        precondition(released.observe(at560, asked: ask540, at: 5.0, rest: .infinity) == CGSize(width: 560, height: 0))
        // A window rounding to its own rows (1043 asked, 1048 taken) is never at a minimum, and no decision is
        // coming, however long it stays; 17 pt over is.
        var rounds = DragSizeWatch(size: CGSize(width: 900, height: 1048), at: 0)
        for i in 1...100 { precondition(rounds.observe(CGSize(width: 900, height: 1048), asked: CGSize(width: 900, height: 1043), at: Double(i) * 0.03) == nil) }
        precondition(rounds.decision(at: 3) == nil)
        precondition(rounds.observe(CGSize(width: 900, height: 1048), asked: CGSize(width: 900, height: 1043), at: 6, rest: .infinity) == nil)
        var over = DragSizeWatch(size: CGSize(width: 900, height: 1060), at: 0)
        _ = over.observe(CGSize(width: 900, height: 1060), asked: CGSize(width: 900, height: 1043), at: 0.1)
        precondition(over.observe(CGSize(width: 900, height: 1060), asked: CGSize(width: 900, height: 1043), at: 1.35) == CGSize(width: 0, height: 1060))
        // Asked for its own size or more: no decision is coming.
        var level = DragSizeWatch(size: at560, at: 0)
        _ = level.observe(at560, asked: CGSize(width: 600, height: 1043), at: 0.1)
        precondition(level.decision(at: 0.1) == nil)

        // An app that applies each width asked `late` s after it was asked, in turn, never below `minimum`; with
        // `newest`, each ask's timer applies the newest width asked by then instead (the test fixture's
        // FIXTURE_LATE: half a second still, then it follows). A drag step every 0.03 s asks `widths` (nil: no
        // step, the pointer rests). Returns when a minimum was found and when the window first sat at its minimum.
        func drag(_ widths: [CGFloat?], late: Double, minimum: CGFloat, watch: inout DragSizeWatch,
                  start: Double = 0, newest: Bool = false) -> (found: (time: Double, size: CGSize)?, stuck: Double?) {
            var asks: [(time: Double, width: CGFloat)] = []
            var pending: CGFloat?
            var stuck: Double?
            var current = watch.size.width
            for (step, width) in widths.enumerated() {
                let time = start + Double(step + 1) * 0.03
                if newest {
                    if let pendingWidth = pending, asks.contains(where: { $0.time <= time - late - 0.001 && $0.time > time - late - 0.031 }) {
                        current = max(pendingWidth, minimum)
                        pending = nil
                    }
                } else {
                    current = max(asks.last { $0.time <= time - late - 0.001 }?.width ?? current, minimum)
                }
                if current == minimum, stuck == nil { stuck = time }
                guard let width else { continue }
                if let found = watch.observe(CGSize(width: current, height: 1043), asked: CGSize(width: width, height: 1043), at: time) {
                    return ((time, found), stuck)
                }
                asks.append((time, width))
                pending = width
            }
            return (nil, stuck)
        }
        // Claude in the user's log: it answers within a step, then stays at 600 while the line goes on. Its
        // answers were timed on the way down, so 0.3 s at 600 is enough.
        var quick = DragSizeWatch(size: CGSize(width: 900, height: 1043), at: 0)
        let down = (1...80).map { CGFloat(900 - 10 * $0) }
        let fast = drag(down, late: 0, minimum: 600, watch: &quick)
        precondition(fast.found?.size == CGSize(width: 600, height: 0))
        precondition(fast.found!.time - fast.stuck! >= 0.3 && fast.found!.time - fast.stuck! < 0.4)
        precondition(quick.wait(at: fast.found!.time) == DragSizeWatch.quickest)
        // The next drag (after a restart) knows it: a window already at its minimum is found as quickly.
        quick.restart(size: CGSize(width: 600, height: 1043), at: 10)
        let again = drag(Array(repeating: 560, count: 20), late: 0, minimum: 600, watch: &quick, start: 10)
        precondition(again.found != nil && again.found!.time - 10 <= 0.4)
        // Edge: in turn, about half a second late. Timed at that, it gets the full 1.2 s; never sooner, never
        // before it is at its minimum.
        var slow = DragSizeWatch(size: CGSize(width: 1100, height: 1043), at: 0)
        let longDown = (1...200).map { CGFloat(1100 - 5 * $0) }
        let edgeRun = drag(longDown, late: 0.45, minimum: 600, watch: &slow)
        precondition(edgeRun.found?.size == CGSize(width: 600, height: 0))
        precondition(edgeRun.found!.time - edgeRun.stuck! >= 1.2)
        precondition(slow.wait(at: edgeRun.found!.time) == DragSizeWatch.confirm)
        // Edge again, back and forth, a rest of 0.6 s, then on: always behind, never at a minimum (300 is never
        // reached). A reversal times some answers short; the slowest is what counts.
        var wiggle = DragSizeWatch(size: CGSize(width: 1100, height: 1043), at: 0)
        var widths: [CGFloat?] = []
        var w: CGFloat = 1100
        for _ in 0..<30 { w -= 5; widths.append(w) }
        for _ in 0..<15 { w += 5; widths.append(w) }
        for _ in 0..<10 { w -= 5; widths.append(w) }
        widths += Array(repeating: nil, count: 20)
        for _ in 0..<60 { w -= 5; widths.append(w) }
        precondition(drag(widths, late: 0.45, minimum: 300, watch: &wiggle).found == nil)
        // An app that waits half a second, then takes the newest size asked and follows: its answers in the middle
        // of a drag land within a step, but the wait at the start of each push is timed. Pushed, rested, pushed
        // again: never at a minimum. (Timed from the newest ask of each size, it read as answering at once, and the
        // second push's wait was taken for a minimum at 1044 in a live run.)
        for rest in [0, 10, 20] {
            var jumps = DragSizeWatch(size: CGSize(width: 1100, height: 1043), at: 0)
            var pushes: [CGFloat?] = []
            var jw: CGFloat = 1100
            for _ in 0..<70 { jw -= 3; pushes.append(jw) }
            pushes += Array(repeating: nil, count: rest)
            for _ in 0..<70 { jw -= 3; pushes.append(jw) }
            precondition(drag(pushes, late: 0.45, minimum: 300, watch: &jumps, newest: true).found == nil)
            precondition(jumps.wait(at: 10) == DragSizeWatch.confirm)
        }
        // Both kinds of slow window, pushed, rested 1.5 s (longer than a pause between steps), pushed again: they
        // catch up while the pointer rests, so never at a minimum (300 is never reached).
        for newest in [false, true] {
            var rested = DragSizeWatch(size: CGSize(width: 1100, height: 1043), at: 0)
            var pushes: [CGFloat?] = []
            var rw: CGFloat = 1100
            for _ in 0..<70 { rw -= 3; pushes.append(rw) }
            pushes += Array(repeating: nil, count: 50)
            for _ in 0..<70 { rw -= 3; pushes.append(rw) }
            precondition(drag(pushes, late: 0.45, minimum: 300, watch: &rested, newest: newest).found == nil)
        }
        // A window not timed yet, pushed past its 600 minimum, then the pointer rests 1.5 s: the next look (a step,
        // or the look when the drag ends) finds it at once, not 1.2 s later.
        var restsAtMinimum = DragSizeWatch(size: CGSize(width: 640, height: 1043), at: 0)
        var stuckRun: [CGFloat?] = (1...10).map { CGFloat(640 - 5 * $0) }
        stuckRun += Array(repeating: nil, count: 50)
        stuckRun.append(560)
        let rest = drag(stuckRun, late: 0, minimum: 600, watch: &restsAtMinimum)
        precondition(rest.found?.size == CGSize(width: 600, height: 0) && abs(rest.found!.time - 61 * 0.03) < 0.001)
        // A quick flick: the same window, timed as quick, passes its minimum for 0.1 s, then the drag ends. The
        // look when it ends knows when 0.3 s will have passed since it stopped.
        var flick = DragSizeWatch(size: CGSize(width: 900, height: 1043), at: 0)
        let flickRun = drag((1...35).map { CGFloat(900 - 10 * $0) }, late: 0, minimum: 600, watch: &flick)
        precondition(flickRun.found == nil && flick.wait(at: 1.05) == DragSizeWatch.quickest)
        let stopped = flick.decision(at: 1.05)! - DragSizeWatch.quickest
        precondition(stopped > flickRun.stuck! - 0.031 && stopped <= flickRun.stuck! + 0.031)
        precondition(flick.observe(CGSize(width: 600, height: 1043), asked: CGSize(width: 550, height: 1043), at: stopped + 0.29) == nil)
        precondition(flick.observe(CGSize(width: 600, height: 1043), asked: CGSize(width: 550, height: 1043), at: stopped + 0.31) == CGSize(width: 600, height: 0))
        // The same app at a 900 minimum: found, after the full 1.2 s.
        var jumpsMin = DragSizeWatch(size: CGSize(width: 1100, height: 1043), at: 0)
        let jumpRun = drag((1...120).map { CGFloat(1100 - 5 * $0) }, late: 0.45, minimum: 900, watch: &jumpsMin, newest: true)
        precondition(jumpRun.found?.size == CGSize(width: 900, height: 0) && jumpRun.found!.time - jumpRun.stuck! >= 1.2)
        // Not timed yet (fewer than three answers): the full wait.
        precondition(DragSizeWatch(size: CGSize(width: 600, height: 1043), at: 0).wait(at: 0) == DragSizeWatch.confirm)
    }

    /// Windows that aren't at their new frame right away: slow ones, gliding ones, and ones that keep a size of their own.
    static func checkLanding() {
        let display = WindowDisplay(id: "a", bounds: CGRect(x: 0, y: 0, width: 1728, height: 1117), usableBounds: CGRect(x: 0, y: 39, width: 1728, height: 1021))
        let zone = CGRect(x: 864, y: 39, width: 864, height: 1021), before = CGSize(width: 1000, height: 600)
        /// Plays a window whose app answers with `frame(time, asked again at, moved to)` and returns how it ends, when, and what was asked of it.
        func play(from size: CGSize = before, to goal: CGRect = landingTarget, zone: CGRect? = zone, resizable: Bool = true, isUnsure: Bool = false,
                  wasInside: Bool = false, isKnownToKeep: Bool = false, mayLag: Bool = false, earlier: CGSize? = nil,
                  _ frame: (_ time: Double, _ asked: [Double], _ moves: [CGPoint]) -> CGRect?) -> (end: Landing.Verdict, at: Double, asked: Int, moves: [CGPoint]) {
            var landing = Landing(target: goal, zone: zone, display: zone == nil ? nil : display, before: size, isResizable: resizable, isUnsure: isUnsure,
                                  wasInside: wasInside, isKnownToKeep: isKnownToKeep, mayLag: mayLag, at: 100)
            var time = 100.04, asked: [Double] = [], moves: [CGPoint] = []
            while true {
                let seen = frame(time - 100, asked, moves)
                let verdict = landing.look(seen, isEarlier: seen != nil && seen?.size == earlier, at: time)
                switch verdict {
                case .onItsWay(let next): precondition(next > 0 && next <= 0.25); time += next
                case .unfinished: asked.append(time - 100); time += 0.08
                case .misplaced(let place): moves.append(place); time += 0.08
                case .landed, .keepsOwnSize, .givenUp: return (verdict, time - 100, asked.count, moves)
                }
                precondition(time < 120, "It never ends")
            }
        }
        let target = Self.landingTarget, old = CGRect(origin: target.origin, size: before)
        // There at once.
        var end = play { _, _, _ in target }
        precondition(end.end == .landed && end.at < 0.05 && end.asked == 0 && end.moves.isEmpty)
        // Slow, up to a second and a half: it lands, nothing is learned from it, and it lands soon after it answers.
        for late in [0.1, 0.4, 0.8, 1.5] {
            end = play { time, _, moves in time < late ? CGRect(origin: moves.last ?? target.origin, size: before) : CGRect(origin: moves.last ?? target.origin, size: target.size) }
            precondition(end.end == .landed && end.at < late + 0.5, "\(late) s late: \(end)")
        }
        // Slow, and asked for another size just before: that one comes first and stays for a while. It is no size of its own.
        // (A window left 30 pt too short: the size before the tabs came was taken for one rounded up, and it was asked for less.)
        for isUnsure in [false, true] {
            end = play(isUnsure: isUnsure, earlier: CGSize(width: 864, height: 1051)) { time, _, _ in
                CGRect(origin: target.origin, size: time < 0.5 ? before : time < 1 ? CGSize(width: 864, height: 1051) : target.size)
            }
            precondition(end.end == .landed && end.asked == 0 && end.at < 1.7, "\(end)")
        }
        // An app that sizes in steps answers with a size nobody asked for: that is its own, and it takes no time to see it.
        end = play(earlier: CGSize(width: 864, height: 1051)) { _, _, _ in CGRect(x: target.minX, y: target.minY, width: 864, height: 1031) }
        precondition(end.end == .keepsOwnSize && end.at < 0.5)
        // Not answering for two seconds, then there.
        end = play { time, _, _ in time < 2 ? nil : target }
        precondition(end.end == .landed && end.asked == 0)
        // Too busy to say what size it has, or to take the new one: the first size it shows is no answer. It is asked again, and
        // then given time. (It was taken for its smallest size, after 0.2 s.)
        var silent = Landing(target: target, zone: zone, display: display, before: nil, isUnsure: true, at: 100), t = 100.04, questions = 0
        while true {
            let verdict = silent.look(t < 100.7 ? nil : questions == 0 || t < 101.9 ? old : target, at: t)
            if verdict == .landed { break }
            precondition(verdict != .keepsOwnSize && t < 104)
            if verdict == .unfinished { questions += 1; t += 0.08 } else if case .onItsWay(let next) = verdict { t += next } else { t += 0.08 }
        }
        precondition(silent.before == before && questions == 1)
        // Never answering: let go of, with nothing concluded.
        end = play { _, _, _ in nil }
        precondition(end.end == .givenUp && end.at >= Landing.limit)
        // Gliding there: nothing is asked while it moves.
        end = play(isUnsure: true) { time, _, _ in
            let t = min(1, time / 0.28)
            return CGRect(x: target.minX, y: target.minY, width: before.width + (target.width - before.width) * t, height: before.height + (target.height - before.height) * t)
        }
        precondition(end.end == .landed && end.asked == 0 && end.moves.isEmpty)
        // Gliding, it names the new frame at once. One that doesn't get there after all shows that when the glide is over.
        var stays: CGPoint?
        end = play(isUnsure: true) { time, asked, moves in
            if time < 0.3 || asked.last.map({ time - $0 < 0.3 }) == true { return target }
            stays = moves.last
            return CGRect(origin: moves.last ?? target.origin, size: before)
        }
        precondition(end.end == .keepsOwnSize && stays == CGPoint(x: 728, y: 39) && end.at < 2.5, "\(end)")
        // Gliding, and stopped half way (a move replaced the resize): asked once more, then there.
        end = play(isUnsure: true) { time, asked, _ in asked.isEmpty ? CGRect(x: target.minX, y: target.minY, width: 940, height: 800) : target }
        precondition(end.end == .landed && end.asked == 1)
        // Replaced before it began: the size it had before.
        end = play(isUnsure: true) { _, asked, _ in asked.isEmpty ? old : target }
        precondition(end.end == .landed && end.asked == 1 && end.at > Landing.lineUp)
        // A smallest size larger than the zone: lined up with the display's edge, then left at it. Quickly. Gliding, it is
        // asked once more before that.
        for isUnsure in [false, true] {
            end = play(isUnsure: isUnsure) { _, _, moves in CGRect(origin: moves.last ?? target.origin, size: CGSize(width: 900, height: 1021)) }
            precondition(end.end == .keepsOwnSize && end.asked == (isUnsure ? 1 : 0) && end.moves == [CGPoint(x: 828, y: 39)])
            precondition(end.at < (isUnsure ? 1.2 : 0.7), "\(end)")
        }
        // Asked for another size shortly before, it may show what its app made of that first. It is in line as soon, but nothing is
        // concluded from its size until the right one had its time to come.
        for (mayLag, late) in [(false, 9.0), (true, 0.5), (true, 9)] {
            var inLine = 0.0
            end = play(mayLag: mayLag) { time, _, moves in
                if !moves.isEmpty, inLine == 0 { inLine = time }
                return CGRect(origin: moves.last ?? target.origin, size: time < late ? CGSize(width: 900, height: 1021) : target.size)
            }
            precondition(end.end == (late < 1 ? .landed : .keepsOwnSize) && end.moves.first == CGPoint(x: 828, y: 39) && inLine < 0.4, "\(inLine), \(end)")
            precondition(end.end == .landed || end.at < (mayLag ? 1.2 : 0.7), "\(end)")
        }
        // The size it has already is its smallest: that takes patience, since a slow app looks the same. In line long before.
        var linedUp = 0.0
        end = play { time, _, moves in
            if !moves.isEmpty, linedUp == 0 { linedUp = time }
            return CGRect(origin: moves.last ?? target.origin, size: before)
        }
        precondition(end.end == .keepsOwnSize && end.moves == [CGPoint(x: 728, y: 39)] && end.at >= Landing.patience && end.at < 3.2)
        // Asked once more on the way, and never moved out again.
        precondition(linedUp < 0.35 && end.asked == 1, "\(linedUp), \(end)")
        // A browser takes no new size while it reaches past the edge. On its way to a lower zone it does, so it goes inside, is
        // asked again there, and then goes to its zone. Also when its app may be busy (`isUnsure`).
        let lower = CGRect(x: 864, y: 549, width: 864, height: 511), inside = CGPoint(x: 728, y: 460)
        for isUnsure in [false, true] {
            var isSmall = false
            end = play(to: lower, zone: lower, isUnsure: isUnsure) { _, asked, moves in
                if moves.last == inside, asked.count > (isUnsure ? 1 : 0) { isSmall = true }
                return CGRect(origin: moves.last ?? lower.origin, size: isSmall ? lower.size : before)
            }
            precondition(end.end == .landed && end.moves.suffix(2) == [inside, lower.origin] && end.at < (isUnsure ? 2.3 : 0.9), "\(end)")
        }
        // Some take half a second for it, and only if they are inside until then. The same when it was asked inside before but its
        // app gave no answer (nobody knows whether it got that), and when the size of the zone it was in before comes first.
        for (isUnsure, wasInside, earlier) in [(false, false, nil), (true, false, nil), (true, true, nil), (false, false, CGSize(width: 864, height: 1021))] as [(Bool, Bool, CGSize?)] {
            var isSmall = false
            end = play(to: lower, zone: lower, isUnsure: isUnsure, wasInside: wasInside, earlier: earlier) { time, asked, moves in
                let size = isSmall ? lower.size : time < 0.1 ? before : earlier ?? before, corner = moves.last ?? lower.origin
                if corner.y + size.height <= 1060, corner.x + size.width <= 1728, let last = asked.last, time - last > 0.5 { isSmall = true }
                return CGRect(origin: corner, size: isSmall ? lower.size : size)
            }
            precondition(end.end == .landed && end.moves.last == lower.origin && end.moves.count <= 3 && end.at < 3, "\(isUnsure), \(wasInside), \(String(describing: earlier)): \(end)")
        }
        // It still has the size it was asked for just before, so it hasn't answered at all: inside at once all the same.
        var wentInside = 0.0
        end = play(to: lower, zone: lower, earlier: before) { time, asked, moves in
            if !moves.isEmpty, wentInside == 0 { wentInside = time }
            return CGRect(origin: moves.last ?? lower.origin, size: asked.isEmpty ? before : lower.size)
        }
        precondition(end.end == .landed && end.moves == [inside, lower.origin] && wentInside < 0.4, "\(wentInside), \(end)")
        // One that doesn't get smaller there either goes back to the top of its zone, and is not moved again.
        var back = 0.0
        end = play(to: lower, zone: lower) { time, _, moves in
            if moves.count == 2, back == 0 { back = time }
            return CGRect(origin: moves.last ?? lower.origin, size: before)
        }
        precondition(end.end == .keepsOwnSize && end.moves == [inside, CGPoint(x: 728, y: 549)] && end.asked == 1 && back < 1.2 && end.at < 3.2, "\(back), \(end)")
        // One that was asked inside before (a display change) isn't moved up again.
        end = play(to: lower, zone: lower, wasInside: true) { _, _, moves in CGRect(origin: moves.last ?? lower.origin, size: before) }
        precondition(end.end == .keepsOwnSize && end.moves == [CGPoint(x: 728, y: 549)] && end.asked == 1, "\(end)")
        // Asked inside before, and its app needs a second and a half: it waits there, because out there it would miss its new size.
        end = play(to: lower, zone: lower, wasInside: true) { time, _, moves in
            CGRect(origin: moves.last ?? inside, size: time >= 1.5 && moves.isEmpty || moves.last == lower.origin ? lower.size : before)
        }
        precondition(end.end == .landed && end.moves == [lower.origin] && end.asked == 0 && end.at < 2, "\(end)")
        // The size of the layout before comes first and makes it reach past, so it misses the new one: inside, and asked once more.
        let short = CGSize(width: 864, height: 400), tall = CGSize(width: 864, height: 900)
        end = play(from: short, to: lower, zone: lower, wasInside: true, earlier: tall) { time, asked, moves in
            CGRect(origin: moves.last ?? lower.origin, size: asked.isEmpty ? time < 0.3 ? short : tall : lower.size)
        }
        precondition(end.end == .landed && end.moves == [CGPoint(x: 864, y: 160), lower.origin] && end.asked == 1, "\(end)")
        // One that has kept this size before doesn't have to wait for that long.
        back = 0
        end = play(to: lower, zone: lower, wasInside: true, isKnownToKeep: true) { time, _, moves in
            if !moves.isEmpty, back == 0 { back = time }
            return CGRect(origin: moves.last ?? inside, size: before)
        }
        precondition(end.end == .keepsOwnSize && end.moves == [CGPoint(x: 728, y: 549)] && back < 0.8, "\(back), \(end)")
        // Its app says at once that it can't be resized.
        end = play(resizable: false) { _, _, moves in CGRect(origin: moves.last ?? target.origin, size: before) }
        precondition(end.end == .keepsOwnSize && end.asked == 0 && end.at < 1)
        // Sizes in steps (a terminal's rows): there, a little smaller.
        end = play { _, _, _ in CGRect(x: target.minX, y: target.minY, width: 860, height: 1003) }
        precondition(end.end == .landed && end.at < 0.8)
        // It took the size but not the place: moved, and moved no more than a few times when it doesn't help.
        end = play { _, _, moves in CGRect(origin: moves.isEmpty ? CGPoint(x: 300, y: 200) : target.origin, size: target.size) }
        precondition(end.end == .landed && end.moves == [target.origin])
        end = play { _, _, _ in CGRect(origin: CGPoint(x: 300, y: 200), size: target.size) }
        precondition(end.end == .keepsOwnSize && end.moves.count == Landing.retries)
        // Above the display, where macOS doesn't let it get as low as asked: moved first, and only then asked for its size.
        end = play(from: CGSize(width: 702, height: 907), isUnsure: true) { _, asked, moves in
            if moves.isEmpty { return CGRect(x: target.minX, y: -296, width: asked.isEmpty ? 702 : target.width, height: asked.isEmpty ? 907 : 350) }
            return CGRect(origin: target.origin, size: asked.isEmpty ? CGSize(width: 702, height: 907) : target.size)
        }
        precondition(end.end == .landed && end.moves == [target.origin] && end.asked == 1)
        // In no zone: to the place it was dropped at, also when that is half off the display.
        end = play(zone: nil, isUnsure: true) { _, asked, moves in
            CGRect(origin: moves.last ?? CGPoint(x: 1500, y: 600), size: asked.isEmpty ? before : CGSize(width: 700, height: 900))
        }
        precondition(end.end == .keepsOwnSize && end.moves == [target.origin] && end.asked == 2)
    }

    /// A slow app answers with a size from earlier in a drag. That is still an answer, and nothing else is.
    static func checkAskedSizes() {
        var asked = AskedSizes(at: 100)
        precondition(asked.size == nil && !asked.covers(CGSize(width: 700, height: 900), at: 100, tolerance: 32))
        // Two seconds of a divider going back and forth between 400 and 1000, thirty times a second.
        for step in 0...60 {
            asked.note(CGSize(width: 700 + 300 * cos(Double(step) * 0.3), height: 900), at: 100 + Double(step) / 30)
        }
        precondition(asked.ranges.count <= 9 && asked.time == 102)
        for width in [CGFloat(380), 410, 709, 990, 1025] { precondition(asked.covers(CGSize(width: width, height: 890), at: 102.5, tolerance: 32)) }
        // Another tool's half of the screen, or a maximized window, was never asked for.
        precondition(!asked.covers(CGSize(width: 709, height: 450), at: 102.5, tolerance: 32))
        precondition(!asked.covers(CGSize(width: 300, height: 900), at: 102.5, tolerance: 32))
        precondition(!asked.covers(CGSize(width: 1400, height: 900), at: 102.5, tolerance: 32))
        // Only for a few seconds. The last size stays known.
        asked.note(CGSize(width: 1000, height: 900), at: 104)
        precondition(asked.covers(CGSize(width: 709, height: 900), at: 106, tolerance: 32))
        precondition(!asked.covers(CGSize(width: 709, height: 900), at: 109.5, tolerance: 32))
        precondition(asked.size == CGSize(width: 1000, height: 900))
        // One still on its way comes after the size the window has. Not for long, and not because it was moved since.
        precondition(asked.isAnswering(besides: CGSize(width: 709, height: 900), at: 104.5) && !asked.isAnswering(besides: CGSize(width: 1001, height: 900), at: 104.5))
        // An answer to an earlier question: one of the sizes asked for, and not the last.
        var two = AskedSizes(at: 200)
        two.note(CGSize(width: 700, height: 907), at: 200)
        two.note(CGSize(width: 700, height: 877), at: 200.6)
        let last = CGSize(width: 700, height: 877)
        precondition(two.isEarlier(CGSize(width: 700, height: 907), than: last, at: 201) && !two.isEarlier(last, than: last, at: 201))
        precondition(!two.isEarlier(CGSize(width: 700, height: 885), than: last, at: 201) && !two.isEarlier(CGSize(width: 700, height: 907), than: last, at: 206))
        precondition(two.includes(last, at: 201) && !two.includes(CGSize(width: 700, height: 885), at: 201))
        two.settled()
        precondition(!two.includes(CGSize(width: 700, height: 907), at: 201) && two.includes(last, at: 201) && two.size == last)
        // There and back: the size it has got may be the first answer, so the one in between can still come. What was before both can't.
        let wide = CGSize(width: 1020, height: 1000), narrow = CGSize(width: 567, height: 1000), half = CGSize(width: 850, height: 1000)
        var there = AskedSizes(at: 400)
        for (step, size) in [wide, half, narrow, half].enumerated() { there.note(size, isStep: false, at: 400 + Double(step) / 10) }
        there.arrived()
        precondition(!there.includes(wide, at: 401) && there.includes(narrow, at: 401) && there.includes(half, at: 401) && there.size == half)
        precondition(there.isBehind(at: narrow, now: 401) && !there.isBehind(at: half, now: 401) && !there.isBehind(at: wide, now: 401) && !there.isBehind(at: narrow, now: 406))
        // An app never makes a size much smaller. This is what it made of the narrow one, and not for one that was asked for nothing else.
        let least = CGSize(width: 700, height: 1000)
        precondition(there.isEarlier(least, than: half, at: 401) && !there.isEarlier(least, than: half, at: 406))
        precondition(!there.isEarlier(CGSize(width: 900, height: 1000), than: half, at: 401) && !there.isEarlier(CGSize(width: 840, height: 990), than: half, at: 401))
        // The sizes of a drag are many, and the user can choose one of them, also when the drag goes slowly. They hide none of the others.
        for (time, width) in [(400.35, 700.0), (400.4, 760), (400.45, 820), (401, 640)] { there.note(CGSize(width: width, height: 1000), at: time) }
        there.note(half, isStep: false, at: 401.5)
        for width in [760.0, 640] {
            precondition(there.includes(CGSize(width: width, height: 1000), at: 402) && !there.isBehind(at: CGSize(width: width, height: 1000), now: 402))
        }
        precondition(there.isBehind(at: narrow, now: 402) && there.hasOthers(than: half, at: 402))
        there.arrived()
        precondition(there.hasOthers(than: half, at: 402) && !there.hasOthers(than: half, at: 407))
        var only = AskedSizes(at: 400)
        only.note(half, at: 400)
        precondition(!only.isEarlier(least, than: half, at: 401))
        // Two layouts chosen right after each other. A size between theirs was never asked for: that is the window's own answer.
        for isStep in [false, true] {
            var quick = AskedSizes(at: 300)
            quick.note(CGSize(width: 1020, height: 1000), isStep: isStep, at: 300)
            quick.note(CGSize(width: 567, height: 500), isStep: isStep, at: 300.05)
            precondition(quick.includes(CGSize(width: 1020, height: 1000), at: 300.1) && quick.includes(CGSize(width: 700, height: 600), at: 300.1) == isStep)
        }
        // A move is no size.
        asked.note(nil, at: 120)
        precondition(!asked.isAnswering(besides: CGSize(width: 709, height: 900), at: 120))
        precondition(asked.time == 120 && asked.size == CGSize(width: 1000, height: 900) && !asked.covers(CGSize(width: 1000, height: 900), at: 120, tolerance: 32))
    }

    static let landingTarget = CGRect(x: 864, y: 39, width: 864, height: 1021)

    static func checkShownMembers() {
        // One count for the tab bar and the room it takes: members that show as tabs.
        let zoneID = ZoneID(display: "d", key: "left")
        let zone = CGRect(x: 0, y: 39, width: 626, height: 1073)
        var stacks = WindowStacks()
        let a = WindowID(), b = WindowID(), c = WindowID()
        stacks.place(a, in: zoneID, frame: zone)
        stacks.place(b, in: zoneID, frame: zone)
        // Both shown: a tab bar, and the windows below it.
        precondition(stacks.shownMembers(in: zoneID, hidden: []).count == 2)
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: 2) == CGRect(x: 0, y: 69, width: 626, height: 1043))
        // b minimized (or its app hidden, or closed and waiting): one shown, no tab bar, the whole zone.
        let one = stacks.shownMembers(in: zoneID, hidden: [b])
        precondition(one.map(\.id) == [a])
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: one.count) == zone)
        // b being placed again (unminimized): it counts itself, so it and a go back below the strip.
        precondition(stacks.shownMembers(in: zoneID, hidden: [b], including: b).count == 2)
        // Two members coming back together (their app shown again): neither is hidden any more, so each is
        // placed below the strip at once, and nothing goes to the full zone and back.
        precondition(stacks.shownMembers(in: zoneID, hidden: [], including: a).count == 2)
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: stacks.shownMembers(in: zoneID, hidden: [], including: a).count)
                     == CGRect(x: 0, y: 69, width: 626, height: 1043))
        // Snapping a third window into a zone whose others are all minimized: the zone, with no strip.
        let snapped = stacks.shownMembers(in: zoneID, hidden: [a, b]).filter { $0.id != c }.count + 1
        precondition(StackFrames.windowFrame(zone: zone, style: .tabBar, members: snapped) == zone)
        // Three windows, one minimized: still a tab bar for the other two.
        stacks.place(c, in: zoneID, frame: zone)
        precondition(stacks.shownMembers(in: zoneID, hidden: [b]).count == 2)
        precondition(StackFrames.topInset(zone: zone, style: .tabBar, members: 2) == StackFrames.tabBarHeight)
        // Pill style and zones too short for the strip: no inset at any count.
        precondition(StackFrames.topInset(zone: zone, style: .pill, members: 3) == 0)
        precondition(StackFrames.topInset(zone: CGRect(x: 0, y: 0, width: 600, height: 110), style: .tabBar, members: 3) == 0)
        // Out of rotation and really somewhere else: it doesn't count, until it is back.
        _ = stacks.reconcile(c, observedFrame: CGRect(x: 900, y: 500, width: 640, height: 452), zoneFrame: zone, movedByUser: false)
        precondition(stacks.member(c)?.isResized == true && stacks.shownMembers(in: zoneID, hidden: []).map(\.id) == [a, b])
        precondition(stacks.shownMembers(in: zoneID, hidden: [], including: c).count == 3)
        _ = stacks.reconcile(c, observedFrame: zone, zoneFrame: zone, movedByUser: false)
        precondition(stacks.member(c)?.isAway == false && stacks.shownMembers(in: zoneID, hidden: []).count == 3)
    }

    /// The user's report of December 22, 2026: a lone window kept room for tabs because T3 Code, a member of its
    /// stack, was maximized elsewhere. The frames are from their log.
    static func checkMembersElsewhere() {
        let main = CGRect(x: 0, y: 39, width: 1800, height: 1073), leftScreen = CGRect(x: -1800, y: 490, width: 1800, height: 1130)
        let portrait = CGRect(x: 2880, y: -388, width: 1440, height: 2530), lower = CGRect(x: 2880, y: 877, width: 1440, height: 1265)
        let right = CGRect(x: 879, y: 39, width: 921, height: 1073)
        func screen(_ id: String, _ usable: CGRect, _ zones: [CGRect] = []) -> MaximizedStacks.Screen { .init(id: id, usable: usable, zones: zones) }
        func joined(_ frame: CGRect, home: String, zone: CGRect, _ screens: [MaximizedStacks.Screen], full: Bool = false,
                    answered: Bool = false, enabled: Bool = true) -> String? {
            MaximizedStacks.screenJoined(frame, home: home, zone: zone, screens: screens, isFullScreen: full, answered: answered, enabled: enabled)
        }
        // In the portrait display's lower zone, taken to the left display and maximized there: that display's stack.
        let screens = [screen("main", CGRect(x: 0, y: 30, width: 2880, height: 1533)), screen("left", leftScreen), screen("portrait", portrait, [lower])]
        precondition(joined(leftScreen, home: "portrait", zone: lower, screens) == "left")
        precondition(joined(CGRect(x: -1552, y: 621, width: 1440, height: 854), home: "portrait", zone: lower, screens) == nil)
        // On its own display as before, and the exceptions.
        precondition(joined(main, home: "main", zone: right, [screen("main", main)]) == "main")
        precondition(joined(leftScreen, home: "portrait", zone: lower, screens, full: true) == nil)
        precondition(joined(leftScreen, home: "portrait", zone: lower, screens, answered: true) == nil)
        precondition(joined(leftScreen, home: "portrait", zone: lower, screens, enabled: false) == nil)
        precondition(joined(leftScreen, home: "portrait", zone: lower, [screen("left", leftScreen, [leftScreen])]) == nil)
        precondition(joined(main, home: "main", zone: main, [screen("main", main)]) == nil)

        // Elsewhere: another display, or maximized over the zone (with Stack maximized windows off, or an app exception).
        precondition(StackFrames.isElsewhere(leftScreen, zone: lower, usable: portrait))
        precondition(StackFrames.isElsewhere(main, zone: right, usable: main))
        // Not elsewhere: in the zone, a few points off, under the Dock, or at a minimum size wider than the zone.
        precondition(!StackFrames.isElsewhere(right, zone: right, usable: main))
        precondition(!StackFrames.isElsewhere(CGRect(x: 923, y: 39, width: 877, height: 1072), zone: right, usable: main))
        let narrow = CGRect(x: 0, y: 39, width: 500, height: 1073), minimum = CGRect(x: 4, y: 69, width: 940, height: 1043)
        precondition(!StackFrames.isInZone(minimum, zone: narrow) && !StackFrames.isElsewhere(minimum, zone: narrow, usable: main))

        // Preview and T3 Code in `right`: Preview alone counts, so it fills the zone; T3 Code back, both sit below the strip.
        let zoneID = ZoneID(display: "main", key: "right")
        let preview = WindowID(), t3 = WindowID()
        let below = StackFrames.windowFrame(zone: right, style: .tabBar, members: 2)
        func fresh() -> WindowStacks {
            var stacks = WindowStacks()
            stacks.place(preview, in: zoneID, frame: below); stacks.place(t3, in: zoneID, frame: below)
            return stacks
        }
        func room(_ stacks: WindowStacks) -> CGRect {
            StackFrames.windowFrame(zone: right, style: .tabBar, members: stacks.shownMembers(in: zoneID, hidden: []).count)
        }
        var stacks = fresh()
        precondition(room(stacks) == below)
        precondition(stacks.reconcile(t3, observedFrame: main, zoneFrame: right, movedByUser: false, usable: main) == .outOfRotation)
        precondition(stacks.member(t3)?.isAway == true && room(stacks) == right)
        _ = stacks.reconcile(t3, observedFrame: below, zoneFrame: right, movedByUser: false, usable: main)
        precondition(room(stacks) == below)
        // Placed again by Multisway: counts at once.
        _ = stacks.reconcile(t3, observedFrame: main, zoneFrame: right, movedByUser: false, usable: main)
        stacks.updateFrame(of: t3, in: zoneID, to: below)
        precondition(stacks.member(t3)?.isAway == false)
        // A slow app seen once on its way while it answers Multisway's move keeps its place; seen there again, it is away.
        stacks = fresh()
        _ = stacks.reconcile(t3, observedFrame: leftScreen, zoneFrame: right, movedByUser: false, answered: true, usable: main)
        precondition(stacks.member(t3)?.isResized == true && room(stacks) == below)
        _ = stacks.reconcile(t3, observedFrame: leftScreen, zoneFrame: right, movedByUser: false, answered: true, usable: main)
        precondition(room(stacks) == right)
        // Resized by the user inside its zone (Preview at 879,39): out of rotation for a moment, still here.
        stacks = fresh()
        precondition(stacks.reconcile(preview, observedFrame: CGRect(x: 879, y: 39, width: 921, height: 1072), zoneFrame: right,
                                      movedByUser: true, usable: main) == .outOfRotation)
        precondition(stacks.member(preview)?.isAway == false && room(stacks) == below)
        // Its minimum is wider than the zone and it was nudged: out of rotation, still here.
        stacks = WindowStacks()
        stacks.place(preview, in: zoneID, frame: narrow); stacks.place(t3, in: zoneID, frame: minimum.offsetBy(dx: -4, dy: 0))
        _ = stacks.reconcile(t3, observedFrame: minimum.offsetBy(dx: 6, dy: 0), zoneFrame: narrow, movedByUser: false, usable: main)
        precondition(stacks.member(t3)?.isAway == false && stacks.shownMembers(in: zoneID, hidden: []).count == 2)
    }

    /// Multisway's click tap stays ahead of taps that could keep a click, without a chase.
    static func checkEventTapOrder() {
        func tap(_ pid: Int32, keeps: Bool = true, id: UInt32 = 0) -> EventTapOrder.Tap { .init(id: id, pid: pid, canKeepClicks: keeps) }
        let ours = tap(1, id: 5)
        precondition(EventTapOrder.ahead([ours, tap(2)], of: 5).isEmpty)
        precondition(EventTapOrder.ahead([tap(3, keeps: false), ours, tap(2)], of: 5).isEmpty)
        precondition(EventTapOrder.ahead([tap(2), tap(2), tap(3, keeps: false), tap(4), ours], of: 5) == [2, 4])
        precondition(EventTapOrder.ahead([tap(2)], of: 5).isEmpty)
        var order = EventTapOrder()
        precondition(order.decide([ours, tap(2)], ours: 5, at: 0) == .none)
        // A tool that always answers at once: three moves, a minute's pause, then again.
        for time in [1.0, 1.6, 2.2] { precondition(order.decide([tap(2), ours], ours: 5, at: time) == .move(ahead: [2])) }
        precondition(order.decide([tap(2), ours], ours: 5, at: 2.8) == .standDown(ahead: [2]))
        precondition(order.decide([tap(2), ours], ours: 5, at: 62) == .none)
        precondition(order.decide([tap(2), ours], ours: 5, at: 63) == .move(ahead: [2]))
        // Skydive on December 22 (19:08:06, :18, :33), and the same every few seconds for hours: never a pause.
        order = EventTapOrder()
        for time in [6.0, 18, 33] + (1...500).map({ 33 + 4 * Double($0) }) {
            precondition(order.decide([tap(2), ours], ours: 5, at: time) == .move(ahead: [2]))
        }
        // Multisway's own move-from-anywhere tap ahead, which sees the same clicks: moved, and never counted.
        order = EventTapOrder()
        for index in 0..<10 { precondition(order.decide([tap(1, id: 7), ours], ours: 5, at: Double(index) * 0.5) == .move(ahead: [1])) }
        precondition(order.decide([tap(2), ours], ours: 5, at: 5) == .move(ahead: [2]))
        // Another tool between the two, and ours turned off by macOS.
        precondition(EventTapOrder.ahead([tap(1, id: 7), tap(2), ours], of: 5) == [1, 2])
        precondition(EventTapOrder.ahead([tap(2), tap(1, keeps: false, id: 5)], of: 5).isEmpty)
    }

    static func checkShrinkLeaves() {
        // The user's screen: zone left+right is the whole usable area; tab bar members sit below the strip.
        let zoneID = ZoneID(display: "d", keys: ["left", "right"])
        let zone = CGRect(x: 0, y: 39, width: 1800, height: 1073)
        let member = CGRect(x: 0, y: 69, width: 1800, height: 1043)
        let none = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        func pair() -> (WindowStacks, WindowID, WindowID) {
            var stacks = WindowStacks()
            let edge = WindowID(), claude = WindowID()
            stacks.place(edge, in: zoneID, frame: member)
            stacks.place(claude, in: zoneID, frame: member)
            return (stacks, edge, claude)
        }

        // ⌘⌥← and ⌘⌥→ from another tool: each half leaves, and the zone ends empty.
        var (stacks, edge, claude) = pair()
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 39, width: 900, height: 1072), zoneFrame: zone,
                                      movedByUser: false) == .madeSmaller)
        precondition(stacks.zone(of: edge) == nil && stacks.members(in: zoneID).count == 1)
        precondition(stacks.reconcile(claude, observedFrame: CGRect(x: 900, y: 39, width: 900, height: 1072), zoneFrame: zone,
                                      movedByUser: false) == .madeSmaller)
        precondition(stacks.occupiedZones.isEmpty)
        // A top half (height only) leaves too.
        (stacks, edge, claude) = pair()
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 39, width: 1800, height: 536), zoneFrame: zone,
                                      movedByUser: false) == .madeSmaller)

        // macOS tiling a dropped window at the screen edge: the first frame after the drop already leaves.
        (stacks, edge, claude) = pair()
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: -18, y: 71, width: 1074, height: 1068), zoneFrame: zone,
                                      movedByUser: true) == .madeSmaller)

        // A tile that animates in small steps: each frame is kept until the shrink from the placed frame is clear.
        (stacks, edge, claude) = pair()
        for width: CGFloat in [1700, 1550, 1400] {
            precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 39, width: width, height: 1072), zoneFrame: zone,
                                          movedByUser: false) == .keptInZone)
            precondition(stacks.member(edge)?.placed == member)
        }
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 39, width: 1250, height: 1072), zoneFrame: zone,
                                      movedByUser: false) == .madeSmaller)
        precondition(StackFrames.leavesByShrinking(CGRect(x: 0, y: 0, width: 1350, height: 1043), placed: member, zone: zone, maximum: none))
        precondition(!StackFrames.leavesByShrinking(CGRect(x: 0, y: 0, width: 1351, height: 1043), placed: member, zone: zone, maximum: none))

        // Guards: each keeps the window in its stack.
        // Terminal's rows, the tab strip coming, the Dock coming back: a few dozen points.
        for observed in [CGRect(x: 0, y: 69, width: 1800, height: 1039), CGRect(x: 0, y: 69, width: 1800, height: 1043 - 30),
                         CGRect(x: 0, y: 69, width: 1800, height: 1043 - 57), CGRect(x: 0, y: 69, width: 1790, height: 1043)] {
            (stacks, edge, claude) = pair()
            precondition(stacks.reconcile(edge, observedFrame: observed, zoneFrame: zone, movedByUser: false) == .keptInZone)
        }
        // Chromium moved up inside the usable area while it shrinks, then down.
        (stacks, edge, claude) = pair()
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 40, width: 1800, height: 1043), zoneFrame: zone,
                                      movedByUser: false) == .keptInZone)
        // A window that keeps its own size (a learned maximum, placed at 640x452) moved within its zone.
        var small = WindowStacks()
        let fixed = WindowID()
        small.place(fixed, in: zoneID, frame: CGRect(x: 0, y: 69, width: 640, height: 452))
        precondition(small.reconcile(fixed, observedFrame: CGRect(x: 10, y: 80, width: 640, height: 452), zoneFrame: zone,
                                     movedByUser: false) == .keptInZone)
        // A window placed at the zone's size that comes back at its known maximum.
        (stacks, edge, claude) = pair()
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 69, width: 1200, height: 1043), zoneFrame: zone,
                                      movedByUser: false, maximum: CGSize(width: 1200, height: CGFloat.infinity)) == .keptInZone)
        // Multisway's own write a moment ago (a slow or late answer, a refit, a split): kept, and that frame becomes
        // the one later changes are measured from.
        (stacks, edge, claude) = pair()
        let late = CGRect(x: 0, y: 69, width: 900, height: 1043)
        precondition(stacks.reconcile(edge, observedFrame: late, zoneFrame: zone, movedByUser: false, answered: true) == .keptInZone)
        precondition(stacks.member(edge)?.placed == late)
        precondition(stacks.reconcile(edge, observedFrame: late.offsetBy(dx: 5, dy: 0), zoneFrame: zone, movedByUser: false) == .keptInZone)
        // Display changes and Dock changes: the new zone and the frame placed for it change together
        // (`updateFrame`), so a smaller display or a divider moved to a quarter is no shrink.
        (stacks, edge, claude) = pair()
        let quarter = CGRect(x: 0, y: 69, width: 450, height: 1043)
        stacks.updateFrame(of: edge, in: zoneID, to: quarter)
        precondition(stacks.member(edge)?.placed == quarter)
        precondition(stacks.reconcile(edge, observedFrame: quarter, zoneFrame: CGRect(x: 0, y: 39, width: 450, height: 1073),
                                      movedByUser: false) == .inPlace)
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 69, width: 447, height: 1043),
                                      zoneFrame: CGRect(x: 0, y: 39, width: 450, height: 1073), movedByUser: false) == .keptInZone)
        // Moved mostly out of its zone without being dragged (an app's own revert): out of rotation, as before.
        let right = CGRect(x: 900, y: 39, width: 900, height: 1073)
        var halves = WindowStacks()
        let a = WindowID()
        halves.place(a, in: ZoneID(display: "d", key: "right"), frame: CGRect(x: 900, y: 69, width: 900, height: 1043))
        precondition(halves.reconcile(a, observedFrame: CGRect(x: 200, y: 300, width: 640, height: 452), zoneFrame: right,
                                      movedByUser: false) == .outOfRotation)
        // The test for a frame right after Multisway's own write: measured against the size Multisway asked for.
        // The last window of a stack, just moved up into the room the strip left (asked 1181x1072), then halved
        // by another tool 0.96 s later, is not an answer; one still on its way to 1181 wide is.
        let asked = CGRect(x: 0, y: 0, width: 1181, height: 1072)
        let rightZone = CGRect(x: 619, y: 39, width: 1181, height: 1073)
        precondition(StackFrames.leavesByShrinking(CGRect(x: 619, y: 39, width: 590, height: 1072), placed: asked, zone: rightZone, maximum: none))
        precondition(!StackFrames.leavesByShrinking(CGRect(x: 619, y: 39, width: 1100, height: 1060), placed: asked, zone: rightZone, maximum: none))
        // Without a zone frame (callers that only record a frame), nothing leaves for its size.
        (stacks, edge, claude) = pair()
        precondition(stacks.reconcile(edge, observedFrame: CGRect(x: 0, y: 39, width: 900, height: 1072), movedByUser: false) != .madeSmaller)
    }

    static func checkDockReveal() {
        // The user's display: 1800x1169, menu bar 39; the Dock at the bottom takes 57 pt when it shows.
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let hidden = WindowDisplay(id: "main", bounds: screen, usableBounds: CGRect(x: 0, y: 39, width: 1800, height: 1130))
        let shown = WindowDisplay(id: "main", bounds: screen, usableBounds: CGRect(x: 0, y: 39, width: 1800, height: 1073))
        let other = WindowDisplay(id: "side", bounds: CGRect(x: 1800, y: 0, width: 1440, height: 900),
                                  usableBounds: CGRect(x: 1800, y: 25, width: 1440, height: 875))
        let onDock = CGPoint(x: 900, y: 1140), elsewhere = CGPoint(x: 900, y: 600)

        // The Dock comes out under the pointer: held, with the strip from the usable area to the screen edge.
        let hold = DockReveal.hoverReveal(settled: [hidden, other], live: [shown, other], pointer: onDock, reach: 40)
        precondition(hold == DockReveal.Hold(display: "main", edge: .bottom,
                                             strip: CGRect(x: 0, y: 1072, width: 1800, height: 97)))
        // The pointer pushed against the bottom edge reads as y 1169, which CGRect.contains leaves out.
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [shown], pointer: CGPoint(x: 900, y: 1169), reach: 40) != nil)
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [shown], pointer: CGPoint(x: 1800, y: 1169), reach: 40) != nil)
        // On a magnified icon just above the reserved area, within reach; well above it, not.
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [shown], pointer: CGPoint(x: 900, y: 1080), reach: 40) != nil)
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [shown], pointer: CGPoint(x: 900, y: 1060), reach: 40) == nil)
        // The pointer elsewhere (⌥⌘D, the menu bar's Dock settings): a real change, applied.
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [shown], pointer: elsewhere, reach: 40) == nil)
        // The usable area growing (hiding turned on) is never held, wherever the pointer is.
        precondition(DockReveal.hoverReveal(settled: [shown], live: [hidden], pointer: onDock, reach: 40) == nil)
        // Anything besides the Dock-side inset: the menu bar, a frame, a display added or removed, two sides.
        let menuBar = WindowDisplay(id: "main", bounds: screen, usableBounds: CGRect(x: 0, y: 25, width: 1800, height: 1087))
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [menuBar], pointer: onDock, reach: 40) == nil)
        let resized = WindowDisplay(id: "main", bounds: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                    usableBounds: CGRect(x: 0, y: 39, width: 1512, height: 886))
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [resized], pointer: onDock, reach: 40) == nil)
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [shown, other], pointer: onDock, reach: 40) == nil)
        precondition(DockReveal.hoverReveal(settled: [hidden, other], live: [shown], pointer: onDock, reach: 40) == nil)
        let twoSides = WindowDisplay(id: "main", bounds: screen, usableBounds: CGRect(x: 60, y: 39, width: 1740, height: 1073))
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [twoSides], pointer: onDock, reach: 40) == nil)
        // Both displays changing at once (the Dock moving to the other display) is a real change.
        let otherShown = WindowDisplay(id: "side", bounds: other.bounds, usableBounds: CGRect(x: 1800, y: 25, width: 1440, height: 818))
        precondition(DockReveal.hoverReveal(settled: [shown, other], live: [hidden, otherShown],
                                            pointer: CGPoint(x: 2500, y: 880), reach: 40) == nil)
        // The Dock on the second display, at the bottom.
        precondition(DockReveal.hoverReveal(settled: [hidden, other], live: [hidden, otherShown],
                                            pointer: CGPoint(x: 2500, y: 880), reach: 40)?.display == "side")

        // A Dock at the left or right edge.
        let left = WindowDisplay(id: "main", bounds: screen, usableBounds: CGRect(x: 57, y: 39, width: 1743, height: 1130))
        let leftHold = DockReveal.hoverReveal(settled: [hidden], live: [left], pointer: CGPoint(x: 0, y: 600), reach: 40)
        precondition(leftHold == DockReveal.Hold(display: "main", edge: .left, strip: CGRect(x: 0, y: 0, width: 97, height: 1169)))
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [left], pointer: CGPoint(x: 300, y: 600), reach: 40) == nil)
        precondition(DockReveal.hoverReveal(settled: [left], live: [hidden], pointer: CGPoint(x: 0, y: 600), reach: 40) == nil)
        let right = WindowDisplay(id: "main", bounds: screen, usableBounds: CGRect(x: 0, y: 39, width: 1743, height: 1130))
        let rightHold = DockReveal.hoverReveal(settled: [hidden], live: [right], pointer: CGPoint(x: 1800, y: 600), reach: 40)
        precondition(rightHold == DockReveal.Hold(display: "main", edge: .right, strip: CGRect(x: 1703, y: 0, width: 97, height: 1169)))
        precondition(DockReveal.hoverReveal(settled: [hidden], live: [right], pointer: CGPoint(x: 1500, y: 600), reach: 40) == nil)

        // The hold lasts while only that Dock differs; the Dock hiding again, or any other change, ends it.
        guard let hold else { preconditionFailure() }
        precondition(DockReveal.holds(hold, settled: [hidden, other], live: [shown, other]))
        precondition(!DockReveal.holds(hold, settled: [hidden, other], live: [hidden, other]))
        precondition(!DockReveal.holds(hold, settled: [hidden, other], live: [shown]))
        precondition(!DockReveal.holds(hold, settled: [hidden, other], live: [menuBar, other]))
        precondition(!DockReveal.holds(hold, settled: [hidden, other], live: [hidden, otherShown]))
        precondition(DockReveal.holds(hold, settled: [hidden, other], live: [shown, other])
                     && !DockReveal.holds(hold, settled: [hidden, other], live: [left, other]))
    }

    static func checkDockOverlap() {
        let usable = CGRect(x: 0, y: 39, width: 1800, height: 1073)

        // Terminal rounds to the nearest row (13 pt, base 12): the full zone (1073) gives 1078, 1100 gives
        // 1104. A small overshoot is never a minimum by itself.
        precondition(SizeMinimum.learn(requested: 1073, obtained: 1078, earlier: nil)
                     == .overshoot(SizeMinimum.Overshoot(requested: 1073, obtained: 1078)))
        precondition(SizeMinimum.learn(requested: 1100, obtained: 1104, earlier: nil)
                     == .overshoot(SizeMinimum.Overshoot(requested: 1100, obtained: 1104)))
        // Asked for less, it went down with it: a size step (nothing to learn, the overshoot is forgotten).
        let rows = SizeMinimum.Overshoot(requested: 1100, obtained: 1104)
        precondition(SizeMinimum.learn(requested: 1043, obtained: 1039, earlier: rows) == .none)
        precondition(SizeMinimum.learn(requested: 1043, obtained: 1043, earlier: rows) == .none)
        // Two asks within one row teach nothing: 1101 and 1098 both give Terminal 1104.
        let row = SizeMinimum.Overshoot(requested: 1101, obtained: 1104)
        precondition(SizeMinimum.learn(requested: 1098, obtained: 1104, earlier: row)
                     == .overshoot(SizeMinimum.Overshoot(requested: 1098, obtained: 1104)))
        // Asked for more than half a step less (over 16 pt under the size it keeps), it stayed: a minimum,
        // here 20 pt over its zone as a divider closes in.
        let small = SizeMinimum.Overshoot(requested: 560, obtained: 568)
        precondition(SizeMinimum.learn(requested: 554, obtained: 568, earlier: small)
                     == .overshoot(SizeMinimum.Overshoot(requested: 554, obtained: 568)))
        precondition(SizeMinimum.learn(requested: 548, obtained: 568, earlier: small) == .minimum(568))
        // Asked for the same again: still not known to be a minimum.
        precondition(SizeMinimum.learn(requested: 560, obtained: 568, earlier: small)
                     == .overshoot(SizeMinimum.Overshoot(requested: 560, obtained: 568)))
        // A large overshoot is a minimum at once (650 wide in a 607 pt zone).
        precondition(SizeMinimum.learn(requested: 607, obtained: 650, earlier: nil) == .minimum(650))
        precondition(SizeMinimum.learn(requested: 607, obtained: 608, earlier: nil) == .none)

        // Stepping down: 1073 rounded up to 1078 is asked again as 1067 (Terminal then gives 1065, inside).
        let snapped = CGSize(width: 607, height: 1073)
        precondition(StackFrames.steppedDown(asked: snapped, obtained: CGSize(width: 604, height: 1078),
                                             before: CGSize(width: 607, height: 452)) == CGSize(width: 607, height: 1067))
        precondition(StackFrames.steppedDown(asked: CGSize(width: 607, height: 1043), obtained: CGSize(width: 604, height: 1039),
                                             before: snapped) == nil)
        precondition(StackFrames.steppedDown(asked: CGSize(width: 607, height: 1043), obtained: CGSize(width: 650, height: 1043),
                                             before: snapped) == nil)
        // A window that hasn't applied the new size yet (still 1072 for 1043) isn't rounding: no smaller ask.
        precondition(StackFrames.steppedDown(asked: CGSize(width: 1193, height: 1043), obtained: CGSize(width: 1193, height: 1072),
                                             before: CGSize(width: 1193, height: 1072)) == nil)

        // Taking a smaller size inside the usable area first. The user's Edge below the strip, 29 pt under
        // the Dock: it waits at y 40, where it fits, then goes back to y 69 at 1043.
        let edge = CGRect(x: 607, y: 69, width: 1193, height: 1072)
        let below = CGRect(x: 607, y: 69, width: 1193, height: 1043)
        precondition(StackFrames.overflows(edge, usable: usable))
        precondition(StackFrames.stagingOrigin(observed: edge, target: below, usable: usable) == CGPoint(x: 607, y: 40))
        // Terminal at 1104 after the Dock came back: at the top of the usable area.
        let terminal = CGRect(x: 0, y: 69, width: 607, height: 1104)
        precondition(StackFrames.stagingOrigin(observed: terminal, target: CGRect(x: 0, y: 69, width: 607, height: 1043),
                                               usable: usable) == CGPoint(x: 0, y: 39))
        // Pill → Tab bar (or one window → two): a full-height window would reach past if moved down first,
        // so it shrinks where it is (y 39), then moves down.
        let full = CGRect(x: 607, y: 39, width: 1193, height: 1073)
        precondition(StackFrames.stagingOrigin(observed: full, target: below, usable: usable) == CGPoint(x: 607, y: 39))
        // Nothing to stage: already there, back up to the full zone, a target that itself reaches past, or the
        // Dock hidden (usable to 1169), where the window grows in place.
        precondition(StackFrames.stagingOrigin(observed: below, target: below, usable: usable) == nil)
        precondition(StackFrames.stagingOrigin(observed: below, target: full, usable: usable) == nil)
        precondition(StackFrames.stagingOrigin(observed: full, target: terminal, usable: usable) == nil)
        // A window that is larger than the room it has gets its size inside all the same, then it goes down.
        let tall = CGRect(x: 900, y: 577, width: 900, height: 600)
        precondition(StackFrames.insideOrigin(from: full.size, to: tall, usable: usable) == CGPoint(x: 607, y: 39))
        precondition(StackFrames.insideOrigin(from: CGSize(width: 600, height: 500), to: tall, usable: usable) == CGPoint(x: 900, y: 512))
        precondition(StackFrames.insideOrigin(from: CGSize(width: 600, height: 500), to: below, usable: usable) == below.origin)
        let hidden = CGRect(x: 0, y: 39, width: 1800, height: 1130)
        precondition(StackFrames.stagingOrigin(observed: CGRect(x: 0, y: 69, width: 607, height: 1043),
                                               target: CGRect(x: 0, y: 69, width: 607, height: 1100), usable: hidden) == nil)

    }

    static func checkTabLift() {
        let press = CGPoint(x: 1100, y: 52)

        // An app entry (a tab bar tab or a pill cell): under 24 pt is a click, in any direction.
        var entry = TabLiftGesture(source: .entry, press: press)
        precondition(entry.update(pointer: CGPoint(x: 1110, y: 60)) == .pending)
        precondition(entry.update(pointer: CGPoint(x: 1123.9, y: 52)) == .pending)
        precondition(entry.release == .click)
        // 24 pt lifts; the pill never moves first, and with no tab bar or pill
        // to drag back to, a lift stays a lift back over the press point.
        precondition(entry.update(pointer: CGPoint(x: 1124, y: 52)) == .lifted)
        precondition(entry.update(pointer: press) == .lifted)
        precondition(entry.release == .drop)
        var down = TabLiftGesture(source: .entry, press: press)
        precondition(down.update(pointer: CGPoint(x: 1100, y: 76)) == .lifted)
        var diagonal = TabLiftGesture(source: .entry, press: press)
        precondition(diagonal.update(pointer: CGPoint(x: 1116, y: 68)) == .pending)     // 22.6 pt
        precondition(diagonal.update(pointer: CGPoint(x: 1117, y: 69)) == .lifted)      // 24.04 pt

        // The grip (buttons, edges, padding): 4 pt moves the pill, which then never lifts, however far.
        var grip = TabLiftGesture(source: .grip, press: press)
        precondition(grip.update(pointer: CGPoint(x: 1102, y: 53)) == .pending)
        precondition(grip.update(pointer: CGPoint(x: 1104, y: 52)) == .movingPill)
        precondition(grip.update(pointer: CGPoint(x: -500, y: 3000)) == .movingPill)
        precondition(grip.release == .pillMoved)
        // A click on a button (no movement, or a twitch under 4 pt) stays a click.
        var button = TabLiftGesture(source: .grip, press: press)
        precondition(button.release == .click)
        precondition(button.update(pointer: CGPoint(x: 1101, y: 54)) == .pending)
        precondition(button.release == .click)

        // The pill's end without the buttons: 3 % of its length, at least 8 pt, moves the pill even over an
        // icon's cell. Past it the cell lifts; padding and buttons are the grip anyway.
        precondition(TabLiftGesture.endGrip(length: 128) == 8)              // a short, collapsed pill
        precondition(TabLiftGesture.endGrip(length: 600) == 18)
        precondition(TabLiftGesture.pillSource(along: 7.9, length: 128, onEntry: true) == .grip)
        precondition(TabLiftGesture.pillSource(along: 8, length: 128, onEntry: true) == .entry)
        precondition(TabLiftGesture.pillSource(along: 17.9, length: 600, onEntry: true) == .grip)
        precondition(TabLiftGesture.pillSource(along: 18, length: 600, onEntry: true) == .entry)
        precondition(TabLiftGesture.pillSource(along: 300, length: 600, onEntry: true) == .entry)
        precondition(TabLiftGesture.pillSource(along: 300, length: 600, onEntry: false) == .grip)
        precondition(TabLiftGesture.pillSource(along: 0, length: 600, onEntry: false) == .grip)
        // A finger's grip is a finger wide: 35 pt in on the first app still moves the pill, 36 pt lifts the app.
        precondition(TabLiftGesture.pillSource(along: 35, length: 536, onEntry: true, minimumGrip: TouchPill.target) == .grip)
        precondition(TabLiftGesture.pillSource(along: 36, length: 536, onEntry: true, minimumGrip: TouchPill.target) == .entry)
        precondition(TabLiftGesture.pillSource(along: 20, length: 536, onEntry: true) == .entry)
        // On an open pill it leaves the first app at least three quarters of its room, so that one can be pulled out too: an
        // upright pill's rows are hardly higher than a finger is wide.
        for (step, open, grip) in [(CGFloat(30), false, CGFloat(36)), (44, false, 36), (44, true, 11), (34, true, 8.5), (176, true, 36), (60, true, 15)] {
            precondition(TouchPill.endGrip(step: step, open: open) == grip)
        }
        for vertical in [false, true] { for count in [2, 5, 10] { for scale: CGFloat in [0.6, 1, 1.35] { for touch: CGFloat in [0, 1] {
            let metrics = TouchPill.metrics(scale: scale, expansion: 1, touch: touch)
            let size = vertical ? CGSize(width: metrics.tab + 8 * scale, height: min(700, CGFloat(count) * metrics.row + metrics.controls(vertical: true) + 8 * scale))
                : CGSize(width: min(700, CGFloat(count) * metrics.tab + metrics.controls(vertical: false) + 8 * scale), height: metrics.row)
            let tabs = TouchPill.tabs(in: size, vertical: vertical, count: count, metrics: metrics, scale: scale)
            for index in 0..<count {
                let middle = tabs.start + tabs.step * (CGFloat(index) + 0.5)
                precondition(TabLiftGesture.pillSource(along: middle, length: vertical ? size.height : size.width, onEntry: true,
                                                       minimumGrip: TouchPill.endGrip(step: tabs.step, open: true)) == .entry)
            }
        } } } }
        var endGrip = TabLiftGesture(source: TabLiftGesture.pillSource(along: 3, length: 400, onEntry: true), press: press)
        precondition(endGrip.update(pointer: CGPoint(x: 1100, y: 100)) == .movingPill)

        // Escape cancels a lift, a pending press and a pill move; nothing happens on release and later
        // movement doesn't start anything.
        for source in [TabLiftGesture.Source.entry, .grip] {
            for travel: CGFloat in [0, 10, 40] {
                var cancelled = TabLiftGesture(source: source, press: press)
                cancelled.update(pointer: CGPoint(x: press.x + travel, y: press.y))
                cancelled.cancel()
                precondition(cancelled.update(pointer: CGPoint(x: 2000, y: 2000)) == .cancelled)
                precondition(cancelled.release == .nothing)
            }
        }

        // Dragging a lifted entry back over its tab bar or pill (6 pt around it counts) undoes the lift.
        let bar = CGRect(x: 1000, y: 40, width: 600, height: 30)
        var back = TabLiftGesture(source: .entry, press: press, home: bar)
        precondition(back.update(pointer: CGPoint(x: 1100, y: 120)) == .lifted)
        precondition(back.update(pointer: CGPoint(x: 1300, y: 300)) == .lifted)
        precondition(back.update(pointer: CGPoint(x: 1300, y: 75.9)) == .docked)    // inside the tolerance
        precondition(back.release == .nothing)                                       // not a click, nor a drop
        precondition(back.update(pointer: CGPoint(x: 1450, y: 55)) == .docked)       // sliding along the bar
        // Out again: 24 pt past the last point over the bar lifts it again.
        precondition(back.update(pointer: CGPoint(x: 1450, y: 78.9)) == .docked)    // outside, 23.9 pt
        precondition(back.update(pointer: CGPoint(x: 1450, y: 79)) == .lifted)       // 24 pt
        precondition(back.release == .drop)
        precondition(back.update(pointer: CGPoint(x: 1450, y: 50)) == .docked)       // and back once more
        // A pull along the bar lifts as before; it docks only once it has been outside the bar.
        var along = TabLiftGesture(source: .entry, press: press, home: bar)
        precondition(along.update(pointer: CGPoint(x: 1130, y: 52)) == .lifted)
        precondition(along.update(pointer: CGPoint(x: 1200, y: 60)) == .lifted)
        precondition(along.update(pointer: CGPoint(x: 1200, y: 200)) == .lifted)
        precondition(along.update(pointer: CGPoint(x: 1200, y: 60)) == .docked)
        // Escape while out stays cancelled even back over the bar.
        var escaped = TabLiftGesture(source: .entry, press: press, home: bar)
        escaped.update(pointer: CGPoint(x: 1100, y: 200))
        escaped.cancel()
        precondition(escaped.update(pointer: CGPoint(x: 1100, y: 52)) == .cancelled)
        // The grip moves the pill wherever it goes, over its old place too.
        var gripHome = TabLiftGesture(source: .grip, press: press, home: bar)
        precondition(gripHome.update(pointer: CGPoint(x: 1100, y: 200)) == .movingPill)
        precondition(gripHome.update(pointer: press) == .movingPill)
        precondition(gripHome.release == .pillMoved)

        // Where the drop goes. Another zone (or a span, or another display's zone) takes it, however near the tabs.
        let source = ZoneID(display: "a", key: "left")
        func drop(_ target: ZoneID?, home: Bool = false, loose: Bool = true, line: Bool = false, command: Bool = false) -> TabLiftGesture.Drop<ZoneID> {
            TabLiftGesture.drop(over: target, ownsTarget: target == source, isHome: home, isLoose: loose, isOnLine: line, isSpanning: command)
        }
        for target in [ZoneID(display: "a", key: "right"), ZoneID(display: "a", keys: ["left", "right"]), ZoneID(display: "b", key: "left")] {
            for loose in [false, true] { for command in [false, true] { precondition(drop(target, loose: loose, command: command) == .zone(target)) } }
        }
        // Its own zone: it floats once it is pulled away from its tabs, and goes back near them.
        precondition(drop(source) == .floating && drop(source, loose: false) == .home)
        // Back over its tabs, or where there is no zone, nothing happens.
        for target in [source, ZoneID(display: "a", key: "right"), nil] { precondition(drop(target, home: true, line: true) == .home) }
        precondition(drop(nil) == .home)
        // On a line between zones it floats, whichever zone that is in. In its own zone only away from its tabs, as everywhere:
        // a pill can lie right beside a line.
        for target in [source, ZoneID(display: "a", key: "right")] { precondition(drop(target, line: true) == .floating) }
        precondition(drop(ZoneID(display: "a", key: "right"), loose: false, line: true) == .floating)
        precondition(drop(source, loose: false, line: true) == .home)
        // Not while ⌘ picks several zones.
        precondition(drop(source, command: true) == .home)
        precondition(drop(ZoneID(display: "a", key: "right"), line: true, command: true) == .zone(ZoneID(display: "a", key: "right")))

        // How far that is, measured from the tab bar or pill in every direction: 24 pt, 36 for a finger. Once loose it takes
        // 8 pt less to stay so.
        let lifted = TabLiftGesture(source: .entry, press: press, home: bar)
        for (point, distance) in [(CGPoint(x: 1100, y: 52), 0.0), (CGPoint(x: 1300, y: 94), 24), (CGPoint(x: 1300, y: 10), 30), (CGPoint(x: 960, y: 55), 40),
                                  (CGPoint(x: 1630, y: 110), 50)] {
            precondition(abs(lifted.distanceFromHome(point) - distance) < 0.001)
        }
        precondition(TabLiftGesture(source: .entry, press: press).distanceFromHome(CGPoint(x: 1100, y: 100)) == 24)
        for (distance, was, finger, loose) in [(23.9, false, false, false), (24, false, false, true), (16, true, false, true), (15.9, true, false, false),
                                               (35.9, false, true, false), (36, false, true, true), (28, true, true, true), (27.9, true, true, false)] {
            precondition(TabLiftGesture.isLoose(distance: distance, wasLoose: was, byFinger: finger) == loose)
        }
        // From the middle of a tab that is a pull of 39 pt straight down. Whatever a hand does around a click inside 24 pt of
        // the press never even lifts it.
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<2_000 {
            let start = CGPoint(x: .random(in: bar.minX...bar.maxX, using: &generator), y: .random(in: bar.minY...bar.maxY, using: &generator))
            var click = TabLiftGesture(source: .entry, press: start, home: bar)
            for _ in 0..<20 {
                let angle = CGFloat.random(in: 0...(2 * .pi), using: &generator), reach = CGFloat.random(in: 0..<23.9, using: &generator)
                precondition(click.update(pointer: CGPoint(x: start.x + reach * cos(angle), y: start.y + reach * sin(angle))) == .pending)
            }
            precondition(click.release == .click)
        }

        // Close to a line between zones, a drop frees the window. Four Quarters on a 1600×1000 area at (0, 25).
        let usable = CGRect(x: 0, y: 25, width: 1600, height: 1000)
        let quarters = WindowLayout.quarters.geometry(in: usable).zones.map(\.frame)
        func near(_ x: CGFloat, _ y: CGFloat, band: CGFloat = TabLiftGesture.boundaryBand) -> Bool {
            TabLiftGesture.isNearZoneBoundary(CGPoint(x: x, y: y), zones: quarters, usable: usable, band: band)
        }
        precondition(near(800, 300) && near(790, 300) && near(812, 300))     // the vertical line, either side
        precondition(!near(755, 300) && !near(845, 300))                     // past the band
        precondition(near(400, 525) && near(400, 510) && near(400, 545))     // the horizontal line
        precondition(near(805, 520) && near(780, 540))                       // where the lines cross
        precondition(!near(400, 300) && !near(1200, 800))                    // inside a zone
        precondition(!near(5, 300) && !near(1595, 300) && !near(400, 30) && !near(400, 1020))  // the display's edges
        precondition(near(762, 300) && !near(758, 300) && near(758, 300, band: TabLiftGesture.boundaryBandByFinger))
        precondition(!near(2000, 300))                                       // off the display
        // One zone: no lines at all.
        let full = WindowLayout.fullScreen.geometry(in: usable).zones.map(\.frame)
        precondition(!TabLiftGesture.isNearZoneBoundary(CGPoint(x: 800, y: 525), zones: full, usable: usable, band: 24))
        // The lines themselves, whole: the vertical one runs the display's height (two zones' edges on each side).
        func lines(_ x: CGFloat, _ y: CGFloat) -> [TabLiftGesture.ZoneBoundary] {
            TabLiftGesture.zoneBoundaries(near: CGPoint(x: x, y: y), zones: quarters, usable: usable, band: TabLiftGesture.boundaryBand)
        }
        precondition(lines(790, 300) == [.init(vertical: true, position: 800, start: 25, end: 1025)])
        precondition(lines(1200, 540) == [.init(vertical: false, position: 525, start: 0, end: 1600)])
        precondition(lines(805, 520).count == 2 && lines(400, 300).isEmpty)
        // Left half whole, right half split: the horizontal line runs across the right half only.
        let mixed = [CGRect(x: 0, y: 25, width: 800, height: 1000), CGRect(x: 800, y: 25, width: 800, height: 500),
                     CGRect(x: 800, y: 525, width: 800, height: 500)]
        precondition(TabLiftGesture.zoneBoundaries(near: CGPoint(x: 1200, y: 530), zones: mixed, usable: usable, band: 27)
                     == [.init(vertical: false, position: 525, start: 800, end: 1600)])
        precondition(TabLiftGesture.zoneBoundaries(near: CGPoint(x: 790, y: 900), zones: mixed, usable: usable, band: 27)
                     == [.init(vertical: true, position: 800, start: 25, end: 1025)])
        // A narrow zone keeps most of itself: the band is at most 20 % of its width.
        let narrow = [CGRect(x: 0, y: 0, width: 100, height: 500), CGRect(x: 100, y: 0, width: 900, height: 500)]
        let area = CGRect(x: 0, y: 0, width: 1000, height: 500)
        precondition(TabLiftGesture.isNearZoneBoundary(CGPoint(x: 90, y: 250), zones: narrow, usable: area, band: 24))
        precondition(!TabLiftGesture.isNearZoneBoundary(CGPoint(x: 78, y: 250), zones: narrow, usable: area, band: 24))
        precondition(TabLiftGesture.isNearZoneBoundary(CGPoint(x: 120, y: 250), zones: narrow, usable: area, band: 24))

        // Where a window floats: centred on the drop, kept on the display, never bigger than it.
        func floating(_ width: CGFloat, _ height: CGFloat, _ x: CGFloat, _ y: CGFloat, leaving zone: CGRect? = quarters[0]) -> CGRect {
            TabLiftGesture.floatingFrame(size: CGSize(width: width, height: height), at: CGPoint(x: x, y: y), leaving: zone, in: usable)
        }
        precondition(floating(600, 400, 800, 525) == CGRect(x: 500, y: 325, width: 600, height: 400))
        precondition(floating(600, 400, 1590, 30) == CGRect(x: 1000, y: 25, width: 600, height: 400))
        precondition(floating(2000, 1200, 800, 525, leaving: nil) == usable)
        // One that only knows its zone's size gets three quarters of it, or it would lie where it was and join again. In Tab
        // bar style that size is a strip shorter, and an app that sizes in steps is a little shorter still.
        for (width, height) in [(CGFloat(800), CGFloat(500)), (800, 470), (780, 450)] {
            let frame = floating(width, height, 400, 270)
            precondition(frame.size == CGSize(width: 600, height: 375))
            for zone in quarters + [usable] { for style in StackStyle.allCases { precondition(!StackFrames.matchesZone(frame, zone: zone, style: style)) } }
        }
        // A narrow or low window of its own stays as it is, also one larger than its zone in one direction.
        precondition(floating(800, 300, 400, 270).size == CGSize(width: 800, height: 300))
        precondition(floating(500, 900, 400, 270).size == CGSize(width: 500, height: 900))
    }

    /// The two old app lists merge into one, exactly: the user's own lists as of December 2026.
    static func checkAppExceptionMigration() {
        let apps = Data(#"[{"bundleID":"tv.parsec.www","rule":"snapping","name":"Parsec"}]"#.utf8)
        let pointer = Data(#"[{"name":"Parsec","bundleID":"tv.parsec.www"},{"name":"Adobe Photoshop 2026","bundleID":"com.adobe.Photoshop"},{"name":"Adobe Premiere Pro 2026","bundleID":"com.adobe.PremierePro.26"},{"name":"Audacity 4","bundleID":"org.audacityteam.audacity4"}]"#.utf8)
        let merged = AppExceptionStore.merged(appExclusions: apps, pointerExclusions: pointer)
        precondition(merged == [
            AppException(bundleID: "tv.parsec.www", name: "Parsec", noSnapping: true, noAutoJoin: true, noPointer: true),
            AppException(bundleID: "com.adobe.Photoshop", name: "Adobe Photoshop 2026", noPointer: true),
            AppException(bundleID: "com.adobe.PremierePro.26", name: "Adobe Premiere Pro 2026", noPointer: true),
            AppException(bundleID: "org.audacityteam.audacity4", name: "Audacity 4", noPointer: true),
        ])
        // The other rules: no automatic stacking only, and the oldest format's pointer rule. Nothing stored: empty.
        let older = Data(#"[{"bundleID":"a","rule":"autoJoin","name":"A"},{"bundleID":"b","rule":"pointerGestures","name":"B"}]"#.utf8)
        precondition(AppExceptionStore.merged(appExclusions: older, pointerExclusions: nil) == [
            AppException(bundleID: "a", name: "A", noAutoJoin: true), AppException(bundleID: "b", name: "B", noPointer: true)])
        precondition(AppExceptionStore.merged(appExclusions: nil, pointerExclusions: Data("garbage".utf8)).isEmpty)
        // An app never snapped is never auto-joined either; no snapping says nothing about moving from anywhere.
        let snapOnly = AppException(bundleID: "c", name: "C", noSnapping: true)
        precondition(snapOnly.excludes(.autoJoin) && snapOnly.excludes(.snapping) && !snapOnly.excludes(.pointer))
    }

    static func checkAudioOwners() {
        // Edge (pid 10) plays from its audio helper (pid 13), a child of a child; Claude (20) plays from a
        // helper whose parent is launchd but whose bundle identifier starts with Claude's; Music (30)
        // plays itself; a stray process (40) of an app without tabs plays too.
        let apps: [Int32: String?] = [10: "com.microsoft.edgemac", 20: "com.anthropic.claudefordesktop",
                                      30: "com.apple.Music", 50: "com.microsoft.edgemac.beta"]
        let parents: [Int32: Int32] = [13: 12, 12: 10, 10: 1, 21: 1, 30: 1, 40: 1]
        func parent(_ pid: Int32) -> Int32? { parents[pid] }
        let processes = [
            AudioOwners.Process(pid: 13, bundleID: "com.microsoft.edgemac.helper", isPlaying: true),
            AudioOwners.Process(pid: 21, bundleID: "com.anthropic.claudefordesktop.helper", isPlaying: true),
            AudioOwners.Process(pid: 30, bundleID: "com.apple.Music", isPlaying: true),
            AudioOwners.Process(pid: 40, bundleID: "com.example.other", isPlaying: true),
            AudioOwners.Process(pid: 50, bundleID: "com.microsoft.edgemac.beta", isPlaying: false),
        ]
        precondition(AudioOwners.playingApps(processes, apps: apps, parent: parent) == [10, 20, 30])
        // Not playing: nothing.
        precondition(AudioOwners.playingApps(processes.map { .init(pid: $0.pid, bundleID: $0.bundleID, isPlaying: false) },
                                             apps: apps, parent: parent).isEmpty)
        // The longest matching identifier wins: a helper of the beta goes to the beta, not to Edge.
        precondition(AudioOwners.owner(of: .init(pid: 60, bundleID: "com.microsoft.edgemac.beta.helper", isPlaying: true),
                                       apps: apps, parent: parent) == 50)
        // A prefix must end at a dot: "com.apple.Musical" isn't Music's.
        precondition(AudioOwners.owner(of: .init(pid: 61, bundleID: "com.apple.Musical", isPlaying: true),
                                       apps: apps, parent: parent) == nil)
        // A parent loop or launchd stops the walk.
        precondition(AudioOwners.owner(of: .init(pid: 70, bundleID: nil, isPlaying: true), apps: apps,
                                       parent: { $0 == 70 ? 71 : 70 }) == nil)
    }

    /// The tabs sit just above the selected window while it is in its zone; once it is maximized (by ⌃⌥↩, the
    /// green button, a double-click or a drag), elsewhere, or gone from the stack, they sit above the front-most
    /// member still in its zone, so the maximized window covers them. The user's case on December 3: Finder
    /// maximized from "right" (selected), with two Claude windows (one app, one frame) in the same stack.
    static func checkTabAnchor() {
        let zone = CGRect(x: 703, y: 69, width: 1097, height: 1043), full = CGRect(x: 0, y: 39, width: 1800, height: 1072)
        let finder = WindowID(), landing = WindowID(), research = WindowID()
        func stack(selected: WindowID?, finderResized: Bool, finderIn: Bool = true) -> StackCover.Stack {
            StackCover.Stack(selected: selected, members: (finderIn ? [StackCover.Member(id: finder, pid: 699, frame: zone, isResized: finderResized)] : [])
                             + [.init(id: landing, pid: 97560, frame: zone), .init(id: research, pid: 97560, frame: zone)])
        }
        // In its zone and selected: the tabs sit above it, and a switch may end.
        let inZone: [(pid: Int32, frame: CGRect, number: UInt32)] = [(699, zone, 10), (97560, zone, 20), (97560, zone, 21)]
        precondition(StackCover.tabAnchor(stack(selected: finder, finderResized: false), onScreen: inZone)
                     == .init(number: 10, isSelection: true))
        // Maximized (out of rotation, or not yet reconciled: its frame alone tells): above the front Claude window
        // behind it, which the maximized window covers. Two windows of one app at one frame are no obstacle.
        let maximized: [(pid: Int32, frame: CGRect, number: UInt32)] = [(699, full, 10), (97560, zone, 20), (97560, zone, 21)]
        for resized in [true, false] {
            precondition(StackCover.tabAnchor(stack(selected: finder, finderResized: resized), onScreen: maximized)
                         == .init(number: 20, isSelection: false))
        }
        // Zoomed with the green button to a frame that only differs a little from the zone is still not in it.
        let zoomed: [(pid: Int32, frame: CGRect, number: UInt32)] = [(699, CGRect(x: 661, y: 68, width: 1139, height: 1072), 10), (97560, zone, 20)]
        precondition(StackCover.tabAnchor(stack(selected: finder, finderResized: true), onScreen: zoomed)?.number == 20)
        // Restored (out of the stack) and maximized again: the selection is gone, the tabs sit above Claude.
        precondition(StackCover.tabAnchor(stack(selected: nil, finderResized: false, finderIn: false), onScreen: maximized)
                     == .init(number: 20, isSelection: false))
        // Back in its zone: above it again.
        precondition(StackCover.tabAnchor(stack(selected: finder, finderResized: false), onScreen: inZone)?.number == 10)
        // A few points off (an app's own rounding) still counts as in its zone.
        let nudged: [(pid: Int32, frame: CGRect, number: UInt32)] = [(699, zone.offsetBy(dx: 3, dy: 0), 10), (97560, zone, 20)]
        precondition(StackCover.tabAnchor(stack(selected: finder, finderResized: false), onScreen: nudged)?.number == 10)
        // No member in its zone on screen: no anchor.
        precondition(StackCover.tabAnchor(stack(selected: finder, finderResized: true), onScreen: [(699, full, 10)]) == nil)
    }

    /// The user's case on December 3: Split Below in the left zone (0,39 703x1073 → upper "left" 0,39 703x536 and
    /// lower "new" 0,575 703x537), the split-off window dragged by its title bar back up into the upper half (which
    /// frees it), then Merge Zones. That window lies in the merged zone and rejoins its stack.
    static func checkMergeRejoin() {
        let merged = CGRect(x: 0, y: 39, width: 703, height: 1073)
        let draggedBack = CGRect(x: 0, y: 137, width: 703, height: 537)
        precondition(StackFrames.rejoinsMerge(left: ["new"], merged: ["left", "new"], frame: draggedBack, mergedFrame: merged, age: 8))
        // Dragged out of the upper half instead, and still in the area: the same.
        precondition(StackFrames.rejoinsMerge(left: ["left"], merged: ["left", "new"], frame: draggedBack, mergedFrame: merged, age: 8))
        // Dragged into the right zone: left alone.
        let elsewhere = CGRect(x: 760, y: 200, width: 703, height: 537)
        precondition(!StackFrames.rejoinsMerge(left: ["new"], merged: ["left", "new"], frame: elsewhere, mergedFrame: merged, age: 8))
        // Mostly over the line into the right zone (less than 70 % inside): left alone.
        let straddling = CGRect(x: 300, y: 200, width: 703, height: 537)
        precondition(!StackFrames.rejoinsMerge(left: ["new"], merged: ["left", "new"], frame: straddling, mergedFrame: merged, age: 8))
        // Dragged out of a zone this merge doesn't take in (the right zone), even if it now lies inside: left alone.
        precondition(!StackFrames.rejoinsMerge(left: ["right"], merged: ["left", "new"], frame: draggedBack, mergedFrame: merged, age: 8))
        // Long ago: left alone.
        precondition(!StackFrames.rejoinsMerge(left: ["new"], merged: ["left", "new"], frame: draggedBack, mergedFrame: merged,
                                               age: StackFrames.rejoinLimit + 1))
        // A window of a merged span (two keys) that both lie in the merge.
        precondition(StackFrames.rejoinsMerge(left: ["left", "new"], merged: ["left", "new", "third"], frame: draggedBack,
                                              mergedFrame: merged, age: 1))
    }

    /// The user's case on December 3: a click on Merge Zones in a tab's menu, over a test window.
    /// The click chose the menu item; taking it for a title-bar press on the window below started a drag, and
    /// the merge's windows stayed where they were while it lasted.
    static func checkPressTarget() {
        let own: Int32 = 500, app: Int32 = 77
        let window = TitleBarDrag.ServerWindow(number: 10, pid: app, frame: CGRect(x: 0, y: 69, width: 1080, height: 506), layer: 0)
        let menu = TitleBarDrag.ServerWindow(number: 20, pid: own, frame: CGRect(x: 182, y: 50, width: 240, height: 180), layer: 101)
        let point = CGPoint(x: 242, y: 123)
        // On the menu: no window under it is pressed. Another app's menu is the same.
        precondition(TitleBarDrag.pressTarget(at: point, in: [menu, window], own: own) == nil)
        let otherMenu = TitleBarDrag.ServerWindow(number: 21, pid: 900, frame: menu.frame, layer: 101)
        precondition(TitleBarDrag.pressTarget(at: point, in: [otherMenu, window], own: own) == nil)
        // Beside the menu: the window is pressed, as before.
        precondition(TitleBarDrag.pressTarget(at: CGPoint(x: 600, y: 80), in: [menu, window], own: own) == window)
        // Multisway's click-through panels below menu level (a pill's area, the touch layer, the zone preview) are
        // looked through; its own ordinary windows (a tab bar) are pressed on, not through.
        let pillArea = TitleBarDrag.ServerWindow(number: 30, pid: own, frame: CGRect(x: 0, y: 39, width: 1080, height: 1073), layer: 3)
        precondition(TitleBarDrag.pressTarget(at: point, in: [pillArea, window], own: own) == window)
        let tabBar = TitleBarDrag.ServerWindow(number: 31, pid: own, frame: CGRect(x: 0, y: 39, width: 1080, height: 46), layer: 0)
        precondition(TitleBarDrag.pressTarget(at: CGPoint(x: 300, y: 60), in: [tabBar, window], own: own) == nil)
        // An invisible window is looked through.
        var invisible = menu
        invisible.alpha = 0
        precondition(TitleBarDrag.pressTarget(at: point, in: [invisible, window], own: own) == window)
        // The user's main display on December 22: Skydive's click-through window over all of it at layer 102, its two
        // small panels at 104, Claude below. By layers alone nothing is pressed (the bug); macOS says what is.
        let claude = TitleBarDrag.ServerWindow(number: 40, pid: 30781, frame: CGRect(x: 0, y: 30, width: 2880, height: 1533), layer: 0)
        let veil = TitleBarDrag.ServerWindow(number: 41, pid: 95109, frame: CGRect(x: 0, y: 0, width: 2880, height: 1620), layer: 102)
        let panel = TitleBarDrag.ServerWindow(number: 42, pid: 95109, frame: CGRect(x: 1186, y: 2, width: 509, height: 116), layer: 104)
        precondition(TitleBarDrag.pressTarget(at: CGPoint(x: 63, y: 49), in: [panel, veil, claude], own: own) == nil)
        precondition(TitleBarDrag.pressTarget(hit: claude, own: own) == claude)
        // Its panel takes clicks, and so does a menu under the overlay: the window below isn't pressed.
        precondition(TitleBarDrag.pressTarget(hit: panel, own: own) == nil)
        precondition(TitleBarDrag.pressTarget(hit: menu, own: own) == nil && TitleBarDrag.pressTarget(hit: otherMenu, own: own) == nil)
        // Multisway's own tab bar, or its touch layer while it takes input.
        precondition(TitleBarDrag.pressTarget(hit: tabBar, own: own) == nil && TitleBarDrag.pressTarget(hit: pillArea, own: own) == nil)
        // Nothing there.
        precondition(TitleBarDrag.pressTarget(at: CGPoint(x: 1500, y: 900), in: [menu, window], own: own) == nil)
    }

    /// The user's right zone on December 3 (703,39 1097x1073, Tab bar style) with Spotify, whose minimum width
    /// is 1168: it already keeps its own width there, so Split Below (which keeps the width) stays available.
    /// Split Right halves the width, which it can't take.
    static func checkSplitBlocks() {
        let spotify = CGSize(width: 1168, height: 400)
        let upperHalf = CGRect(x: 703, y: 69, width: 1097, height: 506), leftHalf = CGRect(x: 703, y: 69, width: 548, height: 1043)
        precondition(!ZoneSplitSide.below.blocks(minimum: spotify, in: upperHalf))
        precondition(ZoneSplitSide.right.blocks(minimum: spotify, in: leftHalf))
        // A window that can't be shorter than 600 pt: Split Below is refused, Split Right isn't.
        let tall = CGSize(width: 300, height: 600)
        precondition(ZoneSplitSide.below.blocks(minimum: tall, in: upperHalf))
        precondition(!ZoneSplitSide.right.blocks(minimum: tall, in: leftHalf))
        // Within 2 pt (an app's rounding) still fits.
        precondition(!ZoneSplitSide.below.blocks(minimum: CGSize(width: 0, height: 508), in: upperHalf))
    }

    /// The selected window is dragged out of its stack: the tab of the window that shows then is marked, not
    /// simply the next tab.
    static func checkMemberBehind() {
        let zone = CGRect(x: 0, y: 30, width: 700, height: 800), full = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let safari = WindowID(), notes = WindowID(), mail = WindowID(), mail2 = WindowID()
        func stack(_ members: [StackCover.Member]) -> StackCover.Stack { .init(selected: safari, members: members) }
        let all: [StackCover.Member] = [.init(id: safari, pid: 1, frame: zone), .init(id: notes, pid: 2, frame: zone), .init(id: mail, pid: 3, frame: zone)]
        // Mail was used before Safari, so it lies behind it, though Notes is the next tab.
        precondition(StackCover.memberBehind(safari, in: stack(all), onScreen: [(1, zone), (3, zone), (2, zone)], next: notes) == mail)
        precondition(StackCover.memberBehind(safari, in: stack(all), onScreen: [(1, zone), (2, zone), (3, zone)], next: notes) == notes)
        // Other windows in front don't count, nor does a member that was maximized or taken elsewhere.
        precondition(StackCover.memberBehind(safari, in: stack(all), onScreen: [(9, full), (1, zone), (9, zone), (3, zone)], next: notes) == mail)
        var away = all
        away[2].isResized = true
        precondition(StackCover.memberBehind(safari, in: stack(away), onScreen: [(1, zone), (3, zone), (2, zone)], next: notes) == notes)
        // Another window of the same app at the same frame is not the one leaving.
        let twins: [StackCover.Member] = [.init(id: safari, pid: 1, frame: zone), .init(id: notes, pid: 2, frame: zone), .init(id: mail, pid: 1, frame: zone)]
        precondition(StackCover.memberBehind(safari, in: stack(twins), onScreen: [(1, zone), (1, zone), (2, zone)], next: notes) == mail)
        // Two windows of one app behind it look the same: that app says which one is in front. Without an answer it is
        // the next tab if it is one of them.
        let pair: [StackCover.Member] = [.init(id: safari, pid: 1, frame: zone), .init(id: mail, pid: 3, frame: zone), .init(id: mail2, pid: 3, frame: zone)]
        let behind: [(pid: Int32, frame: CGRect)] = [(1, zone), (3, zone), (3, zone)]
        precondition(StackCover.memberBehind(safari, in: stack(pair), onScreen: behind, next: mail2) == mail2)
        precondition(StackCover.memberBehind(safari, in: stack(pair), onScreen: behind, next: mail2) { $0 == 3 ? mail : nil } == mail)
        precondition(StackCover.memberBehind(safari, in: stack(pair), onScreen: behind, next: mail2) { _ in notes } == mail2)
        // It is asked only then.
        precondition(StackCover.memberBehind(safari, in: stack(all), onScreen: [(1, zone), (3, zone)], next: notes) { _ in preconditionFailure() } == mail)
        // Nothing else on screen (another Space, hidden), or nothing else in the stack.
        precondition(StackCover.memberBehind(safari, in: stack(all), onScreen: [(1, zone)], next: notes) == notes)
        precondition(StackCover.memberBehind(safari, in: stack([all[0]]), onScreen: [(1, zone)], next: nil) == nil)
    }

    static func checkStackCover() {
        // Zone A: Notes (selected, pid 1) in front of a hidden Finder window (pid 2). Zone B: another Finder.
        let zoneA = CGRect(x: 0, y: 30, width: 1504, height: 1604), zoneB = CGRect(x: 1504, y: 30, width: 1504, height: 1604)
        let notes = WindowID(), hiddenFinder = WindowID(), finderB = WindowID()
        let a = StackCover.Stack(selected: notes, members: [.init(id: notes, pid: 1, frame: zoneA),
                                                             .init(id: hiddenFinder, pid: 2, frame: zoneA)])
        let b = StackCover.Stack(selected: finderB, members: [.init(id: finderB, pid: 2, frame: zoneB)])
        // Finder came forward with both its windows: the hidden one is now in front of Notes → raise Notes.
        let finderFront: [(pid: Int32, frame: CGRect)] = [(2, zoneB), (2, zoneA), (1, zoneA)]
        precondition(StackCover.selectionsToRaise([a, b], onScreen: finderFront, activated: 2, focused: finderB) == [notes])
        // Already right: Notes in front of the hidden window.
        let fine: [(pid: Int32, frame: CGRect)] = [(2, zoneB), (1, zoneA), (2, zoneA)]
        precondition(StackCover.selectionsToRaise([a, b], onScreen: fine, activated: 2, focused: finderB).isEmpty)
        // A real switch to the hidden Finder's tab: its window is the focused one, so the stack is left alone.
        precondition(StackCover.selectionsToRaise([a, b], onScreen: finderFront, activated: 2, focused: hiddenFinder).isEmpty)
        // Another app came forward: nothing of Finder's moved.
        precondition(StackCover.selectionsToRaise([a, b], onScreen: finderFront, activated: 3, focused: nil).isEmpty)
        // The selected window is of the activated app itself: nothing to do.
        precondition(StackCover.selectionsToRaise([b], onScreen: finderFront, activated: 2, focused: nil).isEmpty)
        // Out of rotation (resized) windows are ignored, and a selected window that isn't on screen.
        let resized = StackCover.Stack(selected: notes, members: [.init(id: notes, pid: 1, frame: zoneA),
                                                                   .init(id: hiddenFinder, pid: 2, frame: zoneA, isResized: true)])
        precondition(StackCover.selectionsToRaise([resized], onScreen: finderFront, activated: 2, focused: finderB).isEmpty)
        precondition(StackCover.selectionsToRaise([a], onScreen: [(2, zoneA)], activated: 2, focused: finderB).isEmpty)
        // Whether anything of an app could come forward over another app's selection at all: Finder's hidden
        // window behind Notes can; nothing of Notes or of a third app can; a window out of rotation can't.
        precondition(StackCover.atRisk([a, b], activated: 2) && !StackCover.atRisk([a, b], activated: 1))
        precondition(!StackCover.atRisk([a, b], activated: 3) && !StackCover.atRisk([b], activated: 2))
        precondition(!StackCover.atRisk([resized], activated: 2) && !StackCover.atRisk([], activated: 2))
        precondition(!StackCover.atRisk([StackCover.Stack(selected: nil, members: a.members)], activated: 2))
        // Each decision has its reason (for the log).
        precondition(StackCover.decide(a, onScreen: finderFront, activated: 2, focused: finderB) == .raise(notes))
        precondition(StackCover.decide(a, onScreen: fine, activated: 2, focused: finderB) == .alreadyCovered)
        precondition(StackCover.decide(a, onScreen: finderFront, activated: 2, focused: hiddenFinder) == .holdsFocused)
        precondition(StackCover.decide(a, onScreen: finderFront, activated: 3, focused: nil) == .noHiddenWindowOfApp)
        precondition(StackCover.decide(b, onScreen: finderFront, activated: 2, focused: nil) == .selectedIsActivatedApp)
        precondition(StackCover.decide(a, onScreen: [(2, zoneA)], activated: 2, focused: finderB) == .selectedNotOnScreen)
        precondition(StackCover.decide(a, onScreen: [(1, zoneA)], activated: 2, focused: finderB) == .hiddenNotOnScreen)
        precondition(StackCover.reason(a, onScreen: finderFront, activated: 2, focused: finderB).hasSuffix(": raise]"))

        // The visibility check marked the hidden Finder as selected just before Finder's activation was
        // handled: put Notes back, so the pass raises it.
        let adoption = StackCover.Adoption(previous: notes, adopted: hiddenFinder, pid: 2, at: 100)
        precondition(StackCover.selectionToRestore(adoption, current: hiddenFinder, activated: 2, focused: finderB, now: 100.2) == notes)
        // Not when the adopted window is the one the app focused (a real switch), when another app was
        // activated, when the selection has moved on since, or when it is too old.
        precondition(StackCover.selectionToRestore(adoption, current: hiddenFinder, activated: 2, focused: hiddenFinder, now: 100.2) == nil)
        precondition(StackCover.selectionToRestore(adoption, current: hiddenFinder, activated: 1, focused: nil, now: 100.2) == nil)
        precondition(StackCover.selectionToRestore(adoption, current: notes, activated: 2, focused: finderB, now: 100.2) == nil)
        precondition(StackCover.selectionToRestore(adoption, current: hiddenFinder, activated: 2, focused: finderB, now: 101.5) == nil)
        precondition(StackCover.selectionToRestore(nil, current: hiddenFinder, activated: 2, focused: finderB, now: 100.2) == nil)
    }

    static func checkUnconfirmedSwitch() {
        let old = WindowID(), chosen = WindowID(), twin = WindowID()
        // Raised, but the old app kept the focus: the mark must not jump back.
        precondition(UnconfirmedSwitch.keepsMark(on: chosen, front: [chosen], focused: old))
        precondition(UnconfirmedSwitch.keepsMark(on: chosen, front: [chosen], focused: nil))
        // The raise didn't land: the mark follows the focus.
        precondition(!UnconfirmedSwitch.keepsMark(on: chosen, front: [old], focused: old))
        precondition(!UnconfirmedSwitch.keepsMark(on: chosen, front: [], focused: old))
        // Two windows of the chosen app at one frame: the focused one is the one in front.
        precondition(!UnconfirmedSwitch.keepsMark(on: chosen, front: [chosen, twin], focused: twin))
        precondition(UnconfirmedSwitch.keepsMark(on: chosen, front: [chosen, twin], focused: old))
        precondition(UnconfirmedSwitch.keepsMark(on: chosen, front: [chosen, twin], focused: chosen))
        // A kept mark holds only while the chosen window is selected and in front, and the focus hasn't moved.
        let kept = UnconfirmedSwitch(chosen: chosen, focused: old)
        precondition(kept.holds(selected: chosen, front: [chosen], focused: old))
        precondition(!kept.holds(selected: old, front: [chosen], focused: old))
        precondition(!kept.holds(selected: chosen, front: [old], focused: old))
        precondition(!kept.holds(selected: chosen, front: [chosen], focused: twin))
        precondition(!kept.holds(selected: chosen, front: [chosen], focused: nil))
    }

    /// Who ends a switch to app 2 that started with app 1 in front.
    static func checkAbandonedSwitch() {
        var intent = FocusIntent(pid: 2, window: WindowID(), source: .switching, at: 100)
        // App 2 is slow: app 1 is still in front, and the switch goes on. App 3 in front is the user's doing.
        precondition(!intent.isAbandoned(front: 1, origin: 1) && !intent.isAbandoned(front: 2, origin: 1))
        precondition(intent.isAbandoned(front: 3, origin: 1))
        // App 2 was in front, and now app 1 is again: the user went back, and must not be pulled away.
        intent.appCameForward()
        precondition(intent.isAbandoned(front: 1, origin: 1) && !intent.isAbandoned(front: 2, origin: 1))
        // A second switch to the same window (a double-click) isn't ended by the first one's last look.
        let second = FocusIntent(pid: 2, window: intent.window, source: .switching, at: 100.05, generation: 8)
        precondition(second.isPending(intent.window!, generation: 8) && !second.isPending(intent.window!, generation: 7))
        precondition(!second.isPending(WindowID(), generation: 8))
        // Its window has the mark until the switch is confirmed. A click has none to give.
        precondition(intent.pendingSwitch == intent.window)
        intent.confirm(at: 100.1)
        precondition(intent.pendingSwitch == nil)
        precondition(FocusIntent(pid: 2, window: WindowID(), source: .click, at: 100).pendingSwitch == nil)
    }

    static func checkFocusIntent() {
        // Finder (pid 2) has F1 in a stack on one display and F2 hidden in a stack on another, behind Code (pid 1).
        let big = CGRect(x: 0, y: 30, width: 999, height: 1053), mac = CGRect(x: -1800, y: 1070, width: 686, height: 1100)
        let f1 = WindowID(), f2 = WindowID()
        // Multisway switches to F1. While that is under way, Finder's focus on F2 is its own doing: ignored.
        var switching = FocusIntent(pid: 2, window: f1, source: .switching, at: 100)
        precondition(switching.verdict(pid: 2, window: f2, frame: mac, at: 100.02) == .ignore)
        precondition(switching.verdict(pid: 2, window: f2, frame: mac, at: 100.3) == .ignore)
        // The window being switched to is followed, and so is any other app's.
        precondition(switching.verdict(pid: 2, window: f1, frame: big, at: 100.02) == .follow)
        precondition(switching.verdict(pid: 1, window: f2, frame: mac, at: 100.02) == .follow)
        // A switch that never confirms stops counting.
        precondition(switching.verdict(pid: 2, window: f2, frame: mac, at: 101.1) == .follow)
        precondition(!switching.isLive(at: 101.1) && switching.isLive(at: 100.9) && !switching.isLive(at: 99))
        // Confirmed: focus on F2 soon after is held to see whether it lasts; later it is the user's choice.
        switching.confirm(at: 100.18)
        precondition(switching.verdict(pid: 2, window: f2, frame: mac, at: 100.3) == .settle)
        precondition(switching.verdict(pid: 2, window: f2, frame: mac, at: 100.9) == .follow)
        // The first confirmation counts.
        switching.confirm(at: 100.7)
        precondition(switching.confirmed == 100.18)

        // A click on F1: focus on F2 within a second is held; on F1 itself, followed.
        let click = FocusIntent(pid: 2, window: f1, frame: big, source: .click, at: 200)
        precondition(click.verdict(pid: 2, window: f2, frame: mac, at: 200.05) == .settle)
        precondition(click.verdict(pid: 2, window: f1, frame: big, at: 200.05) == .follow)
        precondition(click.verdict(pid: 2, window: f2, frame: mac, at: 201.2) == .follow)
        // A click on a window Multisway can't name: one at the clicked frame is taken as the clicked one.
        let unnamed = FocusIntent(pid: 2, window: nil, frame: big, source: .click, at: 200)
        precondition(unnamed.verdict(pid: 2, window: f1, frame: big.offsetBy(dx: 2, dy: -1), at: 200.05) == .follow)
        precondition(unnamed.verdict(pid: 2, window: f2, frame: mac, at: 200.05) == .settle)
        precondition(unnamed.verdict(pid: 2, window: f2, frame: nil, at: 200.05) == .settle)

        // What a cover pass takes as the focused window: the one meant while focus passes over another.
        let live = FocusIntent(pid: 2, window: f1, source: .switching, at: 100)
        precondition(FocusIntent.coverFocus(live, pid: 2, reported: f2, frame: mac, at: 100.05) == f1)
        precondition(FocusIntent.coverFocus(live, pid: 2, reported: f1, frame: big, at: 100.05) == f1)
        precondition(FocusIntent.coverFocus(live, pid: 2, reported: nil, frame: nil, at: 100.05) == nil)
        precondition(FocusIntent.coverFocus(live, pid: 2, reported: f2, frame: mac, at: 101.5) == f2)
        precondition(FocusIntent.coverFocus(nil, pid: 2, reported: f2, frame: mac, at: 100.05) == f2)
        precondition(FocusIntent.coverFocus(unnamed, pid: 2, reported: f2, frame: mac, at: 200.05) == nil)
        precondition(FocusIntent.coverFocus(click, pid: 2, reported: f2, frame: mac, at: 200.05) == f1)
        // The window to keep on top: only for a switch, while it counts.
        precondition(live.switchTarget(pid: 2, at: 100.05) == f1 && live.switchTarget(pid: 1, at: 100.05) == nil)
        precondition(live.switchTarget(pid: 2, at: 101.5) == nil && click.switchTarget(pid: 2, at: 200.05) == nil)
        // Once the switch is confirmed nothing is pulled back to its window any more.
        precondition(switching.switchTarget(pid: 2, at: 100.5) == nil && switching.switchTarget(pid: 2, at: 100.9) == nil)
        // A click on one of the app's windows after the switch began ends it; one before doesn't.
        precondition(live.isSuperseded(byClickAt: 100.2) && !live.isSuperseded(byClickAt: 99.8) && !click.isSuperseded(byClickAt: 300))

        // With the passing focus set aside, the stack F2 is hidden in is covered again, not left alone.
        let code = WindowID()
        let macStack = StackCover.Stack(selected: code, members: [.init(id: code, pid: 1, frame: mac), .init(id: f2, pid: 2, frame: mac)])
        let cameForward: [(pid: Int32, frame: CGRect)] = [(2, big), (2, mac), (1, mac)]
        precondition(StackCover.decide(macStack, onScreen: cameForward, activated: 2, focused: f2) == .holdsFocused)
        let taken = FocusIntent.coverFocus(live, pid: 2, reported: f2, frame: mac, at: 100.05)
        precondition(StackCover.decide(macStack, onScreen: cameForward, activated: 2, focused: taken) == .raise(code))
    }

    static func checkCombineZones() {
        let bounds = CGRect(x: 0, y: 30, width: 3008, height: 1604)
        // Two single zones: the left one keeps its key and fills the screen.
        let halves = WindowLayout.halves
        let pair = halves.combining(divider: "main")!
        precondition(pair.kept == "left" && pair.removed == ["right"] && pair.layout.root.leaves == ["left"])
        precondition(pair.layout.frame(for: "left", in: bounds) == bounds)
        // Wide Left / Two Right: the divider between the upper and lower right zones combines that pair;
        // the one between zone 1 and the two right zones combines all three (two of them alone wouldn't
        // be a rectangle).
        let three = WindowLayout.threeZones
        let right = three.combining(divider: "right-split")!
        precondition(right.kept == "right" && right.removed == ["lower-right"] && right.layout.root.leaves == ["left", "right"])
        precondition(right.layout.frame(for: "right", in: bounds) == three.frame(for: "right", in: bounds)!
                        .union(three.frame(for: "lower-right", in: bounds)!))
        let all = three.combining(divider: "main")!
        precondition(all.kept == "left" && all.removed == ["right", "lower-right"] && all.layout.root.leaves == ["left"])
        precondition(three.combining(divider: "nowhere") == nil)
        // A tab's Merge finds the divider of its zone and a single partner.
        precondition(three.root.pairSplit(of: "lower-right") == "right-split" && three.root.pairSplit(of: "left") == nil)
        // Split, then combine the new divider: the original layout again.
        guard case .success(let split) = halves.splitting("right", side: .below, newKey: "n", splitID: "s", in: bounds)
        else { preconditionFailure() }
        precondition(split.combining(divider: "s")!.layout == halves)
        // Stacks: the left zone's windows first, then the others; the window that was in front stays selected.
        var stacks = WindowStacks()
        let left = ZoneID(display: "d", key: "left"), upper = ZoneID(display: "d", key: "right"),
            lower = ZoneID(display: "d", key: "lower-right")
        let a = WindowID(), b = WindowID(), c = WindowID(), d = WindowID()
        stacks.place(a, in: left, frame: .zero)
        stacks.place(b, in: left, frame: .zero)
        stacks.place(c, in: lower, frame: .zero)
        stacks.place(d, in: upper, frame: .zero)
        stacks.combine([left, upper, lower], into: left, selecting: c)
        precondition(stacks.members(in: left).map(\.id) == [a, b, d, c] && stacks.selectedWindow(in: left) == c)
        precondition(stacks.occupiedZones == [left])
        // Without a known front window the first zone's selection stays; the target is never lost even
        // when it isn't listed.
        var other = WindowStacks()
        other.place(a, in: upper, frame: .zero)
        other.place(b, in: left, frame: .zero)
        other.combine([upper], into: left, selecting: nil)
        precondition(other.members(in: left).map(\.id) == [b, a] && other.selectedWindow(in: left) == b)
    }

    static func checkZoneSplit() {
        let bounds = CGRect(x: 0, y: 30, width: 1000, height: 800)
        let layout = WindowLayout.threeZones   // left | (right over lower-right)
        precondition(layout.root.leaves == ["left", "right", "lower-right"])
        // Split Right on the left zone: "left" keeps the left half, the new zone takes the right half.
        guard case .success(let split) = layout.splitting("left", side: .right, newKey: "new", splitID: "s",
                                                          in: bounds) else { preconditionFailure() }
        precondition(split.root.leaves == ["left", "new", "right", "lower-right"] && split.isValid)
        let left = layout.frame(for: "left", in: bounds)!
        let keptHalf = split.frame(for: "left", in: bounds)!, newHalf = split.frame(for: "new", in: bounds)!
        precondition(keptHalf.minX == left.minX && keptHalf.width == (left.width / 2).rounded(.down))
        precondition(newHalf.minX == keptHalf.maxX && newHalf.maxX == left.maxX && newHalf.height == left.height)
        precondition(split.frame(for: "right", in: bounds) == layout.frame(for: "right", in: bounds))
        // Split Below keeps the upper half.
        guard case .success(let below) = layout.splitting("left", side: .below, newKey: "new", splitID: "s",
                                                          in: bounds) else { preconditionFailure() }
        precondition(below.frame(for: "left", in: bounds)!.minY == left.minY
                     && below.frame(for: "new", in: bounds)!.maxY == left.maxY)
        // Refusals: a half under 240 pt, an unknown zone, a layout at the zone limit.
        precondition(layout.splitting("right", side: .below, newKey: "n", splitID: "s", in: bounds) == .failure(.tooSmall))
        precondition(layout.splitting("nowhere", side: .right, newKey: "n", splitID: "s", in: bounds) == .failure(.unknownZone))
        var full = WindowLayout.sixGrid
        for index in 0..<2 {
            guard case .success(let more) = full.splitting(full.root.leaves[index], side: .right, newKey: "x\(index)",
                                                           splitID: "sx\(index)", in: CGRect(x: 0, y: 0, width: 6000, height: 4000))
            else { preconditionFailure() }
            full = more
        }
        precondition(full.root.leaves.count == WindowLayout.maximumZones)
        precondition(full.splitting(full.root.leaves[0], side: .below, newKey: "y", splitID: "sy",
                                    in: CGRect(x: 0, y: 0, width: 6000, height: 4000)) == .failure(.tooManyZones))

        // Merging: the new zone's partner is "left"; merging gives the original layout back.
        precondition(split.root.pairSplit(of: "new") == "s" && split.root.pairSplit(of: "left") == "s")
        precondition(layout.root.pairSplit(of: "left") == nil)   // its neighbour is two zones
        let merged = split.combining(divider: "s")!
        precondition(merged.kept == "left" && merged.removed == ["new"] && merged.layout == layout)
    }

    static func checkTabStrip() {
        // Files can be dropped on a tab. A picture out of a web page (a promise, an address and the picture, as Safari and
        // Chrome send it) or a promised file only passes through. Links and text do nothing.
        let picture = ["com.apple.pasteboard.promised-file-url", "com.apple.pasteboard.promised-file-content-type", "public.url", "public.tiff"]
        precondition(TabStrip.content(files: 2, types: ["public.file-url"]) == .files)
        precondition(TabStrip.content(files: 1, types: ["public.file-url", "public.tiff"]) == .files)
        precondition(TabStrip.content(files: 0, types: picture) == .passingThrough)
        precondition(TabStrip.content(files: 0, types: ["public.png"]) == .passingThrough)
        precondition(TabStrip.content(files: 0, types: ["com.apple.NSFilePromiseItemMetaData"]) == .passingThrough)
        precondition(TabStrip.content(files: 0, types: ["public.url", "public.url-name", "public.utf8-plain-text"]) == .nothing)
        precondition(TabStrip.content(files: 0, types: []) == .nothing)
        // The × of a tab: gone from the one being dragged out, whatever the setting, and none comes up on the way.
        precondition(TabStrip.showsClose(always: false, hovered: true, isLifted: false, anyLifted: false))
        precondition(!TabStrip.showsClose(always: false, hovered: false, isLifted: false, anyLifted: false))
        precondition(!TabStrip.showsClose(always: false, hovered: true, isLifted: true, anyLifted: true))
        precondition(!TabStrip.showsClose(always: true, hovered: true, isLifted: true, anyLifted: true))
        precondition(!TabStrip.showsClose(always: false, hovered: true, isLifted: false, anyLifted: true))
        precondition(TabStrip.showsClose(always: true, hovered: false, isLifted: false, anyLifted: true))
        // Three tabs of 100 pt starting at 10.
        precondition(TabStrip.index(at: 9.9, start: 10, step: 100, count: 3) == nil)
        precondition(TabStrip.index(at: 10, start: 10, step: 100, count: 3) == 0)
        precondition(TabStrip.index(at: 109.9, start: 10, step: 100, count: 3) == 0)
        precondition(TabStrip.index(at: 110, start: 10, step: 100, count: 3) == 1)
        precondition(TabStrip.index(at: 309.9, start: 10, step: 100, count: 3) == 2)
        precondition(TabStrip.index(at: 310, start: 10, step: 100, count: 3) == nil)
        precondition(TabStrip.index(at: 50, start: 10, step: 0, count: 3) == nil)
        precondition(TabStrip.index(at: 50, start: 10, step: 100, count: 0) == nil)
        // Spring-loading delay: the system value within bounds, else half a second.
        precondition(TabStrip.springDelay(nil) == 0.5 && TabStrip.springDelay(0) == 0.5 && TabStrip.springDelay(.nan) == 0.5)
        precondition(TabStrip.springDelay(0.668) == 0.668)
        precondition(TabStrip.springDelay(0.05) == 0.2 && TabStrip.springDelay(9) == 1.5)
    }

    static func checkIsPlaced() {
        let zone = CGRect(x: 1504, y: 30, width: 1504, height: 802)      // the upper half after Split Below
        // Filling the zone, or the space below the strip.
        precondition(StackFrames.isPlaced(zone, zone: zone))
        precondition(StackFrames.isPlaced(CGRect(x: 1504, y: 60, width: 1504, height: 772), zone: zone))
        // At the corner at a size of its own: an app that sizes in 17 pt steps (799 high), and one taller
        // than the zone (a minimum size), above or below the strip.
        precondition(StackFrames.isPlaced(CGRect(x: 1504, y: 30, width: 1504, height: 799), zone: zone))
        precondition(StackFrames.isPlaced(CGRect(x: 1504, y: 60, width: 1504, height: 765), zone: zone))
        precondition(StackFrames.isPlaced(CGRect(x: 1504, y: 30, width: 1504, height: 1604), zone: zone))
        // Not placed: elsewhere, a small window at the corner, or one wider than the zone (spanning the
        // whole screen from the same corner).
        precondition(!StackFrames.isPlaced(CGRect(x: 1600, y: 200, width: 640, height: 452), zone: zone))
        precondition(!StackFrames.isPlaced(CGRect(x: 1504, y: 30, width: 400, height: 300), zone: zone))
        precondition(!StackFrames.isPlaced(CGRect(x: 0, y: 30, width: 3008, height: 1604), zone: CGRect(x: 0, y: 30, width: 1504, height: 1604)))
    }

    static func checkFills() {
        let zone = CGRect(x: 0, y: 30, width: 1504, height: 1604)
        precondition(StackFrames.fills(zone, zone: zone))
        precondition(StackFrames.fills(CGRect(x: 0, y: 60, width: 1504, height: 1574), zone: zone))
        precondition(StackFrames.fills(CGRect(x: 0, y: 60, width: 1504, height: 1564), zone: zone))   // 17 pt steps
        // A window in the corner that doesn't fill the zone is not adopted (VS Code at 994 × 382), nor
        // one wider or taller than the zone.
        precondition(!StackFrames.fills(CGRect(x: 0, y: 30, width: 994, height: 382), zone: zone))
        precondition(!StackFrames.fills(CGRect(x: 0, y: 30, width: 3008, height: 1604), zone: zone))
        precondition(!StackFrames.fills(CGRect(x: 0, y: 30, width: 1504, height: 1700), zone: zone))
    }


    static func checkKeptSizeFrames() {
        // Right half of a 3008 × 1634 display below a 30 pt menu bar, holding two windows in Tab bar style.
        let usable = CGRect(x: 0, y: 30, width: 3008, height: 1604)
        let display = WindowDisplay(id: "d", bounds: CGRect(x: 0, y: 0, width: 3008, height: 1634), usableBounds: usable)
        let zone = CGRect(x: 1504, y: 30, width: 1504, height: 1604)
        let below = StackFrames.windowFrame(zone: zone, style: .tabBar, members: 2)
        precondition(below == CGRect(x: 1504, y: 60, width: 1504, height: 1574))
        // A window that stays as tall as the whole zone keeps its top below the strip (it used to be
        // pushed up under the strip to stay on screen) and reaches past the bottom instead.
        let tall = StackFrames.keptSizeFrame(size: CGSize(width: 1504, height: 1604), target: below, zone: zone, on: display)
        precondition(tall == CGRect(x: 1504, y: 60, width: 1504, height: 1604))
        // A shorter window sits at the target's corner.
        let short = StackFrames.keptSizeFrame(size: CGSize(width: 1504, height: 900), target: below, zone: zone, on: display)
        precondition(short.origin == below.origin)
        // Without a strip (pill style or one window) the window is still kept on screen as before.
        let pill = StackFrames.keptSizeFrame(size: CGSize(width: 1504, height: 1700), target: zone, zone: zone, on: display)
        precondition(pill.minY == 30)
        // Pill style (no strip) in a zone at the bottom of the screen, above the Dock: a window that can't
        // be as short as the zone keeps the zone's top and reaches past the bottom; it is never pushed up
        // over the zone above (it was: y 635 for a 1000 pt window in a zone starting at y 702).
        let bottomZone = CGRect(x: 0, y: 702, width: 1013, height: 932)
        let tallInBottom = StackFrames.keptSizeFrame(size: CGSize(width: 1013, height: 1000), target: bottomZone,
                                                     zone: bottomZone, on: display)
        precondition(tallInBottom == CGRect(x: 0, y: 702, width: 1013, height: 1000))
        // A window that fits is unchanged.
        precondition(StackFrames.keptSizeFrame(size: CGSize(width: 1013, height: 900), target: bottomZone,
                                               zone: bottomZone, on: display).origin == bottomZone.origin)
        // A window wider than the zone is still moved left to stay on the display.
        let wide = StackFrames.keptSizeFrame(size: CGSize(width: 1800, height: 900), target: below, zone: zone, on: display)
        precondition(wide.minX == 3008 - 1800 && wide.minY == 60)
    }

    static func checkHoldKeys() {
        typealias Chord = PointerMoveChord
        // The fixed choices of earlier versions still read back.
        precondition(Chord(rawValue: "optionCommand")?.keys == [.option, .command])
        precondition(Chord(rawValue: "controlOption")?.keys == [.control, .option])
        precondition(Chord(rawValue: "controlCommand")?.keys == [.control, .command])
        precondition(Chord(rawValue: "option")?.keys == [.option])
        // New combinations round-trip.
        let optionShift = Chord([.option, .shift])
        precondition(optionShift.rawValue == "option+shift" && Chord(rawValue: optionShift.rawValue) == optionShift)
        precondition(optionShift.symbols == "⌥⇧" && optionShift.label == "Option + Shift (⌥⇧)")
        precondition(Chord(rawValue: "control+option+command")?.symbols == "⌃⌥⌘")
        precondition(Chord(rawValue: "hyper") == nil && Chord(rawValue: "") == nil)
        // Combinations that clash are refused and don't load.
        for keys: Chord.Keys in [[], .command, .shift, .control, [.shift, .command], [.option, .shift, .command]] {
            precondition(Chord(keys).problem != nil)
            precondition(Chord(rawValue: Chord(keys).rawValue) == nil)
        }
        for keys: Chord.Keys in [.option, [.option, .command], [.control, .option], [.control, .command],
                                 [.option, .shift], [.control, .shift], [.control, .option, .command]] {
            precondition(Chord(keys).problem == nil)
        }
        precondition(optionShift.caution != nil && Chord([.option, .command]).caution == nil)
        // Matching: Shift may be added to a chord without it (it shows the zones); a chord with Shift needs it.
        let optionCommand = Chord([.option, .command])
        precondition(optionCommand.matches([.maskAlternate, .maskCommand]))
        precondition(optionCommand.matches([.maskAlternate, .maskCommand, .maskShift]))
        precondition(!optionCommand.matches([.maskAlternate]))
        precondition(!optionCommand.matches([.maskAlternate, .maskCommand, .maskControl]))
        precondition(optionShift.matches([.maskAlternate, .maskShift]))
        precondition(!optionShift.matches([.maskAlternate]))
        precondition(!optionShift.matches([.maskAlternate, .maskShift, .maskCommand]))
        // Caps Lock and other non-modifier flags don't matter.
        precondition(optionShift.matches([.maskAlternate, .maskShift, .maskAlphaShift, .maskNonCoalesced]))
    }

    static func checkStackMemory() {
        let zone = CGRect(x: 1504, y: 60, width: 1504, height: 1574)
        func saved(_ bundle: String?, pid: Int32, number: UInt32?, title: String?, frame: CGRect = zone) -> SavedStackWindow {
            SavedStackWindow(bundleID: bundle, pid: pid, windowNumber: number, title: title, frame: frame,
                             restoreSize: CGSize(width: 800, height: 600))
        }
        func open(_ bundle: String?, pid: Int32, number: UInt32?, title: String?, frame: CGRect = zone) -> OpenWindow {
            OpenWindow(bundleID: bundle, pid: pid, windowNumber: number, title: title, frame: frame)
        }
        let elsewhere = CGRect(x: 100, y: 100, width: 700, height: 500)
        // Same process and window number: certain, even with a new title and frame.
        precondition(StackMemory.score(saved("a", pid: 10, number: 5, title: "Old"),
                                       open("a", pid: 10, number: 5, title: "New", frame: elsewhere)) == 1_000)
        // Same process, different number: a different window, however alike.
        precondition(StackMemory.score(saved("a", pid: 10, number: 5, title: "T"), open("a", pid: 10, number: 6, title: "T")) == nil)
        // App relaunched (new process): same app and title or frame.
        precondition(StackMemory.score(saved("a", pid: 10, number: 5, title: "T"), open("a", pid: 11, number: 9, title: "T")) == 70)
        precondition(StackMemory.score(saved("a", pid: 10, number: 5, title: "T"),
                                       open("a", pid: 11, number: 9, title: "Other", frame: elsewhere)) == nil)
        precondition(StackMemory.score(saved("a", pid: 10, number: 5, title: "T"), open("b", pid: 11, number: 9, title: "T")) == nil)
        // An empty title says nothing.
        precondition(StackMemory.score(saved("a", pid: 10, number: nil, title: ""),
                                       open("a", pid: 11, number: nil, title: "", frame: elsewhere)) == nil)
        // No bundle: the process has to be the same.
        precondition(StackMemory.score(saved(nil, pid: 10, number: nil, title: "T"), open(nil, pid: 10, number: nil, title: "T")) == 80)
        precondition(StackMemory.score(saved(nil, pid: 10, number: nil, title: "T"), open(nil, pid: 12, number: nil, title: "T")) == nil)

        // One to one, surest first: two windows of one app at the zone frame are told apart by title,
        // and the window number wins over a title that moved to another window.
        let savedWindows = [saved("mail", pid: 3, number: nil, title: "Inbox"),
                            saved("mail", pid: 3, number: nil, title: "Drafts"),
                            saved("notes", pid: 4, number: 40, title: "List")]
        let openWindows = [open("mail", pid: 7, number: 70, title: "Drafts"),
                           open("notes", pid: 4, number: 41, title: "List"),
                           open("notes", pid: 4, number: 40, title: "Renamed"),
                           open("mail", pid: 7, number: 71, title: "Inbox")]
        precondition(StackMemory.match(savedWindows, to: openWindows) == [0: 3, 1: 0, 2: 2])
        // A saved window with no counterpart stays unmatched; an open window is never used twice.
        let twins = [saved("a", pid: 1, number: nil, title: "Same"), saved("a", pid: 1, number: nil, title: "Same")]
        precondition(StackMemory.match(twins, to: [open("a", pid: 2, number: nil, title: "Same")]) == [0: 0])

        // Saved stacks round-trip through JSON.
        let stacks = SavedStacks(stacks: [SavedStack(display: "d", keys: ["left", "right"], windows: savedWindows, selected: 1)])
        let data = try! JSONEncoder().encode(stacks)
        precondition(try! JSONDecoder().decode(SavedStacks.self, from: data) == stacks)
        precondition(stacks.stacks[0].zone == ZoneID(display: "d", keys: ["left", "right"]))

        // Rebuilding order and selection.
        var memory = WindowStacks()
        let key = ZoneID(display: "d", key: "right")
        let a = WindowID(), b = WindowID(), c = WindowID(), late = WindowID()
        for id in [c, late, a, b] { memory.place(id, in: key, frame: zone) }
        memory.arrange(key, order: [a, b, c], selected: b)
        precondition(memory.members(in: key).map(\.id) == [a, b, c, late])
        precondition(memory.selectedWindow(in: key) == b)
        memory.arrange(key, order: [c], selected: WindowID())
        precondition(memory.members(in: key).map(\.id) == [c, a, b, late] && memory.selectedWindow(in: key) == b)
    }

    static func checkPointerResize() {
        let frame = CGRect(x: 100, y: 100, width: 600, height: 300)
        // Thirds decide the edges; the middle resizes from the bottom-right corner.
        // One that keeps a size of its own stays at the edges that weren't dragged.
        precondition(PointerResize(start: CGPoint(x: 110, y: 110), frame: frame).frame(of: CGSize(width: 300, height: 200))
            == CGRect(x: frame.maxX - 300, y: frame.maxY - 200, width: 300, height: 200))
        precondition(PointerResize(start: CGPoint(x: 690, y: 390), frame: frame).frame(of: CGSize(width: 300, height: 200))
            == CGRect(x: frame.minX, y: frame.minY, width: 300, height: 200))
        precondition(PointerResize(start: CGPoint(x: 110, y: 110), frame: frame).edges == [.left, .top])
        precondition(PointerResize(start: CGPoint(x: 690, y: 390), frame: frame).edges == [.right, .bottom])
        precondition(PointerResize(start: CGPoint(x: 400, y: 120), frame: frame).edges == [.top])
        precondition(PointerResize(start: CGPoint(x: 680, y: 250), frame: frame).edges == [.right])
        precondition(PointerResize(start: CGPoint(x: 400, y: 250), frame: frame).edges == [.right, .bottom])
        // The opposite edges stay put.
        let corner = PointerResize(start: CGPoint(x: 110, y: 110), frame: frame)
        precondition(corner.resizedFrame(at: CGPoint(x: 60, y: 90)) == CGRect(x: 50, y: 80, width: 650, height: 320))
        let right = PointerResize(start: CGPoint(x: 680, y: 250), frame: frame)
        precondition(right.resizedFrame(at: CGPoint(x: 780, y: 400)) == CGRect(x: 100, y: 100, width: 700, height: 300))
        // Never below the minimum size, and the fixed edge does not move.
        let shrunk = corner.resizedFrame(at: CGPoint(x: 2000, y: 2000))
        precondition(shrunk.size == PointerResize.minimumSize && shrunk.maxX == frame.maxX && shrunk.maxY == frame.maxY)
        // Stops at the display's usable area.
        let usable = CGRect(x: 0, y: 25, width: 900, height: 600)
        let clamped = right.resizedFrame(at: CGPoint(x: 5000, y: 250), within: usable)
        precondition(clamped.maxX == usable.maxX && clamped.minX == frame.minX)
    }

    static func checkPillPosition() {
        // y up, as in AppKit: the top of a zone is its maxY. A flat pill of `flat`, and an upright one of `upright`.
        let zone = CGRect(x: 629, y: 0, width: 1172, height: 1107), room = StackPillPlacement.room(in: zone)
        let flat = CGSize(width: 115, height: 27), upright = CGSize(width: 38, height: 130)
        func frame(_ placement: StackPillPlacement, in zone: CGRect = zone, moving: CGPoint? = nil) -> CGRect {
            placement.frame(size: placement.dock == nil ? flat : upright, dock: placement.dock, moving: moving,
                            in: StackPillPlacement.room(in: zone))
        }
        // In the middle of the top, or upright halfway down a side, 7 pt away from it.
        precondition(StackPillPlacement().position == .center && StackPillPlacement().dock == nil)
        let center = frame(StackPillPlacement()), left = frame(StackPillPlacement(position: .left)), right = frame(StackPillPlacement(position: .right))
        precondition(center.size == flat && center.midX == zone.midX && center.maxY == zone.maxY - 7)
        precondition(left.size == upright && left.minX == zone.minX + 7 && left.midY == zone.midY)
        precondition(right.size == upright && right.maxX == zone.maxX - 7 && right.midY == zone.midY)

        // Any offset, in any zone: that far from the top or the side, as long as there is room, and never outside the zone.
        for zone in [zone, CGRect(x: -900, y: 300, width: 220, height: 160), CGRect(x: 40, y: 40, width: 60, height: 60), CGRect(x: 0, y: 0, width: 3440, height: 120)] {
            for offset in stride(from: StackPillPlacement.offsets.lowerBound, through: StackPillPlacement.offsets.upperBound, by: 1) {
                for position in StackPillPlacement.Position.allCases {
                    let pill = frame(StackPillPlacement(position: position, offset: offset), in: zone)
                    precondition(zone.contains(pill), "\(position) \(offset) \(pill) \(zone)")
                    let away = position == .center ? zone.maxY - pill.maxY : position == .left ? pill.minX - zone.minX : zone.maxX - pill.maxX
                    let most = position == .center ? zone.height - pill.height : zone.width - pill.width
                    precondition(abs(away - min(offset, most - StackPillPlacement.border)) < 0.001 || away == offset, "\(position) \(offset) \(away)")
                    precondition(position == .center ? abs(pill.midX - zone.midX) < 0.001 : abs(pill.midY - zone.midY) < 0.001)
                }
            }
        }

        // Dragged along the top it stays where it was let go, whatever the offset. At a side, only its distance follows.
        var placement = StackPillPlacement(offset: 40)
        let spot = CGPoint(x: room.minX + 300, y: room.minY + 400)
        precondition(frame(placement, moving: spot).midX == spot.x && frame(placement, moving: spot).midY == spot.y)
        placement.remember(spot, in: room)
        precondition(abs(frame(placement).midX - spot.x) < 0.001 && abs(frame(placement).midY - spot.y) < 0.001)
        let dragged = frame(placement)
        placement.offset = 12
        precondition(frame(placement) == dragged)
        placement.dock = .left
        precondition(frame(placement).minX == zone.minX + 12 && abs(frame(placement).midY - spot.y) < 0.001)
        placement.offset = 60
        precondition(frame(placement).minX == zone.minX + 60 && abs(frame(placement).midY - spot.y) < 0.001)
        // The same setting again keeps it, another one moves it there. The offset stays.
        precondition(placement.apply(.center) == false && placement.dock == .left && placement.isDragged)
        precondition(placement.apply(.right) == true && placement.dock == .right && !placement.isDragged && placement.position == .right)
        precondition(frame(placement).maxX == zone.maxX - 60 && frame(placement).midY == zone.midY)
        precondition(placement.apply(.center) == true && placement.dock == nil && frame(placement).maxY == zone.maxY - 60)
        // A larger pill (it opens under the pointer) stays at the same edge.
        for (position, size) in [(StackPillPlacement.Position.center, CGSize(width: 480, height: 34)), (.left, CGSize(width: 138, height: 160)), (.right, CGSize(width: 138, height: 160))] {
            let small = frame(StackPillPlacement(position: position, offset: 25)), large = StackPillPlacement(position: position, offset: 25).frame(size: size, dock: position.side, in: room)
            precondition(position == .center ? large.maxY == small.maxY && large.midX == small.midX : large.midY == small.midY)
            precondition(position != .left || large.minX == small.minX)
            precondition(position != .right || large.maxX == small.maxX)
        }
    }

    static func checkStackPill() {
        let partlyOpen = StackPillPlacement.approach(0, target: 1, response: 24, elapsed: 1.0 / 60.0)
        precondition(partlyOpen > 0 && partlyOpen < 1)
        let reversed = StackPillPlacement.approach(partlyOpen, target: 0, response: 24, elapsed: 1.0 / 60.0)
        precondition(reversed > 0 && reversed < partlyOpen)
        var side: CGFloat = -1
        for _ in 0..<60 { side = StackPillPlacement.approach(side, target: 1, response: 18, elapsed: 1.0 / 60.0) }
        precondition(side == 1)
        let bounds = CGRect(x: -480, y: 40, width: 480, height: 650)
        let size = CGSize(width: 150, height: 96)
        var placement = StackPillPlacement()
        let top = placement.frame(size: size, in: bounds)
        precondition(top.midX == bounds.midX && top.maxY == bounds.maxY)
        let target = CGPoint(x: -155, y: 314)
        placement.remember(target, in: bounds)
        let center = placement.center(in: bounds)
        precondition(abs(center.x - target.x) < 0.001 && abs(center.y - target.y) < 0.001)
        let left = placement.frame(size: size, dock: .left, in: bounds)
        let right = placement.frame(size: size, dock: .right, in: bounds)
        precondition(left.minX == bounds.minX && right.maxX == bounds.maxX)
        precondition(left.midY == right.midY && abs(left.midY - target.y) < 0.001)
        var captured = false
        let nearCenter = CGPoint(x: bounds.midX + 8, y: 314)
        precondition(StackPillPlacement.magnetizeCenter(nearCenter, in: bounds, dock: nil, captured: &captured)
                     == CGPoint(x: bounds.midX, y: 314) && captured)
        let withinRelease = CGPoint(x: bounds.midX + 16, y: 314)
        precondition(StackPillPlacement.magnetizeCenter(withinRelease, in: bounds, dock: nil, captured: &captured).x
                     == bounds.midX && captured)
        let beyondRelease = CGPoint(x: bounds.midX + 20, y: 314)
        precondition(StackPillPlacement.magnetizeCenter(beyondRelease, in: bounds, dock: nil, captured: &captured)
                     == beyondRelease && !captured)
        let nearVerticalCenter = CGPoint(x: bounds.minX, y: bounds.midY + 8)
        precondition(StackPillPlacement.magnetizeCenter(nearVerticalCenter, in: bounds, dock: .left, captured: &captured)
                     == CGPoint(x: bounds.minX, y: bounds.midY) && captured)
        let oversized = placement.frame(size: CGSize(width: 700, height: 900), in: bounds)
        precondition(oversized == bounds)
        let nearby = CGPoint(x: right.minX - 10, y: right.midY)
        precondition(!StackPillPlacement.hoverBounds(right, expanded: false).contains(nearby))
        precondition(StackPillPlacement.hoverBounds(right, expanded: true).contains(nearby))
        let capture = StackPillPlacement.edgeCaptureDistance(expandedWidth: size.width, in: bounds)
        precondition(StackPillPlacement.edgeGap(at: bounds.minX + capture, on: .left, in: bounds) == capture)
        precondition(StackPillPlacement.edgeGap(at: bounds.maxX - capture, on: .right, in: bounds) == capture)
    }

    static func checkMultiZoneDrag() {
        let bounds = CGRect(x: -900, y: 40, width: 900, height: 800)
        let display = WindowDisplay(id: "external", bounds: bounds, usableBounds: bounds)
        let otherBounds = CGRect(x: 0, y: 40, width: 1000, height: 800)
        let other = WindowDisplay(id: "internal", bounds: otherBounds, usableBounds: otherBounds)
        let layout = WindowLayout.threeZones
        let layouts = DisplayLayouts(fallback: layout)
        let upper = CGPoint(x: -150, y: 140)
        let lower = CGPoint(x: -150, y: 740)
        let left = CGPoint(x: -750, y: 140)
        let both: CGEventFlags = [.maskShift, .maskCommand]
        var selection = DragSnapSelection()
        func target(_ point: CGPoint, _ flags: CGEventFlags, moving: Bool = true) -> SnapRegion? {
            selection.update(at: point, flags: flags, layout: layouts, displays: [display, other], moving: moving)
        }
        precondition(target(upper, [.maskCommand]) == nil && !selection.wasEngaged)
        precondition(target(upper, both, moving: false) == nil && selection.wasEngaged)
        precondition(target(upper, [.maskShift])?.id.keys == ["right"])
        precondition(target(upper, both)?.id.keys == ["right"])
        let right = target(lower, both)!
        precondition(right.id.keys == ["lower-right", "right"])
        precondition(right.frame == CGRect(x: -360, y: 40, width: 360, height: 800))
        precondition(target(left, both)?.frame == bounds)
        precondition(target(lower, both) == right)
        precondition(target(lower, [.maskShift])?.id.keys == ["lower-right"])
        precondition(target(lower, both)?.id.keys == ["lower-right"])
        precondition(target(CGPoint(x: 800, y: 140), both)?.id == ZoneID(display: other.id, key: "right"))
        precondition(target(CGPoint(x: 800, y: 740), both)?.id.keys == right.id.keys)
        precondition(target(CGPoint(x: 800, y: 0), both) == nil)
        precondition(target(upper, []) == nil && selection.wasEngaged)

        var stacks = WindowStacks()
        let first = WindowID(), second = WindowID(), neighbor = WindowID()
        stacks.place(first, in: right.id, frame: right.frame)
        let reversed = ZoneID(display: display.id, keys: ["right", "lower-right"])
        stacks.place(second, in: reversed, frame: right.frame)
        let single = ZoneID(display: display.id, key: "right")
        stacks.place(neighbor, in: single, frame: layout.region(single, in: bounds)!.frame)
        precondition(stacks.members(in: right.id).map(\.id) == [first, second])
        precondition(stacks.members(in: single).map(\.id) == [neighbor])
        precondition(goal(of: right.id.keys, from: layout, to: .halves) == ["right"])
    }

    static func checkDrag() {
        let usable = CGRect(x: -600, y: 39, width: 1200, height: 800)
        let layout = WindowLayout.halves
        precondition(layout.zone(at: CGPoint(x: -1, y: 70), in: usable)?.id == "left")
        precondition(layout.zone(at: CGPoint(x: 0, y: 70), in: usable)?.id == "right")
        precondition(layout.zone(at: CGPoint(x: 50, y: 20), in: usable) == nil)

        let start = CGPoint(x: -150, y: 64)
        let frame = CGRect(x: -300, y: 39, width: 400, height: 700)
        let drag = TitleBarDrag(start: start, frame: frame)
        precondition(drag.movedOrigin(at: CGPoint(x: 150, y: 150)) == CGPoint(x: 0, y: 125))
        let customChromeDrag = TitleBarDrag(start: CGPoint(x: -150, y: 120), frame: frame)
        precondition(customChromeDrag.hasMoved(window: frame.offsetBy(dx: 25, dy: 20),
                                                pointer: CGPoint(x: -125, y: 140)))
        precondition(!drag.hasMoved(window: frame, pointer: CGPoint(x: 150, y: 150)))
        precondition(!drag.hasMoved(window: frame.insetBy(dx: 10, dy: 10), pointer: CGPoint(x: 150, y: 150)))
        precondition(drag.hasMoved(window: frame.offsetBy(dx: 300, dy: 86), pointer: CGPoint(x: 150, y: 150)))
        let unzoomed = CGRect(x: 200, y: 170, width: 280, height: 440)
        precondition(drag.hasMoved(window: unzoomed, pointer: CGPoint(x: 305, y: 195)))
        precondition(!drag.hasMoved(window: unzoomed, pointer: CGPoint(x: 440, y: 195)))
        let corner = TitleBarDrag(start: CGPoint(x: frame.minX + 3, y: frame.minY + 2), frame: frame)
        precondition(!corner.hasMoved(window: unzoomed, pointer: CGPoint(x: 202, y: 172)))
        // A slow app gives it another size on the way: it still counts as dragged, but not where it was, and not by its top edge.
        let wider = CGSize(width: 700, height: 700)
        precondition(drag.hasMoved(window: CGRect(origin: CGPoint(x: 0, y: 125), size: wider), pointer: CGPoint(x: 150, y: 150)))
        precondition(!drag.hasMoved(window: CGRect(origin: frame.origin, size: wider), pointer: CGPoint(x: 150, y: 150)))
        // A press that slips a little on a window that stands still, and a pull at its corner or its upper edge, are no drag.
        precondition(!drag.hasMoved(window: CGRect(origin: frame.origin, size: wider), pointer: CGPoint(x: drag.start.x + 7, y: drag.start.y + 2)))
        let nearCorner = TitleBarDrag(start: CGPoint(x: frame.minX + 14, y: frame.minY + 10), frame: frame)
        precondition(!nearCorner.hasMoved(window: CGRect(x: frame.minX + 15, y: frame.minY + 18, width: frame.width - 15, height: frame.height - 18),
                                          pointer: CGPoint(x: frame.minX + 29, y: frame.minY + 28)))
        precondition(!TitleBarDrag(start: CGPoint(x: -150, y: 46), frame: frame)
            .hasMoved(window: CGRect(x: -300, y: 9, width: 400, height: 730), pointer: CGPoint(x: -150, y: 16)))
        let topEdge = TitleBarDrag(start: CGPoint(x: -150, y: 41), frame: frame)
        precondition(!topEdge.hasMoved(window: CGRect(x: -300, y: 9, width: 400, height: 730), pointer: CGPoint(x: -150, y: 11)))
        let restored = drag.restoredFrame(size: CGSize(width: 600, height: 500),
                                          at: CGPoint(x: 150, y: 150), in: usable)
        precondition(restored == CGRect(x: -75, y: 125, width: 600, height: 500))
    }
    static func checkDisplayRecovery() {
        let primary = WindowDisplay(id: "primary", bounds: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    usableBounds: CGRect(x: 0, y: 38, width: 1440, height: 812))
        let external = WindowDisplay(id: "external", bounds: CGRect(x: -1920, y: -150, width: 1920, height: 1080),
                                     usableBounds: CGRect(x: -1920, y: -124, width: 1920, height: 1054))
        let source = ZoneID(display: external.id, key: "right")
        let destination = ZoneID(display: primary.id, key: "right")

        let oversized = CGSize(width: 1700, height: 1000)
        let offscreen = CGRect(origin: CGPoint(x: -2100, y: -150), size: oversized)
        precondition(!primary.hasReachableTitleBar(offscreen))
        let reachable = primary.reachableFrame(size: oversized, near: CGPoint(x: 720, y: 38))
        precondition(reachable.origin == primary.usableBounds.origin && reachable.size == oversized)
        precondition(primary.hasReachableTitleBar(reachable))
        let smaller = primary.reachableFrame(size: CGSize(width: 600, height: 400), near: CGPoint(x: 1300, y: 800))
        precondition(primary.usableBounds.contains(smaller))

        var stacks = WindowStacks()
        let resident = WindowID()
        let safari = WindowID()
        let notes = WindowID()
        let oldFrame = WindowLayout.halves.region(source, in: external.usableBounds)!.frame
        let newFrame = WindowLayout.halves.region(destination, in: primary.usableBounds)!.frame
        stacks.place(resident, in: destination, frame: newFrame)
        stacks.place(safari, in: source, frame: oldFrame, restoreSize: oversized)
        stacks.place(notes, in: source, frame: oldFrame)
        stacks.moveStack(from: source, to: destination)
        // The second window can finish recovery before the first when an app is busy.
        stacks.updateFrame(of: notes, in: destination, to: newFrame)
        stacks.updateFrame(of: safari, in: destination, to: newFrame)
        precondition(stacks.members(in: source).isEmpty)
        precondition(stacks.members(in: destination).map(\.id) == [resident, safari, notes])
        precondition(stacks.selectedWindow(in: destination) == notes)
        precondition(stacks.cycleZone(focused: nil, display: primary.id) == destination)
        precondition(stacks.member(safari)?.restoreSize == oversized)
        precondition(stacks.member(notes)?.frame == newFrame)
    }


    static func checkMaximizedStacks() {
        let usable = CGRect(x: 0, y: 38, width: 1512, height: 891)
        let display = "D1"
        // Identity: the whole-screen stack belongs to the display, not to its layout.
        let screen = ZoneID.screen(display)
        precondition(screen.isScreen && !ZoneID(display: display, key: "left").isScreen)
        for layout in [WindowLayout.halves, .wideRight] {
            let region = layout.region(screen, in: usable)!
            precondition(region.frame == usable && region.id == screen)
        }
        // A layout change leaves it alone.
        var kept = WindowStacks(), away: [WindowID: ZoneID] = [:]
        let maximized = WindowID()
        kept.place(maximized, in: screen, frame: usable)
        kept.change(on: display, from: .halves, to: .fullScreen, of: display, returns: &away)
        precondition(kept.zone(of: maximized) == screen)

        // Frame matching: the usable area, give or take a few points, or the space below the tab bar strip.
        precondition(MaximizedStacks.fillsScreen(usable, usable: usable))
        precondition(MaximizedStacks.fillsScreen(usable.insetBy(dx: -2, dy: -2), usable: usable))
        let belowBar = StackFrames.windowFrame(zone: usable, style: .tabBar, members: 2)
        precondition(belowBar.minY == usable.minY + StackFrames.tabBarHeight)
        precondition(MaximizedStacks.fillsScreen(belowBar, usable: usable))
        // A terminal rounded to its rows stops a little short of the bottom: still maximized.
        var stepped = usable
        stepped.size.height -= 14
        precondition(MaximizedStacks.fillsScreen(stepped, usable: usable))
        // Not quite full: 40 pt short, 90 % (Rectangle's Almost Maximize), a half, or moved off the corner.
        var short = usable
        short.size.height -= 40
        precondition(!MaximizedStacks.fillsScreen(short, usable: usable))
        precondition(!MaximizedStacks.fillsScreen(usable.insetBy(dx: usable.width * 0.05, dy: usable.height * 0.05), usable: usable))
        precondition(!MaximizedStacks.fillsScreen(CGRect(x: 0, y: 38, width: 756, height: 891), usable: usable))
        precondition(!MaximizedStacks.fillsScreen(usable.offsetBy(dx: 20, dy: 0), usable: usable))
        // Native full screen covers the menu bar too: not the usable area.
        let fullScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        precondition(!MaximizedStacks.fillsScreen(fullScreen, usable: usable))
        // …and is excluded by Accessibility's AXFullScreen even where the two would match (menu bar hidden).
        precondition(!MaximizedStacks.joins(usable, usable: usable, isFullScreen: true, zones: [], enabled: true))

        // Membership: joins only with the setting on, and not where a layout zone is the whole screen.
        let halves = WindowLayout.halves.geometry(in: usable).zones.map(\.frame)
        precondition(MaximizedStacks.joins(usable, usable: usable, isFullScreen: false, zones: halves, enabled: true))
        precondition(!MaximizedStacks.joins(usable, usable: usable, isFullScreen: false, zones: halves, enabled: false))
        precondition(!MaximizedStacks.joins(usable, usable: usable, isFullScreen: false, zones: [usable], enabled: true))
        precondition(!MaximizedStacks.joins(halves[0], usable: usable, isFullScreen: false, zones: halves, enabled: true))
        // A zone's member that something maximized moves to the whole-screen stack, unless it is answering
        // Multisway's own move, is in full screen, or its zone already is the whole screen.
        let left = halves[0]
        precondition(MaximizedStacks.movesToScreen(usable, zone: left, usable: usable, isFullScreen: false, answered: false, enabled: true))
        precondition(!MaximizedStacks.movesToScreen(usable, zone: left, usable: usable, isFullScreen: false, answered: true, enabled: true))
        precondition(!MaximizedStacks.movesToScreen(usable, zone: left, usable: usable, isFullScreen: true, answered: false, enabled: true))
        precondition(!MaximizedStacks.movesToScreen(usable, zone: usable, usable: usable, isFullScreen: false, answered: false, enabled: true))
        precondition(!MaximizedStacks.movesToScreen(usable, zone: left, usable: usable, isFullScreen: false, answered: false, enabled: false))
        precondition(!MaximizedStacks.movesToScreen(short, zone: left, usable: usable, isFullScreen: false, answered: false, enabled: true))
        // Leaving: un-maximized, resized smaller or moved away leaves; below the strip or answering stays.
        precondition(!MaximizedStacks.leaves(usable, usable: usable, answered: false, isFullScreen: false))
        precondition(!MaximizedStacks.leaves(belowBar, usable: usable, answered: false, isFullScreen: false))
        precondition(MaximizedStacks.leaves(CGRect(x: 200, y: 150, width: 900, height: 600), usable: usable, answered: false, isFullScreen: false))
        precondition(MaximizedStacks.leaves(short, usable: usable, answered: false, isFullScreen: false))
        precondition(MaximizedStacks.leaves(usable.offsetBy(dx: 300, dy: 40), usable: usable, answered: false, isFullScreen: false))
        precondition(!MaximizedStacks.leaves(short, usable: usable, answered: true, isFullScreen: false))
        precondition(!MaximizedStacks.leaves(fullScreen, usable: usable, answered: false, isFullScreen: true))

        // The span over every zone is the whole-screen stack with the setting on; otherwise unchanged.
        let keys = WindowLayout.halves.zones.map(\.id)
        let span = ZoneID(display: display, keys: keys)
        precondition(MaximizedStacks.stackZone(for: span, layoutKeys: keys, enabled: true) == screen)
        precondition(MaximizedStacks.stackZone(for: span, layoutKeys: keys, enabled: false) == span)
        let three = WindowLayout.presets.first { $0.zones.count == 3 }!
        let partial = ZoneID(display: display, keys: Array(three.zones.map(\.id).prefix(2)))
        precondition(MaximizedStacks.stackZone(for: partial, layoutKeys: three.zones.map(\.id), enabled: true) == partial)
        let single = ZoneID(display: display, key: keys[0])
        precondition(MaximizedStacks.stackZone(for: single, layoutKeys: [keys[0]], enabled: true) == single)

        // ⌃⌥↩ with the setting on.
        precondition(MaximizedStacks.toggle(inScreenStack: false, returnZone: nil, hasReturnFrame: false, zoneFillsScreen: false) == .joinScreenStack)
        precondition(MaximizedStacks.toggle(inScreenStack: true, returnZone: single, hasReturnFrame: true, zoneFillsScreen: false) == .returnToZone(single))
        precondition(MaximizedStacks.toggle(inScreenStack: true, returnZone: nil, hasReturnFrame: true, zoneFillsScreen: false) == .returnToFrame)
        precondition(MaximizedStacks.toggle(inScreenStack: true, returnZone: nil, hasReturnFrame: false, zoneFillsScreen: false) == .leaveStack)
        // Leaving with nothing to return to: the remembered size, centred, or three quarters of the screen when that
        // size is the screen's own (a window that was already maximized when it joined).
        let remembered = MaximizedStacks.leaveFrame(restoreSize: CGSize(width: 800, height: 600), usable: usable)
        precondition(remembered.size == CGSize(width: 800, height: 600) && usable.contains(remembered)
                     && abs(remembered.midX - usable.midX) <= 1 && abs(remembered.midY - usable.midY) <= 1)
        let fallback = MaximizedStacks.leaveFrame(restoreSize: usable.size, usable: usable)
        precondition(fallback.width == (usable.width * 0.75).rounded() && usable.contains(fallback))
        precondition(!MaximizedStacks.fillsScreen(fallback, usable: usable))
        precondition(MaximizedStacks.leaveFrame(restoreSize: nil, usable: usable) == fallback)
        precondition(MaximizedStacks.toggle(inScreenStack: false, returnZone: nil, hasReturnFrame: false, zoneFillsScreen: true) == .alreadyFull)

        // The stack itself: a zone's window moves into the whole-screen stack and keeps its size to restore.
        var stacks = WindowStacks()
        let a = WindowID(), b = WindowID()
        stacks.place(a, in: single, frame: left, restoreSize: CGSize(width: 800, height: 600))
        stacks.place(b, in: single, frame: left)
        stacks.place(a, in: screen, frame: usable)
        precondition(stacks.zone(of: a) == screen && stacks.members(in: single).map(\.id) == [b])
        precondition(stacks.member(a)?.restoreSize == CGSize(width: 800, height: 600))
        // Two maximized windows: the strip shows and both sit below it, as in a zone.
        stacks.place(b, in: screen, frame: usable)
        precondition(StackFrames.windowFrame(zone: usable, style: .tabBar, members: stacks.members(in: screen).count) == belowBar)
        precondition(StackFrames.windowFrame(zone: usable, style: .pill, members: 2) == usable)

        // Saved stacks keep the key, so a relaunch restores the whole-screen stack on the same display.
        let saved = SavedStack(display: display, keys: screen.keys, windows: [], selected: nil)
        precondition(saved.zone == screen)
    }

    static func checkTitleBarClicks() {
        let frame = CGRect(x: 100, y: 100, width: 800, height: 600)
        let plain = TitleBarClick.Modifiers()
        var option = TitleBarClick.Modifiers()
        option.option = true
        var command = TitleBarClick.Modifiers()
        command.command = true
        let green = CGPoint(x: 152, y: 110)
        // Only presses by the traffic lights are held back at all; elsewhere nothing is looked up.
        precondition(TitleBarClick.isCandidate(at: green, frame: frame, modifiers: plain))
        precondition(TitleBarClick.isCandidate(at: green, frame: frame, modifiers: option))
        precondition(!TitleBarClick.isCandidate(at: green, frame: frame, modifiers: command))
        precondition(!TitleBarClick.isCandidate(at: CGPoint(x: 500, y: 110), frame: frame, modifiers: plain))
        precondition(!TitleBarClick.isCandidate(at: CGPoint(x: 152, y: 400), frame: frame, modifiers: plain))
        precondition(!TitleBarClick.isCandidate(at: CGPoint(x: 50, y: 110), frame: frame, modifiers: plain))

        // What Accessibility found decides.
        func hit(_ role: String, _ subrole: String? = nil, window: String = "AXStandardWindow",
                 fullScreen: Bool = false, enabled: Bool = true) -> TitleBarClick.Hit {
            TitleBarClick.Hit(role: role, subrole: subrole, windowSubrole: window, windowIsFullScreen: fullScreen, enabled: enabled)
        }
        let button = hit("AXButton", "AXFullScreenButton")
        precondition(TitleBarClick.verdict(hit: button, clickState: 1, option: false) == .maximize)
        precondition(TitleBarClick.verdict(hit: hit("AXButton", "AXZoomButton"), clickState: 1, option: false) == .maximize)
        precondition(TitleBarClick.verdict(hit: button, clickState: 1, option: true) == .fullScreen)
        precondition(TitleBarClick.verdict(hit: button, clickState: 2, option: false) == .swallow)
        // In full screen the green button leaves it, as macOS does; a disabled one does nothing; close and minimize,
        // the title bar itself (a double-click stays macOS's), panels and dialogs are never ours.
        for other in [hit("AXButton", "AXFullScreenButton", fullScreen: true), hit("AXButton", "AXFullScreenButton", enabled: false),
                      hit("AXButton", "AXCloseButton"), hit("AXButton", "AXMinimizeButton"), hit("AXWindow"), hit("AXToolbar"),
                      hit("AXButton", "AXFullScreenButton", window: "AXDialog")] {
            precondition(TitleBarClick.verdict(hit: other, clickState: 1, option: false) == .pass)
            precondition(TitleBarClick.verdict(hit: other, clickState: 2, option: false) == .pass)
        }

        // Tools that take over the green button.
        precondition(TitleBarTakeovers.running(["com.apple.finder", "com.vorssaint.utils", "com.sindresorhus.Supercharge"]) == ["Vorssaint", "Supercharge"])
        precondition(TitleBarTakeovers.running(["com.manytricks.Moom-App-Store"]) == ["Moom"])
        precondition(TitleBarTakeovers.running(["com.hegenberg.BetterTouchTool", "com.hegenberg.BetterTouchTool"]) == ["BetterTouchTool"])
        precondition(TitleBarTakeovers.running(["com.apple.Safari", "com.vorssaint"]).isEmpty)
        // What Settings asks before it is turned on while they run.
        precondition(TitleBarTakeovers.question([]) == nil)
        precondition(TitleBarTakeovers.question(["Vorssaint"])!.title == "Vorssaint is running")
        precondition(TitleBarTakeovers.question(["Vorssaint", "Supercharge"])! == ("Vorssaint and Supercharge are running",
            "They may also use the green button. If a click does two things, turn that option off in those apps."))
        precondition(TitleBarTakeovers.question(["Vorssaint", "Supercharge", "Moom"])!.title == "Vorssaint, Supercharge and Moom are running")

        // Why a press by the green button wasn't taken over; nothing to say about the other buttons.
        precondition(TitleBarClick.isLikelyGreenButton(at: CGPoint(x: 160, y: 114), frame: CGRect(x: 100, y: 100, width: 800, height: 600)))
        precondition(!TitleBarClick.isLikelyGreenButton(at: CGPoint(x: 114, y: 114), frame: CGRect(x: 100, y: 100, width: 800, height: 600)))
        precondition(TitleBarClick.passReason(hit("AXButton", "AXMinimizeButton")) == nil)
        precondition(TitleBarClick.passReason(hit("AXButton", "AXFullScreenButton", enabled: false)) == "the green button is disabled")
    }

    static func checkMaximizeToggle() {
        let usable = CGRect(x: 0, y: 38, width: 1512, height: 891)
        let belowBar = StackFrames.windowFrame(zone: usable, style: .tabBar, members: 2)
        let normal = CGRect(x: 200, y: 150, width: 900, height: 600)

        // Our own green-button click or double-click toggles: a whole-screen member, or a window that fills the
        // screen anyway, is restored; anything else is maximized; ⌥ is native full screen.
        precondition(MaximizedStacks.click(inScreenStack: true, fillsScreen: false, option: false) == .restore)
        precondition(MaximizedStacks.click(inScreenStack: false, fillsScreen: true, option: false) == .restore)
        precondition(MaximizedStacks.click(inScreenStack: false, fillsScreen: false, option: false) == .maximize)
        precondition(MaximizedStacks.click(inScreenStack: true, fillsScreen: true, option: true) == .fullScreen)
        precondition(MaximizedStacks.click(inScreenStack: false, fillsScreen: false, option: true) == .fullScreen)
        // A member below the strip is not the full frame, but it is in the stack: restored, not maximized again.
        precondition(MaximizedStacks.fillsScreen(belowBar, usable: usable))

        // Where it goes: the frame from before Multisway maximized it, else the last normal frame, else the fallback.
        precondition(MaximizedStacks.returnFrame(remembered: normal, lastNormal: nil, restoreSize: nil, usable: usable) == normal)
        let earlier = CGRect(x: 40, y: 80, width: 700, height: 500)
        precondition(MaximizedStacks.returnFrame(remembered: nil, lastNormal: earlier, restoreSize: nil, usable: usable) == earlier)
        precondition(MaximizedStacks.returnFrame(remembered: usable, lastNormal: earlier, restoreSize: nil, usable: usable) == earlier)
        let fallback = MaximizedStacks.leaveFrame(restoreSize: nil, usable: usable)
        precondition(MaximizedStacks.returnFrame(remembered: nil, lastNormal: nil, restoreSize: nil, usable: usable) == fallback)
        precondition(MaximizedStacks.returnFrame(remembered: nil, lastNormal: CGRect(x: 5000, y: 0, width: 800, height: 600),
                                                 restoreSize: nil, usable: usable) == fallback)

        // Last normal frames: only non-maximized, non-full-screen frames on a display; bounded; forgotten on close.
        var frames = LastNormalFrames<Int>()
        precondition(frames.record(normal, for: 1, at: 1, displays: [usable], isFullScreen: false))
        precondition(!frames.record(usable, for: 1, at: 2, displays: [usable], isFullScreen: false))
        precondition(!frames.record(belowBar, for: 1, at: 2, displays: [usable], isFullScreen: false))
        precondition(!frames.record(earlier, for: 1, at: 2, displays: [usable], isFullScreen: true))
        precondition(!frames.record(CGRect(x: 4000, y: 100, width: 800, height: 600), for: 1, at: 2, displays: [usable], isFullScreen: false))
        precondition(!frames.record(CGRect(x: 10, y: 50, width: 60, height: 40), for: 1, at: 2, displays: [usable], isFullScreen: false))
        // Maximizing doesn't overwrite it: the frame from before stays.
        precondition(frames.frame(for: 1) == normal)
        frames.record(earlier, for: 1, at: 3, displays: [usable], isFullScreen: false)
        precondition(frames.frame(for: 1) == earlier)
        for key in 2...(LastNormalFrames<Int>.limit + 5) {
            frames.record(normal, for: key, at: Double(key + 10), displays: [usable], isFullScreen: false)
        }
        precondition(frames.entries.count == LastNormalFrames<Int>.limit)
        precondition(frames.frame(for: 1) == nil)
        frames.forget(5)
        precondition(frames.frame(for: 5) == nil)
        frames.forget { $0 > 20 }
        precondition(frames.entries.keys.allSatisfy { $0 <= 20 })

        // No bounce with another toggle (macOS Zoom or Fill from a title-bar double-click, Vorssaint, Supercharge).
        // 1. A window macOS fills joins the whole-screen stack (it fills the screen), as any maximized window.
        let full = usable
        precondition(MaximizedStacks.joins(full, usable: usable, isFullScreen: false, zones: [], enabled: true))
        // 2. With a second member, Multisway places it below the strip; to macOS it is no longer zoomed, so the next
        //    double-click zooms it to the full frame again. That frame is taken as "restore": the window goes back
        //    and leaves, instead of being fitted below the strip again (the loop) or left with the tab bar over it.
        precondition(MaximizedStacks.restoresOnFullFrame(full, placed: belowBar, usable: usable, answered: false))
        // Multisway's own write to the full frame (the stack down to one window) is no such request.
        precondition(!MaximizedStacks.restoresOnFullFrame(full, placed: belowBar, usable: usable, answered: true))
        // A member that was already at the full frame (alone in its stack, or in Pill style) isn't either: macOS's
        //    next double-click there restores it itself, and it leaves by the usual rule (it no longer fills).
        precondition(!MaximizedStacks.restoresOnFullFrame(full, placed: full, usable: usable, answered: false))
        precondition(MaximizedStacks.leaves(normal, usable: usable, answered: false, isFullScreen: false))
        // Still below the strip, or a frame of its own: nothing to restore by this rule.
        precondition(!MaximizedStacks.restoresOnFullFrame(belowBar, placed: belowBar, usable: usable, answered: false))
        precondition(!MaximizedStacks.restoresOnFullFrame(normal, placed: belowBar, usable: usable, answered: false))
        // 3. Our own green button on a member below the strip restores it (it is in the stack).
        precondition(MaximizedStacks.click(inScreenStack: true, fillsScreen: true, option: false) == .restore)
    }

    static func checkFrameAnimation() {
        let usable = CGRect(x: 0, y: 38, width: 1512, height: 891)
        let small = CGRect(x: 306, y: 183, width: 900, height: 600)
        // The curve: starts and ends where it should, eased (slow at both ends), whole points, inside the line.
        precondition(FrameAnimation.frame(from: small, to: usable, at: 0) == small)
        precondition(FrameAnimation.frame(from: small, to: usable, at: FrameAnimation.duration) == usable)
        precondition(FrameAnimation.frame(from: small, to: usable, at: 5) == usable)
        precondition(FrameAnimation.progress(0.011) < 0.011 / FrameAnimation.duration)
        precondition(FrameAnimation.progress(FrameAnimation.duration / 2) == 0.5)
        var previous = small
        for ms in stride(from: 8.0, through: 220.0, by: 8.0) {
            let frame = FrameAnimation.frame(from: small, to: usable, at: ms / 1000)
            precondition(frame.width >= previous.width && frame.minX <= previous.minX && frame.width == frame.width.rounded())
            precondition(usable.insetBy(dx: -1, dy: -1).contains(frame))
            previous = frame
        }
        // Growing moves first; shrinking resizes first, so no step reaches past the screen's edge.
        let early = FrameAnimation.frame(from: small, to: usable, at: 0.05)
        precondition(FrameAnimation.order(from: small, to: early) == .positionFirst)
        precondition(FrameAnimation.order(from: usable, to: FrameAnimation.frame(from: usable, to: small, at: 0.05)) == .sizeFirst)
        precondition(!FrameAnimation.worthAnimating(from: usable, to: usable.insetBy(dx: 0, dy: 10)))
        precondition(FrameAnimation.worthAnimating(from: small, to: usable))

        // Pacing: one write per refresh at most; a slow write is followed at once by the next, never queued.
        let tick = FrameAnimation.interval(fps: 120)
        precondition(abs(tick - 1.0 / 120) < 1e-12 && FrameAnimation.interval(fps: 0) == 1.0 / 30)
        precondition(FrameAnimation.nextWrite(lastStart: nil, now: 1, interval: tick) == 1)
        precondition(FrameAnimation.nextWrite(lastStart: 1, now: 1.002, interval: tick) == 1 + tick)
        precondition(FrameAnimation.nextWrite(lastStart: 1, now: 1.065, interval: tick) == 1.065)
        // Simulated with a write cost per step (a light app, then the user's Notion, OpenBot and T3 Code): writes as
        // often as the display allows or the app answers, always ends by the duration plus one write, and every
        // app animates (no ban).
        for (cost, least) in [(0.003, 20), (0.031, 6), (0.049, 4), (0.065, 3)] {
            var now = 0.0, last: Double?, writes = 0, current = small
            while true {
                now = FrameAnimation.nextWrite(lastStart: last, now: now, interval: tick)
                guard FrameAnimation.startsWrite(elapsed: now, expectedWrite: writes > 0 ? cost : 0) else { break }
                let next = FrameAnimation.frame(from: small, to: usable, at: now)
                last = now
                guard next != current else { continue }
                writes += 1
                current = next
                now += cost
            }
            // Never past the duration, except a first write that is slower than expected.
            precondition(writes >= least && now <= FrameAnimation.duration + tick)
            precondition(writes <= Int(FrameAnimation.duration / max(cost, tick)) + 1)
        }

        // Restore size when dragged: the frame from before Multisway maximized, else the last normal one; never a
        // guess, never a size as large as the screen.
        let normal = CGRect(x: 200, y: 150, width: 900, height: 600)
        let earlier = CGRect(x: 40, y: 80, width: 700, height: 500)
        precondition(MaximizedStacks.dragRestoreSize(remembered: normal, lastNormal: earlier, usable: usable) == normal.size)
        precondition(MaximizedStacks.dragRestoreSize(remembered: nil, lastNormal: earlier, usable: usable) == earlier.size)
        precondition(MaximizedStacks.dragRestoreSize(remembered: usable, lastNormal: nil, usable: usable) == nil)
        precondition(MaximizedStacks.dragRestoreSize(remembered: nil, lastNormal: nil, usable: usable) == nil)
        // The window keeps the spot it was grabbed at: same share across, same distance from its top.
        let drag = TitleBarDrag(start: CGPoint(x: 756, y: 50), frame: usable)
        let restored = drag.restoredFrame(size: normal.size, at: CGPoint(x: 800, y: 300), in: usable)
        precondition(restored.size == normal.size && abs((800 - restored.minX) / restored.width - 0.5) < 0.001
                     && restored.minY == 300 - 12)
        precondition(drag.hasMoved(window: restored, pointer: CGPoint(x: 800, y: 300)))
    }

    static func checkUnassignedDisplays() {
        // A library whose own selection is Wide Right (an old install's), with Equal Halves edited by the user.
        var halves = WindowLayout.halves
        halves.root = halves.root.resizing("main", to: 0.6)
        var library = LayoutLibrary(selectedID: WindowLayout.wideRight.id)
        library.update(halves, select: false)
        precondition(library.selected.id == WindowLayout.wideRight.id)
        precondition(library.unassigned == halves)
        // A display with no assignment uses Equal Halves (the user's edit included), not the library's selection.
        var workspaces = WorkspaceLibrary(assignments: ["A": WindowLayout.wideRight.id])
        let layouts = workspaces.layouts(in: library)
        precondition(layouts.layout(for: "never-seen") == halves && layouts.fallback == halves)
        precondition(layouts.layout(for: "A").id == WindowLayout.wideRight.id)
        // Capturing a workspace records Equal Halves for such a display, consistent with what it shows.
        let displays = [WindowDisplay(id: "B", bounds: .zero, usableBounds: .zero)]
        precondition(workspaces.capturedAssignments(for: displays, fallback: WorkspaceLibrary.unassignedID)["B"] == WindowLayout.halves.id)
        // Once: connected displays that relied on the old fallback keep the layout they showed; assigned ones are
        // untouched; nothing is pinned when the old fallback was Equal Halves already.
        precondition(workspaces.pinUnassigned(["A", "B"], shown: library.selected.id))
        precondition(workspaces.assignments == ["A": WindowLayout.wideRight.id, "B": WindowLayout.wideRight.id])
        precondition(!workspaces.pinUnassigned(["A", "B"], shown: library.selected.id))
        var fresh = WorkspaceLibrary()
        precondition(!fresh.pinUnassigned(["A"], shown: WindowLayout.halves.id) && fresh.assignments.isEmpty)
        // A divider dragged on a display that uses the fallback changes the layout it shows.
        if let (resized, changed) = layouts.resizing(display: "never-seen",
                                                     divider: "main",
                                                     fraction: 0.4) {
            precondition(resized.layout(for: "never-seen") == changed && changed.id == WindowLayout.halves.id)
        } else { preconditionFailure("the fallback layout could not be resized") }
    }

    static func checkZoneShapes() {
        // Labels: whole points, the nearest common shape when close, else a short value.
        precondition(ZoneShapes.sizeLabel(CGSize(width: 1511.6, height: 945.2)) == "1512 × 945")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 1920, height: 1080)) == "16:9")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 1512, height: 945)) == "16:10")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 1080, height: 1920)) == "9:16")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 800, height: 800)) == "1:1")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 3440, height: 1440)) == "21:9")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 5120, height: 1440)) == "32:9")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 1900, height: 1000)) == "1.9:1")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 1000, height: 1900)) == "1:1.9")
        precondition(ZoneShapes.ratioLabel(for: CGSize(width: 2000, height: 1000)) == "2:1")
        precondition(ZoneShapes.commonRatio(for: CGSize(width: 1000, height: 600)) == nil)  // 1.67, between 16:10 and 16:9

        // Snapping on Equal Halves in a 1512 × 945 usable area: the left half becomes 4:3 when its width is 1260.
        let usable = CGRect(x: 0, y: 0, width: 1512, height: 945)
        let layout = WindowLayout.halves
        let divider = layout.geometry(in: usable).dividers[0]
        let neighbours = layout.neighbours(of: divider, in: usable)
        precondition(neighbours.count == 2)
        precondition(neighbours.first { $0.id == "left" }!.slope > 0 && neighbours.first { $0.id == "right" }!.slope < 0)
        let fourThree = 945.0 * 4 / 3 / 1512   // 0.8333: the left half 1260 wide
        let near = ZoneShapes.snap(proposed: fourThree + 5 / 1512, current: divider.fraction, length: 1512, columns: true,
                                   neighbours: neighbours)!
        precondition(near.zone == "left" && near.ratio.label == "4:3" && abs(near.fraction - fourThree) * 1512 <= 1)
        // The snapped zone takes that shape, to the point (zone edges are whole points).
        var snapped = layout
        snapped.root = layout.root.resizing(divider.id, to: near.fraction)
        let left = snapped.geometry(in: usable).zones.first { $0.id == "left" }!.frame
        precondition(abs(left.width - left.height * 4 / 3) <= 1 && ZoneShapes.ratioLabel(for: left.size) == "4:3")
        // Beyond the distance it lets go: no snap 12 pt away from any shape.
        let free = ZoneShapes.snap(proposed: 0.5, current: divider.fraction, length: 1512, columns: true, neighbours: neighbours)
        precondition(free == nil || abs(free!.fraction - 0.5) * 1512 <= ZoneShapes.snapDistance)
        // Deterministic: the same pointer gives the same answer whatever was snapped before (no jitter between two).
        let a = ZoneShapes.snap(proposed: fourThree + 3 / 1512, current: 0.5, length: 1512, columns: true, neighbours: neighbours)
        let b = ZoneShapes.snap(proposed: fourThree + 3 / 1512, current: 0.5, length: 1512, columns: true, neighbours: neighbours)
        precondition(a == b)
        // The nearest target wins when two are within reach.
        for proposed in stride(from: 0.2, through: 0.8, by: 0.01) {
            guard let hit = ZoneShapes.snap(proposed: proposed, current: 0.5, length: 1512, columns: true, neighbours: neighbours) else { continue }
            let off = abs(hit.fraction - proposed) * 1512
            precondition(off <= ZoneShapes.snapDistance)
            for zone in neighbours {
                for ratio in ZoneShapes.common {
                    let along = zone.size.width, target = CGFloat(ratio.value) * zone.size.height
                    let fraction = 0.5 + Double((target - along) / zone.slope)
                    guard (0.15...0.85).contains(fraction), target >= 45 else { continue }
                    precondition(abs(fraction - proposed) * 1512 >= off - 1e-6)
                }
            }
        }
        // Never outside the editor's limits.
        precondition(ZoneShapes.snap(proposed: 0.95, current: 0.5, length: 1512, columns: true, neighbours: neighbours) == nil)
        // Nested: in Wide Left / Two Right the two right zones each take part of a horizontal divider's move.
        let nested = WindowLayout.presets.first { $0.zones.count == 3 && $0.geometry(in: usable).dividers.contains { $0.axis == .rows } }!
        let rows = nested.geometry(in: usable).dividers.first { $0.axis == .rows }!
        let stacked = nested.neighbours(of: rows, in: usable)
        precondition(stacked.count == 2 && stacked.contains { $0.slope > 0 } && stacked.contains { $0.slope < 0 })
        if let hit = ZoneShapes.snap(proposed: rows.fraction, current: rows.fraction, length: rows.bounds.height, columns: false,
                                     neighbours: stacked) {
            var moved = nested
            moved.root = nested.root.resizing(rows.id, to: hit.fraction)
            let zone = moved.geometry(in: usable).zones.first { $0.id == hit.zone }!.frame
            precondition(abs(zone.height - zone.width / CGFloat(hit.ratio.value)) <= 1)
        }
    }
}
