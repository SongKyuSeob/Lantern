import Foundation

/// 기록 창에 쓰는 할 일 하나 (저장 모델과 떨어진 값)
public struct HistoryTodo: Equatable, Sendable {
    public let title: String
    public let isDone: Bool
    public let completedAt: Date?
    public let hiddenAt: Date?
    public let note: String
    public let dueDate: Date?
    public let isImportant: Bool
    public let dueHasTime: Bool

    public init(
        title: String, isDone: Bool, completedAt: Date?, hiddenAt: Date?, note: String = "", dueDate: Date? = nil,
        isImportant: Bool = false, dueHasTime: Bool = false
    ) {
        self.title = title
        self.dueHasTime = dueHasTime
        self.isImportant = isImportant
        self.note = note
        self.dueDate = dueDate
        self.isDone = isDone
        self.completedAt = completedAt
        self.hiddenAt = hiddenAt
    }

    /// 검색어가 제목이나 메모에 들어 있는지
    public func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query) || note.localizedCaseInsensitiveContains(query)
    }
}

/// 기록 창에 쓰는 깨어 있기 한 번
public struct HistoryAwake: Equatable, Sendable {
    public let startedAt: Date
    public let endedAt: Date
    public let optionLabel: String
    public let usedLidMode: Bool

    public init(startedAt: Date, endedAt: Date, optionLabel: String, usedLidMode: Bool) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.optionLabel = optionLabel
        self.usedLidMode = usedLidMode
    }

    public var duration: TimeInterval { max(0, endedAt.timeIntervalSince(startedAt)) }
}

/// 기록 창에 쓰는 한 루틴 하나. `day`는 루틴 하루의 날짜(그날 0시)라, 하루를 새벽에 바꿔 두면 새벽에 한 것도 전날에 든다
public struct HistoryRoutine: Equatable, Sendable {
    public let title: String
    public let day: Date
    public let checkedAt: Date

    public init(title: String, day: Date, checkedAt: Date) {
        self.title = title
        self.day = day
        self.checkedAt = checkedAt
    }
}

/// 하루치 기록
public struct HistoryDay: Equatable, Sendable {
    public let day: Date
    public internal(set) var completed: [HistoryTodo] = []
    public internal(set) var removed: [HistoryTodo] = []
    public internal(set) var awake: [HistoryAwake] = []
    /// 그날 한 루틴 (못 한 루틴은 넣지 않는다, 2026-12-04)
    public internal(set) var routines: [HistoryRoutine] = []

    public var awakeDuration: TimeInterval { awake.reduce(0) { $0 + $1.duration } }

    /// 조건에 맞는 할 일만 남긴 하루 (검색 결과용). 깨어 있기는 그대로 둔다
    public func filteringTodos(_ isIncluded: (HistoryTodo) -> Bool) -> HistoryDay {
        var copy = self
        copy.completed = completed.filter(isIncluded)
        copy.removed = removed.filter(isIncluded)
        return copy
    }
    public var isEmpty: Bool { completed.isEmpty && removed.isEmpty && awake.isEmpty && routines.isEmpty }
}

/// 잔디 색을 무엇으로 정할지
public enum HistoryMetric: String, CaseIterable, Sendable {
    /// 그날 끝낸 할 일 수
    case todos
    /// 그날 깨어 있던 시간
    case awake
}

/// 기록 창에서 보여 줄 할 일 종류
public enum HistoryFilter: String, CaseIterable, Sendable {
    case all
    case completed
    case removed
}

