import LanternKit
import SwiftData
import SwiftUI

// 루틴 화면 (Figma "랜턴 · 루틴 최종 시안 (2026-12-03)")
// - 펼친 창: 할 일 탭 맨 아래 루틴 묶음 (`RoutineSection`)
// - 평소 창: 지금 할 루틴 + 진행도 한 줄 (`PassiveRoutineLine`)
// - 설정: 루틴 탭 (`RoutineSettingsForm`)

/// 오늘 루틴 진행을 `@Query`로 읽는다. 루틴·체크가 바뀌면 화면이 저절로 다시 그려진다
private struct RoutineQueries: DynamicProperty {
    @Query(filter: Routine.activePredicate, sort: [SortDescriptor(\Routine.order), SortDescriptor(\Routine.createdAt)])
    var routines: [Routine]
    @Query var checks: [RoutineCheck]

    func progress(on date: Date, startHour: Int) -> RoutineProgress {
        RoutineProgress(routines: routines, checks: checks, on: date, startHour: startHour)
    }
}

/// "▬▬▭▭" 진행 막대. 칸이 많으면 이어진 막대로 그린다
private struct RoutineProgressBar: View {
    let done: Int
    let total: Int
    var width: CGFloat = 44

    var body: some View {
        if total <= 8 {
            HStack(spacing: 3.scaled) {
                ForEach(0..<total, id: \.self) { index in
                    Capsule()
                        .fill(index < done ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.ink.opacity(0.18)))
                        .frame(height: 3.scaled)
                }
            }
            .frame(width: width.scaled)
        } else {
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.18))
                Capsule().fill(Theme.primary)
                    .frame(width: width.scaled * CGFloat(done) / CGFloat(max(total, 1)))
            }
            .frame(width: width.scaled, height: 3.scaled)
        }
    }
}

/// 안 한 루틴은 점선 동그라미, 한 루틴은 파란 체크
private struct RoutineCheckmark: View {
    let isDone: Bool
    var size: CGFloat = 13

    var body: some View {
        if isDone {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: size.scaled))
                .foregroundStyle(Theme.primary.opacity(0.8))
        } else {
            Circle()
                .strokeBorder(Theme.ink.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
                .frame(width: size.scaled, height: size.scaled)
        }
    }
}

// MARK: - 펼친 창

/// 할 일 탭 맨 아래 루틴 묶음. 오늘 요일에 해당하는 루틴만 보인다.
/// 제목 줄에 마우스를 올리면 ⋯ 메뉴(평소 창에 보이기 · 루틴 설정 열기…), 오른쪽 클릭도 같은 메뉴
struct RoutineSection: View {
    let store: TodoStore
    /// 이름을 적는 중이면 창이 저절로 닫히지 않게 알린다
    @Binding var isEditing: Bool
    let openSettings: () -> Void

    private var queries = RoutineQueries()
    @AppStorage(PassiveSections.showsRoutinesKey) private var showsInPassive = true
    @AppStorage(RoutineDay.startHourKey) private var startHour = 0
    @State private var isHoveringHeader = false
    @State private var isAdding = false
    @State private var draft = ""
    @FocusState private var isAddFocused: Bool
    @State private var renamingID: UUID?
    @State private var weekdayEditingID: UUID?

    var body: some View {
        // 펼친 창이 자정을 넘겨 열려 있어도 오늘 루틴으로 바뀌게 1분마다 다시 본다
        TimelineView(.everyMinute) { context in
            content(progress: queries.progress(on: context.date, startHour: startHour))
        }
        .onChange(of: isAdding) { syncEditing() }
        .onChange(of: renamingID) { syncEditing() }
        .onChange(of: weekdayEditingID) { syncEditing() }
    }

