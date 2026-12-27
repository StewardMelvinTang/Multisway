import SwiftUI

/// A small window with recognisable content, for `MiniDesktop`. Drawn once for each size, then only moved.
struct MiniWindow: View, Equatable {
    enum Kind {
        case mail, notes, chat, calendar, document

        /// The window's title, as its tab shows it.
        var title: String {
            switch self {
            case .mail: "Inbox"
            case .notes: "Ideas"
            case .chat: "Chat"
            case .calendar: "This week"
            case .document: "Report"
            }
        }

        var app: String {
            switch self {
            case .mail: "Mail"
            case .notes: "Notes"
            case .chat: "Chat"
            case .calendar: "Calendar"
            case .document: "Viewer"
            }
        }

        var icon: String {
            switch self {
            case .mail: "PictureMail"
            case .notes: "PictureNotes"
            case .chat: "PictureChat"
            case .calendar: "PictureCalendar"
            case .document: "PictureDocument"
            }
        }
    }

    let kind: Kind
    let isDark: Bool
    var underTabs = false

    var body: some View {
        let top: CGFloat = underTabs ? 0 : 7
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 7, bottomTrailingRadius: 7, topTrailingRadius: top,
                                           style: .continuous)
        Canvas { context, size in
            let pen = MiniPen(context: context, size: size, isDark: isDark)
            pen.fill(CGRect(origin: .zero, size: size), pen.page)
            switch kind {
            case .mail: pen.mail()
            case .notes: pen.notes()
            case .chat: pen.chat()
            case .calendar: pen.calendar()
            case .document: pen.document()
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(isDark ? Color.white.opacity(0.16) : .black.opacity(0.14), lineWidth: 0.5) }
    }
}

/// Draws the content of a `MiniWindow`. Texts too small to read are lines.
private struct MiniPen {
    var context: GraphicsContext
    let size: CGSize
    let isDark: Bool

    private static let blue = Color(red: 0.11, green: 0.68, blue: 0.97)
    private static let orange = Color(red: 1, green: 0.62, blue: 0.16)
    private static let green = Color(red: 0.24, green: 0.79, blue: 0.4)
    private static let purple = Color(red: 0.69, green: 0.36, blue: 0.87)
    private static let red = Color(red: 1, green: 0.25, blue: 0.21)
    private static let yellow = Color(red: 0.96, green: 0.78, blue: 0.3)

    var page: Color { isDark ? Color(white: 0.125) : .white }
    private var ink: Color { isDark ? .white : .black }
    private var sidebar: Color { isDark ? Color(red: 0.17, green: 0.18, blue: 0.22) : Color(red: 0.88, green: 0.905, blue: 0.965) }
    private var strong: Color { ink.opacity(isDark ? 0.8 : 0.72) }
    private var soft: Color { ink.opacity(isDark ? 0.27 : 0.2) }
    private var faint: Color { ink.opacity(isDark ? 0.1 : 0.075) }

    // MARK: Strokes

    func fill(_ rect: CGRect, _ colour: Color, corner: CGFloat = 0) {
        context.fill(Path(roundedRect: rect, cornerRadius: corner), with: .color(colour))
    }

    private func dot(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ colour: Color) {
        context.fill(Path(ellipseIn: CGRect(x: x - width / 2, y: y - width / 2, width: width, height: width)), with: .color(colour))
    }

