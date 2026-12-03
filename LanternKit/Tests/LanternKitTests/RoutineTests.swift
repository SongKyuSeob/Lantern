import Foundation
import LanternKit
import SwiftData
import Testing

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar
}()

private func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

@MainActor
@Suite("루틴")
struct RoutineTests {
    /// 2026-12-03 (목) 오전 9시
    private let thursday = day(12, 3, hour: 9)

    private func makeStore() throws -> TodoStore {
        TodoStore(container: try TodoStore.makeContainer(url: nil))
    }

    @Test("빈 이름·요일 없는 루틴은 만들지 않고, 새 루틴은 매일로 맨 아래에 붙는다") func add() throws {
        let store = try makeStore()
        #expect(store.addRoutine("  ") == nil)
        #expect(store.addRoutine("물", weekdays: []) == nil)
        store.addRoutine(" 영어 단어 ")
        store.addRoutine("일기")
        #expect(store.routines().map(\.title) == ["영어 단어", "일기"])
        #expect(store.routines().first?.repeatDays == .everyday)
    }

    @Test("오늘 요일이 아닌 루틴은 오늘 진행에서 빠진다") func todayOnly() throws {
        let store = try makeStore()
        store.addRoutine("매일")
        store.addRoutine("평일", weekdays: .weekdays)
        store.addRoutine("주말", weekdays: .weekend)
        store.addRoutine("월수금", weekdays: [.monday, .wednesday, .friday])
        let progress = store.routineProgress(on: thursday, calendar: calendar)
        #expect(progress.routines.map(\.title) == ["매일", "평일"])
        #expect(progress.total == 2)
    }

    @Test("체크는 그날만. 다음 날엔 다시 안 한 상태") func checkIsPerDay() throws {
        let store = try makeStore()
        let routine = try #require(store.addRoutine("물"))
        store.setRoutineChecked(routine, true, now: thursday, calendar: calendar)
        #expect(store.routineProgress(on: day(12, 3, hour: 23), calendar: calendar).isComplete)
        let friday = store.routineProgress(on: day(12, 4, hour: 0), calendar: calendar)
        #expect(friday.doneCount == 0)
        #expect(friday.current?.title == "물")
    }

    @Test("체크 두 번은 하나로, 풀면 그날 체크가 모두 사라진다") func checkTwice() throws {
        let store = try makeStore()
        let routine = try #require(store.addRoutine("물"))
        store.setRoutineChecked(routine, true, now: thursday, calendar: calendar)
        store.setRoutineChecked(routine, true, now: thursday.addingTimeInterval(60), calendar: calendar)
        #expect(store.checkedRoutineIDs(on: thursday, calendar: calendar) == [routine.id])
        store.setRoutineChecked(routine, false, now: thursday, calendar: calendar)
        #expect(store.checkedRoutineIDs(on: thursday, calendar: calendar).isEmpty)
    }

    @Test("지금 할 루틴은 순서상 안 한 첫 번째. 건너뛰어 끝내도 앞 루틴이 남는다") func current() throws {
        let store = try makeStore()
        let routines = ["영어", "일기", "물", "스트레칭"].compactMap { store.addRoutine($0) }
        #expect(store.routineProgress(on: thursday, calendar: calendar).current?.title == "영어")
        store.setRoutineChecked(routines[1], true, now: thursday, calendar: calendar)
        var progress = store.routineProgress(on: thursday, calendar: calendar)
        #expect(progress.current?.title == "영어")
        #expect(progress.doneCount == 1)
        store.setRoutineChecked(routines[0], true, now: thursday, calendar: calendar)
        progress = store.routineProgress(on: thursday, calendar: calendar)
        #expect(progress.current?.title == "물")
        for routine in routines { store.setRoutineChecked(routine, true, now: thursday, calendar: calendar) }
        progress = store.routineProgress(on: thursday, calendar: calendar)
        #expect(progress.current == nil)
        #expect(progress.isComplete)
    }

    @Test("화면용 진행: 받은 체크 중 그날 것만, 지운 루틴·다른 요일은 뺀다") func progressFromQuery() throws {
        let store = try makeStore()
        let water = try #require(store.addRoutine("물"))
        let diary = try #require(store.addRoutine("일기"))
        store.addRoutine("주말", weekdays: .weekend)
        store.setRoutineChecked(water, true, now: day(12, 2, hour: 9), calendar: calendar)  // 어제
        store.setRoutineChecked(diary, true, now: thursday, calendar: calendar)
        let checks = try store.context.fetch(FetchDescriptor<RoutineCheck>())
        let progress = RoutineProgress(routines: store.routines(), checks: checks, on: thursday, calendar: calendar)
        #expect(progress.routines.map(\.title) == ["물", "일기"])
        #expect(progress.doneIDs == [diary.id])
        #expect(progress.current?.title == "물")
    }

    @Test("지운 루틴은 목록·진행에서 빠지지만 체크 기록은 남는다") func archive() throws {
        let store = try makeStore()
        let routine = try #require(store.addRoutine("물"))
        store.addRoutine("일기")
        store.setRoutineChecked(routine, true, now: thursday, calendar: calendar)
        store.archiveRoutine(routine, now: thursday)
        #expect(store.routines().map(\.title) == ["일기"])
        let progress = store.routineProgress(on: thursday, calendar: calendar)
        #expect(progress.total == 1)
        #expect(progress.doneCount == 0)
        #expect(store.checkedRoutineIDs(on: thursday, calendar: calendar) == [routine.id])
    }

