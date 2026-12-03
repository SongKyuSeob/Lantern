import Foundation
import SwiftData

/// 정한 요일마다 다시 나타나는 일 (2026-11-18 스펙). 할 일과 달리 끝내도 사라지지 않고, 다음 날엔 다시 안 한 상태다.
///
/// 오늘 했는지는 따로 저장하지 않고 "오늘 날짜의 `RoutineCheck`가 있나"로 판단한다.
/// 그래서 자정에 지울 것이 없고, 나중에 기기끼리 동기화해도 덮어쓰기 충돌이 없다.
/// CloudKit을 붙일 수 있도록 모든 속성에 기본값을 두고 고유 제약은 걸지 않는다
@Model
public final class Routine {
    public var id: UUID = UUID()
    public var title: String = ""
    /// 목록 순서. 작을수록 위. 평소 창의 "지금 할 루틴"도 이 순서를 따른다
    public var order: Double = 0
    /// 반복할 요일 (`RoutineWeekdays.rawValue`). 기본은 매일
    public var weekdays: Int = RoutineWeekdays.everyday.rawValue
    public var createdAt: Date = Date()
    /// 지운 시각. 지난 체크 기록 때문에 실제로 지우지 않는다
    public var archivedAt: Date?

    public init(title: String, order: Double, weekdays: RoutineWeekdays = .everyday, createdAt: Date = Date()) {
        self.title = title
        self.order = order
        self.weekdays = weekdays.rawValue
        self.createdAt = createdAt
    }

    public var repeatDays: RoutineWeekdays {
        get { RoutineWeekdays(rawValue: weekdays) }
        set { weekdays = newValue.rawValue }
    }
}

/// 루틴을 한 날. `day`는 루틴 하루의 날짜(그날 0시). 하루가 새벽에 바뀌게 해 두면 새벽에 한 것은 전날 날짜다 (`RoutineDay`)
@Model
public final class RoutineCheck {
    public var id: UUID = UUID()
    public var routineID: UUID = UUID()
    public var day: Date = Date()
    public var checkedAt: Date = Date()

    public init(routineID: UUID, day: Date, checkedAt: Date) {
        self.routineID = routineID
        self.day = day
        self.checkedAt = checkedAt
    }
}

/// 루틴의 하루가 바뀌는 시각 (2026-12-04). 새벽까지 깨어 있는 사람을 위해 0시 ~ 새벽 5시 중에 고른다.
/// 루틴에만 쓰고, 할 일 기한·기록 창의 날짜는 늘 0시 기준이다
public enum RoutineDay {
    public static let startHourKey = "routine.dayStartHour"
    public static let startHourRange = 0...5

    public static func clampedStartHour(_ hour: Int) -> Int {
        min(max(hour, startHourRange.lowerBound), startHourRange.upperBound)
    }

    /// `date`가 속한 루틴 하루의 날짜(그날 0시). 새벽 `startHour`시 전이면 전날이다
    public static func day(for date: Date, startHour: Int, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date.addingTimeInterval(-3600 * Double(clampedStartHour(startHour))))
    }
}