    private func content(progress: RoutineProgress) -> some View {
        VStack(alignment: .leading, spacing: 0.scaled) {
            Rectangle().fill(Theme.divider).frame(height: 1.scaled)
                .padding(.bottom, 6.scaled)
            header(progress)
            if queries.routines.isEmpty == false, progress.isEmpty {
                Text(String(localized: "오늘은 루틴이 없어요"))
                    .font(.system(size: 11.5.scaled))
                    .foregroundStyle(Theme.ink.opacity(0.4))
                    .padding(.horizontal, 2.scaled)
                    .frame(height: TodoTab.rowHeight)
            }
            ForEach(progress.routines) { routine in
                RoutineRow(
                    routine: routine, isDone: progress.isDone(routine), store: store,
                    renamingID: $renamingID, weekdayEditingID: $weekdayEditingID
                )
            }
            addRow
        }
    }

    private func header(_ progress: RoutineProgress) -> some View {
        HStack(spacing: 6.scaled) {
            Text(String(localized: "루틴"))
                .font(.system(size: 11.scaled, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.6))
            if !progress.isEmpty {
                Text(verbatim: "\(progress.doneCount)/\(progress.total)")
                    .font(.system(size: 11.scaled, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink.opacity(0.45))
                RoutineProgressBar(done: progress.doneCount, total: progress.total, width: 52)
            }
            Spacer()
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10.scaled, weight: .bold))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .frame(width: 22.scaled, height: 18.scaled)
                    .background(RoundedRectangle(cornerRadius: 5.scaled).fill(Theme.fillTrack))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            // 메뉴를 연 채로 마우스가 빠져도 메뉴가 사라지지 않게, 숨길 때는 투명하게만 한다
            .opacity(isHoveringHeader ? 1 : 0)
            .help(String(localized: "루틴 메뉴"))
        }
        .padding(.horizontal, 2.scaled)
        .frame(height: TodoTab.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 6.scaled)
                .fill(Theme.ink.opacity(isHoveringHeader ? 0.04 : 0))
                .padding(.horizontal, -4.scaled)
        }
        .contentShape(Rectangle())
        .onHover { isHoveringHeader = $0 }
        .contextMenu { menuItems }
    }

    @ViewBuilder private var menuItems: some View {
        Toggle(String(localized: "평소 창에 보이기"), isOn: $showsInPassive)
        Divider()
        Button(String(localized: "루틴 설정 열기…")) {
            UserDefaults.standard.set(SettingsView.Tab.routines.rawValue, forKey: SettingsView.tabKey)
            openSettings()
        }
    }

    @ViewBuilder private var addRow: some View {
        if isAdding {
            HStack(spacing: 8.scaled) {
                RoutineCheckmark(isDone: false)
                    .frame(width: 13.scaled)
                TextField(String(localized: "루틴 이름"), text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5.scaled))
                    .focused($isAddFocused)
                    .onSubmit(submitAdd)
                    .onAppear { isAddFocused = true }
                    .onChange(of: isAddFocused) { if !isAddFocused { finishAdding() } }
                    .onExitCommand { draft = ""; isAdding = false }
                Text("↩ " + RoutineWeekdays.everyday.label())
                    .font(.system(size: 10.5.scaled))
                    .foregroundStyle(Theme.ink.opacity(0.4))
                    .help(String(localized: "요일은 오른쪽 클릭이나 설정 → 루틴에서 바꿔요"))
            }
            .padding(.horizontal, 6.scaled)
            .frame(height: TodoTab.rowHeight)
            .background(RoundedRectangle(cornerRadius: 6.scaled).fill(Theme.fillTrack))
            .padding(.horizontal, -4.scaled)
        } else {
            Button {
                draft = ""
                isAdding = true
            } label: {
                HStack(spacing: 8.scaled) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.scaled, weight: .semibold))
                        .frame(width: 13.scaled)
                    Text(String(localized: "루틴 추가"))
                        .font(.system(size: 12.scaled))
                    Spacer()
                }
                .foregroundStyle(Theme.ink.opacity(0.42))
                .padding(.horizontal, 2.scaled)
                .frame(height: TodoTab.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 엔터: 매일 루틴으로 넣고, 이어서 하나 더 적을 수 있게 칸을 둔다
    private func submitAdd() {
        MarkedText.commit()
        store.addRoutine(draft)
        draft = ""
        isAddFocused = true
    }

    /// 칸을 벗어나면 적은 이름이 있을 때만 넣고 닫는다
    private func finishAdding() {
        guard isAdding else { return }
        MarkedText.commit()
        store.addRoutine(draft)
        draft = ""
        isAdding = false
    }

    private func syncEditing() {
        isEditing = isAdding || renamingID != nil || weekdayEditingID != nil
    }
}