    @Test("끌어서 순서 바꾸기") func move() throws {
        let store = try makeStore()
        let routines = ["가", "나", "다"].compactMap { store.addRoutine($0) }
        store.moveRoutine(routines[2], before: routines[0])
        #expect(store.routines().map(\.title) == ["다", "가", "나"])
        store.moveRoutine(routines[2], before: nil)
        #expect(store.routines().map(\.title) == ["가", "나", "다"])
        // 자기 앞으로 옮기면 그대로 (맨 뒤로 가지 않는다)
        store.moveRoutine(routines[0], before: routines[0])
        #expect(store.routines().map(\.title) == ["가", "나", "다"])
    }

    @Test("이름·요일 바꾸기. 빈 이름·빈 요일은 무시") func edit() throws {
        let store = try makeStore()
        let routine = try #require(store.addRoutine("물"))
        store.renameRoutine(routine, to: "  ")
        store.setWeekdays(routine, [])
        #expect(routine.title == "물")
        #expect(routine.repeatDays == .everyday)
        store.renameRoutine(routine, to: "물 마시기")
        store.setWeekdays(routine, .weekend)
        #expect(routine.title == "물 마시기")
        #expect(!store.routineProgress(on: thursday, calendar: calendar).routines.contains { $0.id == routine.id })
    }

    @Test("요일 글자", arguments: [
        (RoutineWeekdays.everyday.rawValue, "매일"),
        (RoutineWeekdays.weekdays.rawValue, "평일"),
        (RoutineWeekdays.weekend.rawValue, "주말"),
        (RoutineWeekdays([.monday, .wednesday, .friday]).rawValue, "월·수·금"),
        (RoutineWeekdays([.sunday, .tuesday]).rawValue, "화·일"),
    ])
    func label(_ input: (Int, String)) {
        #expect(RoutineWeekdays(rawValue: input.0).label(language: .korean) == input.1)
    }

    @Test("영어 요일 글자") func englishLabel() {
        #expect(RoutineWeekdays.weekdays.label(language: .english) == "Weekdays")
        #expect(RoutineWeekdays([.monday, .friday]).label(language: .english) == "Mon·Fri")
    }

    // MARK: 하루가 바뀌는 시각

    @Test("새벽 시각 전은 전날, 그 뒤는 그날. 범위 밖 값은 0~5시로 맞춘다", arguments: [
        (day(12, 4, hour: 1), 3, day(12, 3)),   // 새벽 1시, 3시에 바뀜 → 전날
        (day(12, 4, hour: 3), 3, day(12, 4)),   // 딱 3시 → 그날
        (day(12, 4, hour: 1), 0, day(12, 4)),   // 0시 기준
        (day(12, 4, hour: 6), 9, day(12, 4)),   // 9시는 5시로 맞춤 → 6시는 그날
        (day(12, 4, hour: 4), 9, day(12, 3)),   // 5시로 맞춤 → 4시는 전날
    ])
    func routineDay(_ input: (Date, Int, Date)) {
        #expect(RoutineDay.day(for: input.0, startHour: input.1, calendar: calendar) == input.2)
    }

    @Test("하루를 새벽 3시에 바꾸면 새벽 1시 체크는 전날 것이고, 3시가 지나야 새 하루") func lateNight() throws {
        let store = try makeStore()
        let routine = try #require(store.addRoutine("일기"))
        // 금요일 새벽 1시에 체크 → 목요일 몫
        store.setRoutineChecked(routine, true, now: day(12, 4, hour: 1), startHour: 3, calendar: calendar)
        #expect(store.routineProgress(on: day(12, 3, hour: 22), startHour: 3, calendar: calendar).isComplete)
        #expect(store.routineProgress(on: day(12, 4, hour: 2), startHour: 3, calendar: calendar).isComplete)
        #expect(store.routineProgress(on: day(12, 4, hour: 3), startHour: 3, calendar: calendar).doneCount == 0)
        // 0시 기준으로 보면 금요일 몫이 아니다 (저장된 날짜는 목요일)
        #expect(store.checkedRoutineIDs(on: day(12, 3, hour: 12), calendar: calendar) == [routine.id])
    }

    @Test("요일도 루틴 하루 기준: 토요일 새벽 1시는 금요일이라 평일 루틴이 보인다") func lateNightWeekday() throws {
        let store = try makeStore()
        store.addRoutine("평일", weekdays: .weekdays)
        let saturdayNight = day(12, 5, hour: 1)
        #expect(store.routineProgress(on: saturdayNight, startHour: 3, calendar: calendar).total == 1)
        #expect(store.routineProgress(on: saturdayNight, startHour: 0, calendar: calendar).total == 0)
    }

    // MARK: 기록

    @Test("기록: 한 루틴은 루틴 하루 날짜에, 지운 루틴도 남고, 중복 체크는 하나로") func history() throws {
        let store = try makeStore()
        let water = try #require(store.addRoutine("물"))
        let diary = try #require(store.addRoutine("일기"))
        store.setRoutineChecked(water, true, now: day(12, 3, hour: 9), calendar: calendar)
        store.setRoutineChecked(diary, true, now: day(12, 4, hour: 1), startHour: 3, calendar: calendar)  // 3일 몫
        // 동기화로 같은 날 체크가 하나 더 생긴 경우
        store.context.insert(RoutineCheck(routineID: water.id, day: day(12, 3), checkedAt: day(12, 3, hour: 10)))
        store.archiveRoutine(water)
        let checks = try store.context.fetch(FetchDescriptor<RoutineCheck>())
        let routines = History.routines(checks: checks, titles: [water.id: "물", diary.id: "일기"], calendar: calendar)
        let days = History.days(todos: [], awake: [], routines: routines, calendar: calendar)
        #expect(days[day(12, 3)]?.routines.map(\.title) == ["물", "일기"])
        #expect(days[day(12, 4)] == nil)
    }
}