/// 날짜별 묶기, 잔디 칸과 진하기, Markdown 내보내기
public enum History {
    /// 할 일은 끝낸 날(끝낸 일) 또는 치운 날(지운 일)에, 깨어 있기는 시작한 날에, 루틴은 루틴 하루의 날짜에 넣는다
    public static func days(
        todos: [HistoryTodo], awake: [HistoryAwake], routines: [HistoryRoutine] = [], calendar: Calendar = .current
    ) -> [Date: HistoryDay] {
        var result: [Date: HistoryDay] = [:]
        func update(_ date: Date, _ change: (inout HistoryDay) -> Void) {
            let day = calendar.startOfDay(for: date)
            var value = result[day] ?? HistoryDay(day: day)
            change(&value)
            result[day] = value
        }
        for todo in todos {
            if todo.isDone, let completedAt = todo.completedAt {
                update(completedAt) { $0.completed.append(todo) }
            } else if !todo.isDone, let hiddenAt = todo.hiddenAt {
                update(hiddenAt) { $0.removed.append(todo) }
            }
        }
        for record in awake {
            update(record.startedAt) { $0.awake.append(record) }
        }
        for routine in routines {
            update(routine.day) { $0.routines.append(routine) }
        }
        for (day, var value) in result {
            value.routines.sort { $0.checkedAt < $1.checkedAt }
            value.completed.sort { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
            value.removed.sort { ($0.hiddenAt ?? .distantPast) < ($1.hiddenAt ?? .distantPast) }
            value.awake.sort { $0.startedAt < $1.startedAt }
            result[day] = value
        }
        return result
    }

    /// 저장된 체크를 기록용으로 바꾼다. 같은 루틴·같은 날 체크가 둘이면(동기화) 하나만, 이름을 모르는 루틴은 뺀다
    public static func routines(checks: [RoutineCheck], titles: [UUID: String], calendar: Calendar = .current) -> [HistoryRoutine] {
        var seen = Set<String>()
        return checks.sorted { $0.checkedAt < $1.checkedAt }.compactMap { check in
            let day = calendar.startOfDay(for: check.day)
            guard let title = titles[check.routineID],
                  seen.insert("\(check.routineID)|\(day.timeIntervalSince1970)").inserted
            else { return nil }
            return HistoryRoutine(title: title, day: day, checkedAt: check.checkedAt)
        }
    }

    /// 잔디 칸. 바깥 배열은 주(오래된 것부터), 안쪽은 그 주의 7일(주의 첫날부터).
    /// 오늘 이후는 `nil`
    public static func grid(endingAt today: Date, weeks: Int, calendar: Calendar = .current) -> [[Date?]] {
        let todayStart = calendar.startOfDay(for: today)
        let weekday = calendar.component(.weekday, from: todayStart)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        guard let thisWeekStart = calendar.date(byAdding: .day, value: -offset, to: todayStart),
              let firstWeekStart = calendar.date(byAdding: .day, value: -7 * (weeks - 1), to: thisWeekStart)
        else { return [] }
        return (0..<weeks).map { week in
            (0..<7).map { day -> Date? in
                guard let date = calendar.date(byAdding: .day, value: week * 7 + day, to: firstWeekStart),
                      date <= todayStart
                else { return nil }
                return date
            }
        }
    }

    /// 한 해의 잔디 칸 (GitHub처럼 1월 1일이 든 주부터 12월 31일이 든 주까지).
    /// 그해가 아닌 날은 `nil`. 오늘 이후도 칸은 있다 (화면에서 옅게 그린다)
    public static func grid(year: Int, calendar: Calendar = .current) -> [[Date?]] {
        guard let first = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let last = calendar.date(from: DateComponents(year: year, month: 12, day: 31))
        else { return [] }
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: first) else { return [] }
        var weeks: [[Date?]] = []
        var weekStart = start
        while weekStart <= last {
            weeks.append((0..<7).map { day -> Date? in
                guard let date = calendar.date(byAdding: .day, value: day, to: weekStart),
                      date >= first, date <= last
                else { return nil }
                return date
            })
            guard let next = calendar.date(byAdding: .day, value: 7, to: weekStart) else { break }
            weekStart = next
        }
        return weeks
    }

    /// 기록이 있는 가장 이른 해. 기록이 없으면 `nil`
    public static func earliestYear(in days: [Date: HistoryDay], calendar: Calendar = .current) -> Int? {
        days.keys.min().map { calendar.component(.year, from: $0) }
    }

    public static func value(of day: HistoryDay?, metric: HistoryMetric) -> Double {
        guard let day else { return 0 }
        switch metric {
        case .todos: return Double(day.completed.count)
        case .awake: return day.awakeDuration / 3600
        }
    }

    /// 0(없음) ~ 4(가장 많음). 보이는 기간에서 가장 많은 날을 4로 본다
    public static func level(_ value: Double, max: Double) -> Int {
        guard value > 0, max > 0 else { return 0 }
        return min(4, Swift.max(1, Int((value / max * 4).rounded(.up))))
    }

    // MARK: - Markdown

    /// 하루치 기록을 Markdown으로. Obsidian·Notion에 붙여 넣으면 체크리스트로 보인다
    public static func markdown(
        for day: HistoryDay, filter: HistoryFilter = .all, calendar: Calendar = .current,
        language: AppLanguage = Localization.language
    ) -> String {
        var lines = ["## \(dateTitle(day.day, calendar: calendar, language: language))"]
        if filter != .removed, !day.completed.isEmpty {
            lines.append("")
            lines.append("### " + localized("끝낸 일", language))
            lines += day.completed.flatMap {
                ["- [x] \(markdownTitle($0))" + dueSuffix($0, calendar: calendar, language: language)] + noteLines($0.note)
            }
        }
        if filter != .removed, !day.routines.isEmpty {
            lines.append("")
            lines.append("### " + localized("루틴", language))
            lines += day.routines.map { "- [x] \($0.title)" }
        }
        if filter != .completed, !day.removed.isEmpty {
            lines.append("")
            lines.append("### " + localized("지운 일", language))
            lines += day.removed.flatMap {
                ["- [ ] ~~\(markdownTitle($0))~~" + dueSuffix($0, calendar: calendar, language: language)] + noteLines($0.note)
            }
        }
        if filter == .all, !day.awake.isEmpty {
            lines.append("")
            lines.append("### " + localized("깨어 있기", language) + " · \(durationText(day.awakeDuration, language: language))")
            lines += day.awake.map { record in
                let range = timeRange(record.startedAt, record.endedAt, calendar: calendar, language: language)
                var line = "- \(range) (\(durationText(record.duration, language: language)))"
                let option = optionLabel(record.optionLabel, language: language)
                if !option.isEmpty { line += " · \(option)" }
                if record.usedLidMode { line += " · " + localized("뚜껑 닫아도 유지", language) }
                return line
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 중요한 할 일은 굵게
    private static func markdownTitle(_ todo: HistoryTodo) -> String {
        todo.isImportant ? "**\(todo.title)**" : todo.title
    }

    /// " (기한 2026-11-07)", " (due 2026-11-07)", 시간을 정했으면 " (기한 2026-11-07 15:00)". 기한이 없으면 빈 글
    private static func dueSuffix(_ todo: HistoryTodo, calendar: Calendar, language: AppLanguage) -> String {
        guard let dueDate = todo.dueDate else { return "" }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
        var date = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        if todo.dueHasTime { date += String(format: " %02d:%02d", parts.hour ?? 0, parts.minute ?? 0) }
        return " (" + localized("기한", language) + " \(date))"
    }

    /// 메모는 할 일 아래 한 단계 들여쓴 목록으로 붙인다 (빈 줄은 뺀다)
    private static func noteLines(_ note: String) -> [String] {
        note.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "  - \($0)" }
    }

    /// "2026-10-29 (수)", "2026-10-29 (Thu)"
    public static func dateTitle(_ date: Date, calendar: Calendar = .current, language: AppLanguage = Localization.language) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let weekday = weekdaySymbols(language)[((parts.weekday ?? 1) - 1) % 7]
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0) + " (\(weekday))"
    }