/// 반복 요일. 비트 순서는 `Calendar`의 weekday(일요일 1 … 토요일 7)를 따른다
public struct RoutineWeekdays: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue & 0b111_1111 }

    /// `Calendar` weekday 번호(일요일 1 … 토요일 7)로 만든다
    public init(weekday: Int) { self.init(rawValue: 1 << ((weekday - 1) % 7)) }

    public static let sunday = RoutineWeekdays(weekday: 1)
    public static let monday = RoutineWeekdays(weekday: 2)
    public static let tuesday = RoutineWeekdays(weekday: 3)
    public static let wednesday = RoutineWeekdays(weekday: 4)
    public static let thursday = RoutineWeekdays(weekday: 5)
    public static let friday = RoutineWeekdays(weekday: 6)
    public static let saturday = RoutineWeekdays(weekday: 7)

    public static let everyday = RoutineWeekdays(rawValue: 0b111_1111)
    public static let weekdays: RoutineWeekdays = [.monday, .tuesday, .wednesday, .thursday, .friday]
    public static let weekend: RoutineWeekdays = [.saturday, .sunday]

    /// 고르기 목록에 보여 줄 순서: 월요일부터 (weekday 번호)
    public static let mondayFirst = [2, 3, 4, 5, 6, 7, 1]

    /// 요일 전체 이름, 일요일부터: "일요일"…"토요일" / "Sunday"…"Saturday" (시스템 이름)
    public static func fullSymbols(_ language: AppLanguage = Localization.language) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Localization.locale(for: language)
        return calendar.weekdaySymbols
    }

    public func includes(_ date: Date, calendar: Calendar = .current) -> Bool {
        contains(RoutineWeekdays(weekday: calendar.component(.weekday, from: date)))
    }

    /// "매일", "평일", "주말", 그 밖은 월요일부터 "월·수·금" / "Mon·Wed·Fri". 비었으면 빈 글
    public func label(language: AppLanguage = Localization.language) -> String {
        switch self {
        case .everyday: return localized("매일", language)
        case .weekdays: return localized("평일", language)
        case .weekend: return localized("주말", language)
        default:
            let symbols = History.weekdaySymbols(language)
            return Self.mondayFirst
                .filter { contains(RoutineWeekdays(weekday: $0)) }
                .map { symbols[$0 - 1] }
                .joined(separator: "·")
        }
    }
}

/// 오늘 루틴 진행. 평소 창 한 줄과 펼친 창 제목 줄("루틴 2/4")에 쓴다
public struct RoutineProgress: Equatable {
    /// 오늘 요일에 해당하는 루틴, 목록 순서대로
    public let routines: [Routine]
    /// 오늘 한 루틴의 id
    public let doneIDs: Set<UUID>

    public init(routines: [Routine], doneIDs: Set<UUID>) {
        self.routines = routines
        self.doneIDs = doneIDs.intersection(routines.map(\.id))
    }

    public var total: Int { routines.count }
    public var doneCount: Int { doneIDs.count }
    public var isEmpty: Bool { routines.isEmpty }
    public var isComplete: Bool { !routines.isEmpty && doneCount == total }

    /// 지금 할 루틴: 목록 순서에서 아직 안 한 첫 번째. 순서를 건너뛰어 끝내도 빠뜨린 앞 루틴이 계속 "지금"이다
    public var current: Routine? { routines.first { !doneIDs.contains($0.id) } }

    public func isDone(_ routine: Routine) -> Bool { doneIDs.contains(routine.id) }

    public static func == (lhs: RoutineProgress, rhs: RoutineProgress) -> Bool {
        lhs.routines.map(\.id) == rhs.routines.map(\.id) && lhs.doneIDs == rhs.doneIDs
    }

    /// 화면에서 `@Query`로 받은 루틴·체크로 그날 진행을 만든다. `routines`는 목록 순서대로 넘긴다
    public init(routines: [Routine], checks: [RoutineCheck], on date: Date, startHour: Int = 0, calendar: Calendar = .current) {
        let day = RoutineDay.day(for: date, startHour: startHour, calendar: calendar)
        self.init(
            routines: routines.filter { $0.archivedAt == nil && $0.repeatDays.includes(day, calendar: calendar) },
            doneIDs: Set(checks.filter { calendar.isDate($0.day, inSameDayAs: day) }.map(\.routineID))
        )
    }
}

public extension Routine {
    /// 지우지 않은 루틴
    static var activePredicate: Predicate<Routine> {
        #Predicate<Routine> { routine in routine.archivedAt == nil }
    }
}

/// 루틴 읽기·바꾸기. 할 일과 같은 저장소(`TodoStore.container`)를 쓴다
@MainActor
public extension TodoStore {
    // MARK: - 읽기