/// 루틴 한 줄: 동그라미를 누르면 오늘 한 것으로 표시하거나 푼다. 한 루틴은 흐리게(줄은 긋지 않는다).
/// 요일을 정했으면 오른쪽에 "평일"·"월·수·금". 오른쪽 클릭: 이름 바꾸기 · 요일 ▸ · 지우기
private struct RoutineRow: View {
    let routine: Routine
    let isDone: Bool
    let store: TodoStore
    @Binding var renamingID: UUID?
    @Binding var weekdayEditingID: UUID?

    @State private var draft = ""
    @FocusState private var isFocused: Bool
    @AppStorage(RoutineDay.startHourKey) private var startHour = 0

    var body: some View {
        HStack(spacing: 8.scaled) {
            Button {
                store.setRoutineChecked(routine, !isDone, startHour: startHour)
            } label: {
                RoutineCheckmark(isDone: isDone)
                    .frame(width: 20.scaled, height: TodoTab.rowHeight)
                    .contentShape(Rectangle())
                    .padding(.horizontal, -3.5.scaled)
            }
            .buttonStyle(.plain)
            .help(isDone ? String(localized: "되돌리기") : String(localized: "오늘 했어요"))

            if renamingID == routine.id {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5.scaled))
                    .focused($isFocused)
                    .onSubmit(finishRenaming)
                    .onAppear {
                        draft = routine.title
                        isFocused = true
                    }
                    .onChange(of: isFocused) { if !isFocused { finishRenaming() } }
                    .onDisappear(perform: finishRenaming)
            } else {
                Text(routine.title)
                    .font(.system(size: 12.5.scaled))
                    .foregroundStyle(Theme.ink.opacity(isDone ? 0.4 : 0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .onTapGesture(count: 2) { renamingID = routine.id }
            }
            Spacer(minLength: 4.scaled)
            if routine.repeatDays != .everyday {
                Text(routine.repeatDays.label())
                    .font(.system(size: 10.5.scaled))
                    .foregroundStyle(Theme.ink.opacity(isDone ? 0.25 : 0.4))
            }
        }
        .padding(.horizontal, 2.scaled)
        .frame(height: TodoTab.rowHeight)
        .contentShape(Rectangle())
        .popover(isPresented: Binding(
            get: { weekdayEditingID == routine.id },
            set: { if !$0, weekdayEditingID == routine.id { weekdayEditingID = nil } }
        ), arrowEdge: .leading) {
            RoutineWeekdayPicker(routine: routine, store: store)
        }
        .contextMenu {
            Button(String(localized: "이름 바꾸기")) { afterMenuCloses { renamingID = routine.id } }
            RoutineWeekdayMenu(routine: routine, store: store) {
                afterMenuCloses { weekdayEditingID = routine.id }
            }
            Divider()
            Button(String(localized: "지우기")) { store.archiveRoutine(routine) }
        }
    }

    private func finishRenaming() {
        guard renamingID == routine.id else { return }
        MarkedText.commit()
        renamingID = nil
        store.renameRoutine(routine, to: draft)
    }

    private func afterMenuCloses(_ action: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            action()
        }
    }
}