    /// 요일 짧은 이름, 일요일부터: "일"…"토" / "Sun"…"Sat" (시스템 이름)
    public static func weekdaySymbols(_ language: AppLanguage = Localization.language) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Localization.locale(for: language)
        return calendar.shortWeekdaySymbols
    }

    /// "오후 3:05", "3:05 PM" (시스템 시각 형식)
    public static func clock(_ date: Date, calendar: Calendar = .current, language: AppLanguage = Localization.language) -> String {
        date.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: Localization.locale(for: language), calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    /// "오후 1:05 ~ 오후 3:10" / "1:05 PM – 3:10 PM"
    public static func timeRange(_ start: Date, _ end: Date, calendar: Calendar = .current, language: AppLanguage = Localization.language) -> String {
        let start = clock(start, calendar: calendar, language: language)
        let end = clock(end, calendar: calendar, language: language)
        return String(
            localized: "time.range", defaultValue: "\(start) ~ \(end)",
            bundle: language.bundle, locale: Localization.locale(for: language), comment: "시작 시각과 끝 시각 사이"
        )
    }

    /// 오늘 그 시각을 `clock(_:)` 형식으로
    public static func clock(hour: Int, minute: Int, calendar: Calendar = .current, language: AppLanguage = Localization.language) -> String {
        let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        return clock(date, calendar: calendar, language: language)
    }

    /// "2시간 5분", "45분" / "2 hr, 5 min", "45 min" (시스템 기간 형식, 분 단위로 버림)
    public static func durationText(_ interval: TimeInterval, language: AppLanguage = Localization.language) -> String {
        let minutes = Int(interval / 60)
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(Localization.locale(for: language)))
    }

    /// 기록에 남은 옵션 이름을 지금 화면 언어로 바꾼다. 기록은 그때 화면 언어로 저장돼 있다.
    /// 알아볼 수 없는 이름은 그대로 둔다
    public static func optionLabel(_ stored: String, language: AppLanguage = Localization.language) -> String {
        let hours = /^(\d+)(?:시간| Hours?)$/
        let until = /^(?:Until )?(내일 |tomorrow )?(?:(오전|오후) (\d{1,2}):(\d{2})|(\d{1,2}):(\d{2})[ \u{202F}](AM|PM))(?:까지)?$/
        switch stored {
        case "계속", "Always": return localized("계속", language)
        case "에이전트가 끝날 때까지", "Until agents finish": return localized("에이전트가 끝날 때까지", language)
        default: break
        }
        if let match = stored.wholeMatch(of: hours), let count = Int(match.1) {
            return localized("\(count)시간", language)
        }
        if let match = stored.wholeMatch(of: until) {
            let isTomorrow = match.1 != nil
            let isPM: Bool
            let hour12: Int
            let minute: Int
            if let period = match.2, let h = Int(match.3 ?? ""), let m = Int(match.4 ?? "") {
                isPM = period == "오후"; hour12 = h; minute = m  // 번역 안 함: 저장된 한국어 기록을 읽는다
            } else if let h = Int(match.5 ?? ""), let m = Int(match.6 ?? "") {
                isPM = match.7 == "PM"; hour12 = h; minute = m
            } else {
                return stored
            }
            let hour = (hour12 % 12) + (isPM ? 12 : 0)
            return untilText(clock(hour: hour, minute: minute, language: language), tomorrow: isTomorrow, language: language)
        }
        return stored
    }

    /// "오후 4:30까지", "내일 오전 7:00까지" / "Until 4:30 PM", "Until tomorrow 7:00 AM"
    public static func untilText(_ time: String, tomorrow: Bool, language: AppLanguage = Localization.language) -> String {
        tomorrow ? localized("내일 \(time)까지", language) : localized("\(time)까지", language)
    }
}
