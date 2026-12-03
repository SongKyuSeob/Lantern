#if DEBUG
import Foundation
import LanternKit

/// README 화면 캡처용 시연 데이터 (디버그 빌드 전용).
///
/// `LANTERN_DEMO=1`로 실행하면 실제 저장 파일 대신 메모리에 예시 할 일과 기록을 채운 저장소를 쓴다.
/// 끄면 사라지므로 실제 할 일·기록에는 흔적이 남지 않는다.
enum DemoData {
    static var isEnabled: Bool { ProcessInfo.processInfo.environment["LANTERN_DEMO"] == "1" }
    /// 화면을 그림으로 저장하는 중 (`LANTERN_RENDER`). 유리 효과 대신 단색 바탕으로 그린다
    static var rendersFlatBackground: Bool { ProcessInfo.processInfo.environment["LANTERN_RENDER"] != nil }

    @MainActor
    static func makeStore() -> TodoStore {
        let store = TodoStore(container: try! TodoStore.makeContainer(url: nil))
        let context = store.context
        let calendar = Calendar.current
        let now = Date()

        let open = [
            String(localized: "로그인 화면 리팩터링"), String(localized: "PR 리뷰 반영하기"),
            String(localized: "위젯 다크 모드 확인"), String(localized: "릴리스 노트 쓰기"), String(localized: "온보딩 문구 다듬기"),
        ]
        for (index, title) in open.enumerated() {
            let item = TodoItem(title: title, order: Double(index + 1), createdAt: now.addingTimeInterval(-3600 * Double(5 - index)))
            if index == 0 { item.note = String(localized: "토큰 갱신 로직은 그대로 두고\nUI만 먼저 나누기") }
            // 기한: 하나는 내일(임박), 하나는 다음 주
            if index == 2 {
                // 시간 정한 기한: 오늘 밤 11시 (오늘이라 시각으로 보인다)
                item.dueDate = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: now)
                item.dueHasTime = true
            }
            if index == 3 { item.dueDate = calendar.date(byAdding: .day, value: 8, to: calendar.startOfDay(for: now)) }
            // 중요 표시: 위 두 개 (임박한 할 일 다음 자리로 모인다)
            if index < 2 { item.isImportant = true }
            context.insert(item)
        }
        for (offset, title) in [(40, String(localized: "크래시 로그 확인")), (95, String(localized: "디자인 QA 피드백 정리"))] {
            let item = TodoItem(title: title, order: 0, createdAt: now.addingTimeInterval(-86_400))
            item.isDone = true
            item.completedAt = now.addingTimeInterval(-60 * Double(offset))
            context.insert(item)
        }

        // 루틴: 넷 중 둘은 오늘 했다. 하나는 요일을 골라 두되 오늘이 들어가게 해서 무슨 요일에 그려도 넷이 보인다
        let todayWeekday = calendar.component(.weekday, from: now)
        let picked: RoutineWeekdays = [RoutineWeekdays(weekday: todayWeekday), RoutineWeekdays(weekday: todayWeekday == 2 ? 4 : 2)]
        let routines: [(String, RoutineWeekdays, Bool)] = [
            (String(localized: "영어 단어 20개"), .everyday, false),
            (String(localized: "일기 쓰기"), .everyday, false),
            (String(localized: "물 마시기"), .everyday, true),
            (String(localized: "스트레칭"), picked, true),
        ]
        for (index, (title, days, done)) in routines.enumerated() {
            let routine = Routine(title: title, order: Double(index), weekdays: days, createdAt: now.addingTimeInterval(-86_400 * 30))
            context.insert(routine)
            if done {
                context.insert(RoutineCheck(routineID: routine.id, day: calendar.startOfDay(for: now), checkedAt: now.addingTimeInterval(-3600)))
            }
            // 지난 3주: 매일 루틴을 날마다 조금씩 빼먹으며 했다 (기록 창의 "루틴" 묶음)
            guard days == .everyday else { continue }
            for daysAgo in 1...21 where (daysAgo + index) % 3 != 0 {
                guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now)) else { continue }
                context.insert(RoutineCheck(routineID: routine.id, day: day, checkedAt: day.addingTimeInterval(3600 * Double(8 + index * 5))))
            }
        }

        // 지난 기록: 날마다 끝낸 일·깨어 있기를 조금씩 (같은 결과가 나오게 고정된 난수)
        var random = SeededRandom(seed: 7)
        let pastTitles = String(localized: "API 응답 캐싱|단위 테스트 보강|접근성 라벨 점검|빌드 설정 정리|푸시 알림 문구 수정|메모리 누수 확인|설정 화면 개편|앱스토어 스크린샷 교체|오프라인 모드 점검|로그 정리").split(separator: "|").map(String.init)
        let today = calendar.startOfDay(for: now)
        for daysAgo in 1...300 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let weekend = calendar.isDateInWeekend(day)
            let activity = random.next(upTo: 10) + (daysAgo < 120 ? 2 : 0) - (weekend ? 4 : 0)
            guard activity > 2 else { continue }
            for index in 0..<min(activity / 2, 6) {
                let item = TodoItem(title: pastTitles[random.next(upTo: pastTitles.count)], order: 0, createdAt: day)
                let at = day.addingTimeInterval(3600 * Double(10 + index))
                if random.next(upTo: 8) == 0 {
                    item.hiddenAt = at
                } else {
                    item.isDone = true
                    item.completedAt = at
                    item.hiddenAt = at.addingTimeInterval(3600 * 8)
                }
                context.insert(item)
            }
            if activity > 4 {
                let start = day.addingTimeInterval(3600 * Double(13 + random.next(upTo: 6)))
                let hours = Double(1 + random.next(upTo: 5))
                let agent = random.next(upTo: 3) != 0
                context.insert(AwakeRecord(
                    startedAt: start, endedAt: start.addingTimeInterval(3600 * hours),
                    optionLabel: agent ? "에이전트가 끝날 때까지" : "2시간",  // 번역 안 함: 예전 한국어 기록을 흉내 낸다
                    endReason: agent ? .agentsFinished : .timeElapsed,
                    usedLidMode: agent && random.next(upTo: 2) == 0
                ))
            }
        }
        try? context.save()
        return store
    }
}

private struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next(upTo bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
}
#endif