/// "요일 ▸ 매일 / 평일 / 주말 / 요일 고르기…". 펼친 창 오른쪽 클릭과 설정 루틴 탭이 같은 메뉴를 쓴다
struct RoutineWeekdayMenu: View {
    let routine: Routine
    let store: TodoStore
    let pickDays: () -> Void

    var body: some View {
        Menu(String(localized: "요일")) {
            ForEach([RoutineWeekdays.everyday, .weekdays, .weekend], id: \.rawValue) { days in
                Toggle(days.label(), isOn: Binding(
                    get: { routine.repeatDays == days },
                    set: { if $0 { store.setWeekdays(routine, days) } }
                ))
            }
            Divider()
            Toggle(String(localized: "요일 고르기…"), isOn: Binding(
                get: { ![RoutineWeekdays.everyday, .weekdays, .weekend].contains(routine.repeatDays) },
                set: { _ in pickDays() }
            ))
        }
    }
}

/// 요일 고르기 말풍선: 월요일부터 체크박스. 누르는 대로 바로 바뀐다 (하나는 남아야 한다)
struct RoutineWeekdayPicker: View {
    let routine: Routine
    let store: TodoStore

    var body: some View {
        let symbols = RoutineWeekdays.fullSymbols()
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "반복할 요일"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(RoutineWeekdays.mondayFirst, id: \.self) { weekday in
                let day = RoutineWeekdays(weekday: weekday)
                Toggle(symbols[weekday - 1], isOn: Binding(
                    get: { routine.repeatDays.contains(day) },
                    set: { isOn in
                        var days = routine.repeatDays
                        if isOn { days.insert(day) } else { days.remove(day) }
                        store.setWeekdays(routine, days)
                    }
                ))
                .toggleStyle(.checkbox)
                // 마지막 하나는 끌 수 없다
                .disabled(routine.repeatDays == day)
            }
        }
        .padding(14)
        .frame(minWidth: 150, alignment: .leading)
    }
}

// MARK: - 평소 창

/// 평소 창 루틴 한 줄: "루틴  지금 할 루틴 ··· ▬▬▭▭ 2/4". 다 하면 "✓ 루틴 다 했어요".
/// 오늘 할 루틴이 없거나 평소 창에서 껐으면 아무것도 그리지 않는다
struct PassiveRoutineLine: View {
    private var queries = RoutineQueries()
    @AppStorage(PassiveSections.showsRoutinesKey) private var shows = true
    @AppStorage(RoutineDay.startHourKey) private var startHour = 0

    var body: some View {
        if shows, !queries.routines.isEmpty {
            // 평소 창은 오래 떠 있으므로, 날짜가 바뀌면 오늘 루틴으로 다시 정한다
            TimelineView(.everyMinute) { context in
                line(queries.progress(on: context.date, startHour: startHour))
            }
        }
    }