    /// 지우지 않은 루틴, 목록 순서대로
    func routines() -> [Routine] {
        let descriptor = FetchDescriptor<Routine>(
            predicate: Routine.activePredicate,
            sortBy: [SortDescriptor(\.order), SortDescriptor(\.createdAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 그날 한 루틴의 id. 같은 날 체크가 둘 있어도(동기화) 하나로 친다
    func checkedRoutineIDs(on date: Date, startHour: Int = 0, calendar: Calendar = .current) -> Set<UUID> {
        Set(checks(onDay: RoutineDay.day(for: date, startHour: startHour, calendar: calendar), calendar: calendar).map(\.routineID))
    }

    /// 오늘(그날) 루틴 진행
    func routineProgress(on date: Date = Date(), startHour: Int = 0, calendar: Calendar = .current) -> RoutineProgress {
        let day = RoutineDay.day(for: date, startHour: startHour, calendar: calendar)
        return RoutineProgress(
            routines: routines().filter { $0.repeatDays.includes(day, calendar: calendar) },
            doneIDs: Set(checks(onDay: day, calendar: calendar).map(\.routineID))
        )
    }

    /// 기록 창에 보여 줄 한 루틴 전부 (지운 루틴 포함). 루틴 이름은 지금 이름을 쓴다
    func routineHistory() -> [HistoryRoutine] {
        let titles = Dictionary(
            ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).map { ($0.id, $0.title) },
            uniquingKeysWith: { first, _ in first }
        )
        return History.routines(checks: (try? context.fetch(FetchDescriptor<RoutineCheck>())) ?? [], titles: titles)
    }

    // MARK: - 바꾸기

    /// 앞뒤 공백을 지운 이름이 비어 있으면 추가하지 않는다. 목록 맨 아래에 붙는다
    @discardableResult
    func addRoutine(_ title: String, weekdays: RoutineWeekdays = .everyday, now: Date = Date()) -> Routine? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !weekdays.isEmpty else { return nil }
        let routine = Routine(title: trimmed, order: (routines().last?.order ?? -1) + 1, weekdays: weekdays, createdAt: now)
        context.insert(routine)
        saveRoutines()
        return routine
    }

    /// 이름을 비우면 바꾸지 않는다 (루틴은 지우기를 따로 둔다)
    func renameRoutine(_ routine: Routine, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != routine.title else { return }
        routine.title = trimmed
        saveRoutines()
    }

    /// 요일을 하나도 안 고르면 바꾸지 않는다
    func setWeekdays(_ routine: Routine, _ weekdays: RoutineWeekdays) {
        guard !weekdays.isEmpty, weekdays != routine.repeatDays else { return }
        routine.repeatDays = weekdays
        saveRoutines()
    }

    /// 목록에서 지운다. 지난 체크 기록은 남는다
    func archiveRoutine(_ routine: Routine, now: Date = Date()) {
        guard routine.archivedAt == nil else { return }
        routine.archivedAt = now
        saveRoutines()
    }

    /// `anchor` 바로 앞으로 옮긴다. `anchor`가 `nil`이면 맨 뒤로. 자기 앞으로 옮기면 그대로 둔다
    func moveRoutine(_ routine: Routine, before anchor: Routine?) {
        guard anchor?.id != routine.id else { return }
        var list = routines().filter { $0.id != routine.id }
        let index = anchor.flatMap { anchor in list.firstIndex { $0.id == anchor.id } } ?? list.count
        list.insert(routine, at: index)
        for (index, routine) in list.enumerated() {
            routine.order = Double(index)
        }
        saveRoutines()
    }

    /// 그날 했다고 표시하거나 지운다. 지울 때는 그날 체크를 모두 지운다 (동기화로 둘 생겼을 때 대비)
    func setRoutineChecked(_ routine: Routine, _ checked: Bool, now: Date = Date(), startHour: Int = 0, calendar: Calendar = .current) {
        let day = RoutineDay.day(for: now, startHour: startHour, calendar: calendar)
        let existing = checks(onDay: day, calendar: calendar).filter { $0.routineID == routine.id }
        if checked {
            guard existing.isEmpty else { return }
            context.insert(RoutineCheck(routineID: routine.id, day: day, checkedAt: now))
        } else {
            guard !existing.isEmpty else { return }
            existing.forEach(context.delete)
        }
        saveRoutines()
    }

    // MARK: - 내부

    /// 루틴 하루(`day`, 그날 0시)의 체크
    private func checks(onDay day: Date, calendar: Calendar) -> [RoutineCheck] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let descriptor = FetchDescriptor<RoutineCheck>(
            predicate: #Predicate { check in check.day >= start && check.day < end }
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    private func saveRoutines() {
        try? context.save()
    }
}
