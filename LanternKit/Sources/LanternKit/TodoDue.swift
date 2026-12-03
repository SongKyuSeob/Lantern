import Foundation

/// 할 일 기한: 임박 판단, 화면 순서, 표시 글자
public enum TodoDue {
    /// 설정에서 고르는 임박 기준 (기한 며칠 전부터 임박인지). 0은 당일
    public static let soonDayOptions = [0, 1, 2, 3, 7]
    public static let defaultSoonDays = 1
    /// 임박 기준을 저장하는 UserDefaults 키
    public static let soonDaysKey = "todo.dueSoonDays"

    /// 기한이 `days`일 안으로 다가왔거나 이미 지났는지
    public static func isSoon(_ dueDate: Date, now: Date, days: Int, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        guard let limit = calendar.date(byAdding: .day, value: days, to: today) else { return false }
        return calendar.startOfDay(for: dueDate) <= limit
    }

    /// 화면에 보여 줄 순서. 임박한 할 일을 기한이 빠른 것부터 맨 위에 모으고, 그다음 중요한 할 일, 나머지 순이다.
    /// 중요·나머지 묶음 안에서는 받은 순서(끌어서 정한 순서) 그대로 둔다. `items`는 끌어서 정한 순서대로 넘긴다
    public static func arrange(
        _ items: [TodoItem], now: Date, days: Int, calendar: Calendar = .current
    ) -> (soon: [TodoItem], important: [TodoItem], rest: [TodoItem]) {
        var soon: [(offset: Int, item: TodoItem, due: Date)] = []
        var important: [TodoItem] = []
        var rest: [TodoItem] = []
        for (offset, item) in items.enumerated() {
            if let due = item.dueDate, isSoon(due, now: now, days: days, calendar: calendar) {
                soon.append((offset, item, due))
            } else if item.isImportant {
                important.append(item)
            } else {
                rest.append(item)
            }
        }
        // 같은 날이면 시간 정한 것이 시각 순으로 먼저, 시간 없는 것은 그날 맨 뒤. 그래도 같으면 끌어서 정한 순서
        soon.sort { (sortKey($0.item, calendar: calendar), $0.offset) < (sortKey($1.item, calendar: calendar), $1.offset) }
        return (soon.map(\.item), important, rest)
    }

    /// 시간 없는 기한은 그날 끝으로 쳐서, 같은 날 시간 정한 기한 뒤에 오게 한다
    private static func sortKey(_ item: TodoItem, calendar: Calendar) -> Date {
        guard let due = item.dueDate else { return .distantFuture }
        if item.dueHasTime { return due }
        let day = calendar.startOfDay(for: due)
        return calendar.date(byAdding: .day, value: 1, to: day)?.addingTimeInterval(-1) ?? day
    }

    /// 목록에 보이는 기한 글자. 시간을 정했으면 남은 정도에 따라 바꾼다 (2026-11-30):
    /// - 오늘(지났어도): "오후 3:00"
    /// - 내일이고 24시간이 안 남았으면: "내일 오전 10:00"
    /// - 그 밖: 날짜 "12/3" (시간 없는 기한과 같다)
    public static func label(
        _ dueDate: Date, hasTime: Bool, now: Date, calendar: Calendar = .current,
        language: AppLanguage = Localization.language
    ) -> String {
        if hasTime {
            let clock = History.clock(dueDate, calendar: calendar, language: language)
            if calendar.isDate(dueDate, inSameDayAs: now) { return clock }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
               calendar.isDate(dueDate, inSameDayAs: tomorrow), dueDate.timeIntervalSince(now) < 86_400 {
                return localized("내일", language) + " " + clock
            }
        }
        return label(dueDate, now: now, calendar: calendar)
    }

    /// "11/7". 올해가 아니면 "2027/1/5"
    public static func label(_ dueDate: Date, now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: dueDate)
        let monthDay = "\(parts.month ?? 0)/\(parts.day ?? 0)"
        return parts.year == calendar.component(.year, from: now) ? monthDay : "\(parts.year ?? 0)/" + monthDay
    }

    /// 남은 날: "오늘", "내일", "3일 남음", "2일 지남" / "Today", "Tomorrow", "3 days left", "2 days overdue"
    public static func remainingText(
        _ dueDate: Date, now: Date, calendar: Calendar = .current, language: AppLanguage = Localization.language
    ) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: dueDate)).day ?? 0
        switch days {
        case 0: return localized("오늘", language)
        case 1: return localized("내일", language)
        case ..<0: return localized("\(-days)일 지남", language)
        default: return localized("\(days)일 남음", language)
        }
    }

    /// 달력 한 달치 칸. 늘 6주(42칸)라 달이 바뀌어도 크기가 같다. 그달이 아닌 칸은 `nil`
    public static func monthGrid(containing date: Date, calendar: Calendar = .current) -> [[Date?]] {
        guard let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date)),
              let dayCount = calendar.range(of: .day, in: .month, for: first)?.count
        else { return [] }
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let cells: [Date?] = (0..<42).map { index in
            let day = index - leading
            guard day >= 0, day < dayCount else { return nil }
            return calendar.date(byAdding: .day, value: day, to: first)
        }
        return stride(from: 0, to: 42, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// 설정 선택지 이름: "당일", "1일 전", "1주 전" / "On the due date", "1 day before", "1 week before"
    public static func soonDaysTitle(_ days: Int, language: AppLanguage = Localization.language) -> String {
        switch days {
        case 0: localized("당일", language)
        case 7: localized("1주 전", language)
        default: localized("\(days)일 전", language)
        }
    }
}