    @ViewBuilder
    private func line(_ progress: RoutineProgress) -> some View {
        if !progress.isEmpty {
            VStack(alignment: .leading, spacing: 6.scaled) {
                Rectangle().fill(Theme.divider).frame(height: 1.scaled)
                HStack(spacing: 7.scaled) {
                    Text(String(localized: "루틴"))
                        .font(.system(size: 11.scaled, weight: .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.5))
                    if let current = progress.current {
                        Text(current.title)
                            .font(.system(size: 11.5.scaled))
                            .foregroundStyle(Theme.ink.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        HStack(spacing: 5.scaled) {
                            RoutineCheckmark(isDone: true, size: 10)
                            Text(String(localized: "루틴 다 했어요"))
                                .font(.system(size: 11.5.scaled))
                                .foregroundStyle(Theme.ink.opacity(0.5))
                        }
                    }
                    Spacer(minLength: 6.scaled)
                    RoutineProgressBar(done: progress.doneCount, total: progress.total)
                    Text(verbatim: "\(progress.doneCount)/\(progress.total)")
                        .font(.system(size: 10.5.scaled, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink.opacity(0.5))
                }
            }
        }
    }
}

/// 접힌 바(한 줄 보기) 오른쪽의 "루틴 2/4"
struct CollapsedRoutineCount: View {
    private var queries = RoutineQueries()
    @AppStorage(PassiveSections.showsRoutinesKey) private var shows = true
    @AppStorage(RoutineDay.startHourKey) private var startHour = 0

    var body: some View {
        if shows, !queries.routines.isEmpty {
            TimelineView(.everyMinute) { context in
                let progress = queries.progress(on: context.date, startHour: startHour)
                if !progress.isEmpty {
                    Text(String(localized: "루틴 \(progress.doneCount)/\(progress.total)"))
                        .font(.system(size: 11.5.scaled, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .fixedSize()
                }
            }
        }
    }
}

// MARK: - 설정

/// 설정 → 루틴 탭: 목록(끌어서 순서), 이름 고치기, 요일 메뉴, +/−
struct RoutineSettingsForm: View {
    let store: TodoStore

    @Query(filter: Routine.activePredicate, sort: [SortDescriptor(\Routine.order), SortDescriptor(\Routine.createdAt)])
    private var routines: [Routine]
    @State private var selection: UUID?
    @State private var weekdayEditingID: UUID?
    /// 이름을 고치고 있는 루틴. 줄을 더블클릭하거나 +로 새로 넣으면 이름 칸이 열린다
    @State private var editingID: UUID?
    @FocusState private var focusedID: UUID?
    @AppStorage(RoutineDay.startHourKey) private var startHour = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "루틴"))
                .font(.headline)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                if routines.isEmpty {
                    VStack(spacing: 6) {
                        Text(String(localized: "아직 루틴이 없어요"))
                            .foregroundStyle(.secondary)
                        Text(String(localized: "+를 누르거나, 펼친 창 루틴 칸의 \"루틴 추가\"로 넣어요"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    List(selection: $selection) {
                        ForEach(routines) { routine in
                            RoutineSettingsRow(
                                routine: routine, store: store, weekdayEditingID: $weekdayEditingID,
                                isEditing: editingID == routine.id, focusedID: $focusedID
                            ) {
                                if editingID == routine.id { editingID = nil }
                            }
                            .tag(routine.id)
                        }
                        .onMove(perform: move)
                    }
                    // 목록은 클릭을 줄 고르기에 쓰므로, 이름 고치기는 줄 더블클릭(목록의 기본 동작)과 오른쪽 클릭으로 연다
                    .contextMenu(forSelectionType: UUID.self) { ids in
                        if let id = ids.first, let routine = routines.first(where: { $0.id == id }) {
                            Button(String(localized: "이름 바꾸기")) { startEditing(id) }
                            Divider()
                            Button(String(localized: "지우기")) { store.archiveRoutine(routine) }
                        }
                    } primaryAction: { ids in
                        if let id = ids.first { startEditing(id) }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    // 줄 수만큼만 차지하고, 많으면 스크롤한다
                    .frame(height: 44 * CGFloat(min(routines.count, 8)) + 8)
                }
                Divider()
                HStack(spacing: 0) {
                    Button {
                        guard let routine = store.addRoutine(String(localized: "새 루틴")) else { return }
                        selection = routine.id
                        startEditing(routine.id)
                    } label: {
                        Image(systemName: "plus").frame(width: 24, height: 20)
                    }
                    Divider().frame(height: 16)
                    Button {
                        guard let selection, let routine = routines.first(where: { $0.id == selection }) else { return }
                        store.archiveRoutine(routine)
                        self.selection = nil
                    } label: {
                        Image(systemName: "minus").frame(width: 24, height: 20)
                    }
                    .disabled(selection == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
            // 고른 줄의 파란 바탕이 모서리 밖으로 삐져나오지 않게 둥글게 자른다
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            Text(String(localized: "위에서부터 차례로 평소 창에 '지금 할 루틴'으로 보여요. 끌어서 순서를 바꿔요.\n지운 루틴의 지난 기록은 남아요."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            dayStartPicker
                .padding(.top, 12)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// 이름 칸을 열고, 줄이 그려진 뒤 커서를 옮긴다 (글자가 모두 골라져 바로 덮어 쓸 수 있다)
    private func startEditing(_ id: UUID) {
        editingID = id
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            focusedID = id
        }
    }

    /// 하루가 바뀌는 시각: 자정 ~ 새벽 5시. 루틴에만 쓴다
    private var dayStartPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(localized: "하루가 바뀌는 시각"))
                Spacer()
                Picker("", selection: Binding(
                    get: { RoutineDay.clampedStartHour(startHour) },
                    set: { startHour = $0 }
                )) {
                    ForEach(RoutineDay.startHourRange, id: \.self) { hour in
                        Text(hour == 0 ? String(localized: "자정") : History.clock(hour: hour, minute: 0)).tag(hour)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            Text(String(localized: "늦게 자는 날이 많다면 새벽으로 옮겨요. 그 시각 전에 한 루틴은 전날 것으로 쳐요."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        // 제자리에 놓으면 아무것도 안 한다 (자기 앞·바로 뒤 자리)
        guard let index = source.first, destination != index, destination != index + 1 else { return }
        let routine = routines[index]
        // 놓은 자리에 원래 있던 루틴 앞으로 옮긴다 (맨 끝이면 맨 뒤로)
        store.moveRoutine(routine, before: destination < routines.count ? routines[destination] : nil)
    }
}

/// 설정 루틴 탭 한 줄: 끌기 손잡이 · 이름(더블클릭하면 고치는 칸) · 요일 메뉴
private struct RoutineSettingsRow: View {
    let routine: Routine
    let store: TodoStore
    @Binding var weekdayEditingID: UUID?
    let isEditing: Bool
    var focusedID: FocusState<UUID?>.Binding
    let endEditing: () -> Void

    @State private var draft = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
            if isEditing {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .focused(focusedID, equals: routine.id)
                    .onAppear { draft = routine.title }
                    .onSubmit(finishEditing)
                    .onExitCommand(perform: endEditing)
                    // 칸 밖을 누르면 고친 이름을 저장한다
                    .onChange(of: focusedID.wrappedValue) { old, new in
                        if old == routine.id, new != routine.id { finishEditing() }
                    }
            } else {
                Text(routine.title)
                    .lineLimit(1)
            }
            Spacer()
            Menu(routine.repeatDays.label()) {
                ForEach([RoutineWeekdays.everyday, .weekdays, .weekend], id: \.rawValue) { days in
                    Toggle(days.label(), isOn: Binding(
                        get: { routine.repeatDays == days },
                        set: { if $0 { store.setWeekdays(routine, days) } }
                    ))
                }
                Divider()
                Toggle(String(localized: "요일 고르기…"), isOn: Binding(
                    get: { ![RoutineWeekdays.everyday, .weekdays, .weekend].contains(routine.repeatDays) },
                    set: { _ in
                        Task {
                            try? await Task.sleep(for: .milliseconds(100))
                            weekdayEditingID = routine.id
                        }
                    }
                ))
            }
            .fixedSize()
            .popover(isPresented: Binding(
                get: { weekdayEditingID == routine.id },
                set: { if !$0, weekdayEditingID == routine.id { weekdayEditingID = nil } }
            ), arrowEdge: .bottom) {
                RoutineWeekdayPicker(routine: routine, store: store)
            }
        }
        .padding(.vertical, 6)
    }

    private func finishEditing() {
        guard isEditing else { return }
        MarkedText.commit()
        store.renameRoutine(routine, to: draft)
        endEditing()
    }
}
