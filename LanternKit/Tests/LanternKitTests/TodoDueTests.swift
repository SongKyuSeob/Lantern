import Foundation
import LanternKit
import Testing

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar
}()

private func day(_ month: Int, _ day: Int, year: Int = 2026, hour: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@MainActor
@Suite("할 일 기한")
struct TodoDueTests {
    /// 지금은 2026-11-04 오후 3시
    private let now = day(11, 4, hour: 15)

    @Test("임박 기준 안이거나 이미 지난 기한은 임박", arguments: [
        (day(11, 3), 0, true),
        (day(11, 4), 0, true),
        (day(11, 5), 0, false),
        (day(11, 5), 1, true),
        (day(11, 6), 1, false),
        (day(11, 11), 7, true),
        (day(11, 12), 7, false),
    ])
    func isSoon(_ input: (Date, Int, Bool)) {
        #expect(TodoDue.isSoon(input.0, now: now, days: input.1, calendar: calendar) == input.2)
    }

    @Test("임박한 할 일은 기한 순으로 위에, 나머지는 끌어서 정한 순서 그대로") func arrange() throws {
        let store = TodoStore(container: try TodoStore.makeContainer(url: nil))
        let items = ["가", "나", "다", "라", "마"].compactMap { store.add($0) }
        store.setDueDate(items[1], to: day(11, 5), calendar: calendar)  // 나: 내일 (임박)
        store.setDueDate(items[3], to: day(11, 2), calendar: calendar)  // 라: 지남 (임박)
        store.setDueDate(items[4], to: day(11, 20), calendar: calendar) // 마: 멀었음
        let arranged = TodoDue.arrange(store.openItems(), now: now, days: 1, calendar: calendar)
        #expect(arranged.soon.map(\.title) == ["라", "나"])
        #expect(arranged.important.isEmpty)
        #expect(arranged.rest.map(\.title) == ["가", "다", "마"])
    }

    @Test("중요한 할 일은 임박한 할 일 다음, 나머지 위. 임박하면 임박 묶음에 들어간다") func arrangeImportant() throws {
        let store = TodoStore(container: try TodoStore.makeContainer(url: nil))
        let items = ["가", "나", "다", "라", "마"].compactMap { store.add($0) }
        store.setDueDate(items[0], to: day(11, 5), calendar: calendar)  // 가: 임박
        store.setImportant(items[1], true)                              // 나: 중요, 임박 아님
        store.setDueDate(items[2], to: day(11, 4), calendar: calendar)  // 다: 임박 + 중요
        store.setImportant(items[2], true)
        store.setImportant(items[4], true)                              // 마: 중요
        let arranged = TodoDue.arrange(store.openItems(), now: now, days: 1, calendar: calendar)
        #expect(arranged.soon.map(\.title) == ["다", "가"])
        #expect(arranged.important.map(\.title) == ["나", "마"])
        #expect(arranged.rest.map(\.title) == ["라"])
    }

    @Test("시간 정한 기한: 오늘은 시각, 내일 24시간 안은 내일+시각, 그 밖은 날짜", arguments: [
        (day(11, 4, hour: 18), "오후 6:00"),        // 오늘
        (day(11, 4, hour: 9), "오전 9:00"),         // 오늘인데 지남
        (day(11, 5, hour: 10), "내일 오전 10:00"),  // 내일, 19시간 남음
        (day(11, 5, hour: 16), "11/5"),             // 내일이지만 25시간 남음
        (day(11, 3, hour: 20), "11/3"),             // 어제 지남
        (day(11, 9, hour: 10), "11/9"),
    ])
    func timedLabel(_ input: (Date, String)) {
        #expect(TodoDue.label(input.0, hasTime: true, now: now, calendar: calendar, language: .korean) == input.1)
    }

    @Test("시간 안 정한 기한은 오늘이어도 날짜") func untimedLabel() {
        #expect(TodoDue.label(day(11, 4), hasTime: false, now: now, calendar: calendar, language: .korean) == "11/4")
    }

    @Test("시간을 정하면 분까지 남기고, 안 정하면 그날 0시") func setDueTime() throws {
        let store = TodoStore(container: try TodoStore.makeContainer(url: nil))
        let item = try #require(store.add("가"))
        store.setDueDate(item, to: day(11, 5, hour: 10).addingTimeInterval(30 * 60 + 42), hasTime: true, calendar: calendar)
        #expect(item.dueDate == day(11, 5, hour: 10).addingTimeInterval(30 * 60))
        #expect(item.dueHasTime)
        store.setDueDate(item, to: day(11, 5, hour: 10), calendar: calendar)
        #expect(item.dueDate == day(11, 5))
        #expect(!item.dueHasTime)
    }

    @Test("임박한 같은 날 기한은 시각 순, 시간 없는 것은 그날 맨 뒤") func arrangeTimed() throws {
        let store = TodoStore(container: try TodoStore.makeContainer(url: nil))
        let items = ["가", "나", "다", "라"].compactMap { store.add($0) }
        store.setDueDate(items[0], to: day(11, 5), calendar: calendar)                         // 내일, 시간 없음
        store.setDueDate(items[1], to: day(11, 5, hour: 18), hasTime: true, calendar: calendar) // 내일 18시
        store.setDueDate(items[2], to: day(11, 5, hour: 9), hasTime: true, calendar: calendar)  // 내일 9시
        store.setDueDate(items[3], to: day(11, 4), calendar: calendar)                         // 오늘, 시간 없음
        let arranged = TodoDue.arrange(store.openItems(), now: now, days: 1, calendar: calendar)
        #expect(arranged.soon.map(\.title) == ["라", "다", "나", "가"])
    }

    @Test("기한 표시: 올해는 월/일, 다른 해는 연도까지") func label() {
        #expect(TodoDue.label(day(11, 7), now: now, calendar: calendar) == "11/7")
        #expect(TodoDue.label(day(1, 5, year: 2027), now: now, calendar: calendar) == "2027/1/5")
    }

    @Test("남은 날 문구", arguments: [(day(11, 4), "오늘"), (day(11, 5), "내일"), (day(11, 7), "3일 남음"), (day(11, 2), "2일 지남")])
    func remaining(_ input: (Date, String)) {
        #expect(TodoDue.remainingText(input.0, now: now, calendar: calendar, language: .korean) == input.1)
    }

    @Test("영어 남은 날 문구", arguments: [(day(11, 4), "Today"), (day(11, 5), "Tomorrow"), (day(11, 7), "3 days left"), (day(11, 3), "1 day overdue"), (day(11, 2), "2 days overdue")])
    func remainingEnglish(_ input: (Date, String)) {
        #expect(TodoDue.remainingText(input.0, now: now, calendar: calendar, language: .english) == input.1)
    }

    @Test("달력은 늘 6주, 그달 1일은 요일 칸에 맞춘다") func monthGrid() {
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        let grid = TodoDue.monthGrid(containing: day(11, 20), calendar: sundayFirst)
        #expect(grid.count == 6 && grid.allSatisfy { $0.count == 7 })
        // 2026년 11월 1일은 일요일
        #expect(grid[0][0] == day(11, 1))
        #expect(grid.flatMap { $0 }.compactMap { $0 }.count == 30)
        #expect(grid[4][1] == day(11, 30))
        #expect(grid[4][2] == nil)
    }

    @Test("Markdown에 기한을 붙인다") func markdown() {
        let days = History.days(
            todos: [HistoryTodo(title: "발표 자료", isDone: true, completedAt: day(11, 4, hour: 10), hiddenAt: nil, dueDate: day(11, 7))],
            awake: [],
            calendar: calendar
        )
        let text = History.markdown(for: days.values.first!, calendar: calendar, language: .korean)
        #expect(text.contains("- [x] 발표 자료 (기한 2026-11-07)"))
    }
}