    /// A line of text, its middle at `y`.
    private func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ colour: Color? = nil, height: CGFloat = 2.6) {
        guard width > 0 else { return }
        fill(CGRect(x: x, y: y - height / 2, width: width, height: height), colour ?? soft, corner: height / 2)
    }

    private func text(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 8, _ weight: Font.Weight = .semibold,
                      _ colour: Color? = nil, anchor: UnitPoint = .leading) {
        context.draw(Text(text).font(.system(size: size, weight: weight)).foregroundStyle(colour ?? strong), at: CGPoint(x: x, y: y), anchor: anchor)
    }

    /// The window's three buttons.
    private func buttons() {
        for (x, colour) in [(10.0, Color(red: 1, green: 0.37, blue: 0.34)), (18.5, Color(red: 1, green: 0.74, blue: 0.18)),
                            (27, Color(red: 0.16, green: 0.79, blue: 0.26))] {
            dot(x, 11.5, 5.4, colour)
        }
    }

    /// Round buttons at the right end of the title bar.
    private func tools(_ count: Int) {
        for index in 0..<count { dot(size.width - 12 - 13 * CGFloat(index), 11.5, 8.5, faint) }
    }

    /// A column at the left with `rows`, one of them chosen.
    private func list(width: CGFloat, chosen: Int, mark: Color, rows: [CGFloat]) {
        fill(CGRect(x: 0, y: 0, width: width, height: size.height), sidebar)
        for (index, row) in rows.enumerated() {
            let y = 34 + 13 * CGFloat(index)
            if index == chosen { fill(CGRect(x: 4, y: y - 5.5, width: width - 8, height: 11), ink.opacity(0.1), corner: 3) }
            fill(CGRect(x: 8, y: y - 2.5, width: 5.5, height: 5), mark, corner: 1.5)
            line(17, y, row * (width - 24), index == chosen ? strong : ink.opacity(0.34))
        }
    }

    // MARK: Apps

    func mail() {
        let side: CGFloat = size.width > 200 ? 50 : 0, split = size.width > 170 ? side + (size.width - side) * 0.45 : size.width
        if side > 0 { list(width: side, chosen: 0, mark: Self.blue, rows: [0.75, 0.5, 0.85, 0.65, 0.6, 0.8, 0.45, 0.7]) }
        buttons()
        text("Inbox", side > 0 ? side + 8 : 36, 11.5)
        tools(3)
        let names: [CGFloat] = [0.52, 0.4, 0.58, 0.46, 0.5, 0.42, 0.55]
        for (index, name) in names.enumerated() {
            let y = 25 + 30 * CGFloat(index), left = side + 5, width = split - side - 10
            if index == 0 { fill(CGRect(x: left, y: y, width: width, height: 28), ink.opacity(isDark ? 0.13 : 0.075), corner: 4) }
            if index == 1 || index == 2 { dot(left + 4.5, y + 6.5, 3.6, Self.blue) }
            line(left + 9, y + 6.5, name * (width - 15), strong, height: 3)
            line(left + width - 15, y + 6.5, 10, height: 2.2)
            line(left + 9, y + 13.5, (name + 0.25) * (width - 15), ink.opacity(isDark ? 0.5 : 0.42))
            line(left + 9, y + 20, width - 17)
        }
        guard split < size.width else { return }
        fill(CGRect(x: split, y: 23, width: 0.5, height: size.height), faint)
        let left = split + 9, width = size.width - left - 9
        dot(left + 6, 34, 12, isDark ? Color(white: 0.42) : Color(white: 0.72))
        text("PK", left + 6, 34, 5, .bold, .white, anchor: .center)
        line(left + 16, 31.5, width * 0.42, strong, height: 3)
        line(left + 16, 37.5, width * 0.6)
        for (index, amount) in [0.42, 0, 0.96, 0.9, 0.72, 0, 0.92, 0.97, 0.6, 0, 0.88, 0.94, 0.4].enumerated() {
            line(left, 52 + 7 * CGFloat(index), width * amount)
        }
    }

    func notes() {
        let side: CGFloat = size.width > 200 ? 46 : 0, split = side + (size.width - side) * 0.38
        if side > 0 { list(width: side, chosen: 1, mark: Self.yellow, rows: [0.7, 0.5, 0.6, 0.85, 0.65, 0.45]) }
        buttons()
        if side == 0 { text("Notes", 36, 11.5) } else { text("Book", side + 8, 11.5) }
        tools(3)
        for index in 0..<6 {
            let y = 25 + 27 * CGFloat(index), left = side + 5, width = split - side - 10
            if index == 0 { fill(CGRect(x: left, y: y, width: width, height: 25), Self.yellow.opacity(isDark ? 0.5 : 0.75), corner: 4) }
            line(left + 6, y + 7.5, [0.4, 0.6, 0.45, 0.55, 0.35, 0.5][index] * (width - 12), strong, height: 3)
            line(left + 6, y + 14, width - 14, index == 0 ? ink.opacity(0.4) : nil)
            line(left + 6, y + 19.5, 0.5 * width, index == 0 ? ink.opacity(0.25) : ink.opacity(0.12), height: 2.2)
        }
        fill(CGRect(x: split, y: 23, width: 0.5, height: size.height), faint)
        let left = split + 10, width = size.width - left - 10
        text("Ideas", left, 33, 11, .bold, ink.opacity(0.85))
        line(left, 45, width)
        line(left, 51.5, width * 0.7)
        text("This week", left, 62.5, 7.5, .bold)
        for index in 0..<4 {
            let y = 73 + 10 * CGFloat(index)
            if index < 2 {
                dot(left + 3.5, y, 7, isDark ? Self.yellow : Color(red: 0.85, green: 0.63, blue: 0.1))
                var tick = Path()
                tick.addLines([CGPoint(x: left + 1.8, y: y + 0.1), CGPoint(x: left + 3, y: y + 1.4), CGPoint(x: left + 5.3, y: y - 1.4)])
                context.stroke(tick, with: .color(.white), lineWidth: 0.9)
            } else {
                context.stroke(Path(ellipseIn: CGRect(x: left + 0.4, y: y - 3.1, width: 6.2, height: 6.2)), with: .color(ink.opacity(0.3)), lineWidth: 0.7)
            }
            line(left + 11, y, [0.62, 0.5, 0.7, 0.42][index] * width, ink.opacity(isDark ? 0.5 : 0.4))
        }
        photo(CGRect(x: left, y: 114, width: width, height: 58))
    }

    /// A meadow under a blue sky.
    private func photo(_ rect: CGRect) {
        var picture = context
        picture.clip(to: Path(roundedRect: rect, cornerRadius: 4))
        picture.fill(Path(rect), with: .linearGradient(Gradient(colors: [Color(red: 0.36, green: 0.6, blue: 0.92), Color(red: 0.75, green: 0.88, blue: 0.97)]),
                                                      startPoint: rect.origin, endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
        var hill = Path(CGRect(x: rect.minX, y: rect.minY + rect.height * 0.62, width: rect.width, height: rect.height))
        hill.addEllipse(in: CGRect(x: rect.minX - 10, y: rect.minY + rect.height * 0.48, width: rect.width * 0.9, height: rect.height))
        picture.fill(hill, with: .color(Color(red: 0.4, green: 0.62, blue: 0.3)))
        for (x, y) in [(0.2, 0.74), (0.34, 0.86), (0.47, 0.7), (0.63, 0.82), (0.76, 0.76), (0.9, 0.88)] {
            let spot = CGRect(x: rect.minX + x * rect.width - 1.8, y: rect.minY + y * rect.height - 1.8, width: 3.6, height: 3.6)
            picture.fill(Path(ellipseIn: spot), with: .color(Self.red))
        }
    }

    func chat() {
        buttons()
        text("Chat", 36, 11.5)
        tools(3)
        fill(CGRect(x: 0, y: 23, width: size.width, height: 0.5), faint)
        let people = [Color(red: 0.72, green: 0.53, blue: 0.2), Self.purple, Color(red: 0.23, green: 0.5, blue: 0.76), Color(red: 0.8, green: 0.35, blue: 0.23),
                      Color(red: 0.32, green: 0.6, blue: 0.35)]
        let letters = ["JO", "AC", "MB", "PK", "SK"], width = min(size.width, 260) - 40
        var y: CGFloat = 36
        for (index, lines) in [[0.9], [0.64], [0.98, 0.45], [0.94, 0.99, 0.5], [0.7], [0.92, 0.36], [0.8]].enumerated() {
            let person = index % 5
            dot(17, y + 2.5, 14, people[person])
            text(letters[person], 17, y + 2.5, 5.5, .bold, .white, anchor: .center)
            line(29, y - 1, [38, 31, 44, 40, 34][person], strong, height: 3)
            line(33 + [38, 31, 44, 40, 34][person], y - 1, 11, height: 2.2)
            for (row, amount) in lines.enumerated() { line(29, y + 6 + 6.5 * CGFloat(row), width * amount, ink.opacity(isDark ? 0.42 : 0.34)) }
            y += 21 + 6.5 * CGFloat(lines.count - 1)
        }
    }

    func calendar() {
        buttons()
        text("December", 36, 11.5, 8, .bold)
        fill(CGRect(x: size.width - 47, y: 6.5, width: 40, height: 10), faint, corner: 5)
        text("Today", size.width - 27, 11.5, 6, .medium, anchor: .center)
        let gutter: CGFloat = size.width > 180 ? 18 : 5, day = (size.width - gutter) / 5, top: CGFloat = 40, hour: CGFloat = 19
        for (index, name) in ["Mon", "Tue", "Wed", "Thu", "Fri"].enumerated() {
            let x = gutter + day * CGFloat(index), isToday = index == 3, wide = day > 36
            if wide { text(name, x + day / 2 - 1, 31, 6, .medium, isToday ? Self.red : ink.opacity(0.5), anchor: .trailing) }
            if isToday { dot(x + day / 2 + (wide ? 7 : 0), 31, 11, Self.red) }
            text("\(14 + index)", x + day / 2 + (wide ? 7 : 0), 31, 6, .semibold, isToday ? .white : strong, anchor: .center)
            fill(CGRect(x: x, y: 25, width: 0.5, height: size.height), faint)
        }
        for row in 0..<16 { fill(CGRect(x: gutter - 3, y: top + hour * CGFloat(row), width: size.width, height: 0.5), faint) }
        if gutter > 10 { for row in 0..<16 { line(4, top + hour * CGFloat(row), 8, height: 2) } }
        let events: [(Int, Double, Double, Color)] = [
            (0, 0.15, 0.6, Self.blue), (1, 0.15, 0.6, Self.blue), (2, 0.15, 0.6, Self.blue), (3, 0.15, 0.6, Self.blue), (4, 0.15, 0.6, Self.blue),
            (0, 1.1, 1.9, Self.orange), (2, 0.85, 1.7, Self.orange), (1, 1.6, 1.1, Self.blue), (4, 0.85, 1.2, Self.blue), (3, 1.75, 0.65, Self.blue),
            (3, 2.8, 1.1, Self.purple), (0, 4.1, 1.1, Self.blue), (2, 4.1, 1.5, Self.blue), (3, 4.5, 2.1, Self.orange), (1, 5.5, 0.8, Self.green),
            (4, 5.1, 0.6, Self.green), (4, 3.2, 1.2, Self.purple),
        ]
        for (index, start, length, colour) in events {
            let rect = CGRect(x: gutter + day * CGFloat(index) + 1.5, y: top + hour * start, width: day - 3, height: hour * length - 1)
            fill(rect, page, corner: 2.5)
            fill(rect, colour.opacity(isDark ? 0.36 : 0.24), corner: 2.5)
            fill(CGRect(x: rect.minX, y: rect.minY, width: 1.8, height: rect.height), colour, corner: 0.9)
            line(rect.minX + 4.5, rect.minY + 5, (day - 10) * 0.8, colour.opacity(isDark ? 0.95 : 0.8), height: 2.4)
            if length > 1 { line(rect.minX + 4.5, rect.minY + 10, (day - 10) * 0.55, colour.opacity(0.5), height: 2.2) }
        }
        let now = top + hour * 1.42
        fill(CGRect(x: gutter + 3 * day, y: now - 0.6, width: day, height: 1.2), Self.red)
        dot(gutter + 3 * day, now, 4.2, Self.red)
    }

    func document() {
        fill(CGRect(origin: .zero, size: size), isDark ? Color(white: 0.17) : Color(white: 0.9))
        fill(CGRect(x: 0, y: 0, width: size.width, height: 23), page)
        buttons()
        text("Report.pdf", 36, 11.5)
        tools(2)
        let left = size.width * 0.08, width = size.width - 2 * left
        fill(CGRect(x: left, y: 31, width: width, height: size.height), isDark ? Color(white: 0.24) : .white, corner: 2)
        line(left + 12, 44, width * 0.4, strong, height: 4)
        for (index, amount) in [0.96, 0.9, 0.98, 0.55, 0, 0.94, 0.88, 0.7].enumerated() {
            line(left + 12, 55 + 7 * CGFloat(index), (width - 24) * amount)
        }
        for (index, bar) in [0.4, 0.55, 0.5, 0.95, 0.6].enumerated() {
            let height = 40 * bar
            fill(CGRect(x: left + 16 + 20 * CGFloat(index), y: 158 - height, width: 13, height: height), index == 3 ? Self.red.opacity(0.8) : soft, corner: 1)
        }
    }
}
