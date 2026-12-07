import SwiftUI

private struct NotebookEnvelope:Codable { let revision:Int;let notebook:DrivingNotebook? }
private struct NotebookUpload:Encodable { let revision:Int;let notebook:DrivingNotebook }
struct NotebookCloudView:View {
    @EnvironmentObject private var auth:AuthModel
    @EnvironmentObject private var settings:SettingsModel
    @ObservedObject var notebook:NotebookModel
    @State private var remote:NotebookEnvelope?
    @State private var snapshot:DrivingNotebook?
    @State private var busy=false
    @State private var message:String?
    @State private var action=""
    @State private var confirm=false
    @State private var identity=""
    var body:some View { Form {
        Section {
            Label(rwText("Автошкола в облаке"),systemImage:"icloud").font(.title2.bold())
            Text(rwText("Страна ПДД")+" · "+notebook.country).font(.headline)
            Text(rwText("По твоей команде календарь, заметки, навыки и избранное сохраняются в аккаунте Roadwise. Можно перенести их на другой iPhone.")).font(.subheadline)
            Text(rwText("Записи передаются в Cloudflare. Не добавляй в заметки пароли и документы.")).font(.footnote).foregroundStyle(.secondary)
        }
        Section(rwText("На этом iPhone")) { summary(notebook.value) }
        if auth.user == nil { Text(rwText("Войди в аккаунт, чтобы сохранить записи в облаке.")) }
        else {
            Section {
                Button { Task { await fetch() } } label: { Label(rwText("Сравнить с облаком"),systemImage:"arrow.triangle.2.circlepath") }.disabled(busy || !notebook.loaded)
            }
            if let remote {
                Section(rwText("В облаке")) {
                    if let value=remote.notebook { summary(value) } else { Text(rwText("Облачной копии пока нет.")) }
                    if remote.notebook == notebook.value { Label(rwText("Версии совпадают"),systemImage:"checkmark.icloud") }
                    else {
                        Button(rwText("Сохранить версию с iPhone")) { action="upload";confirm=true }.disabled(busy)
                        if remote.notebook != nil { Button(rwText("Восстановить облачную версию")) { action="restore";confirm=true }.disabled(busy) }
                    }
                }
            }
        }
        if busy { ProgressView() }
        if let message { Text(message).font(.footnote) }
    }.navigationTitle(rwText("Облачные записи"))
    .task { identity="\(notebook.owner)|\(notebook.country)";remote=nil;snapshot=nil;message=nil }
    .confirmationDialog(rwText("Заменить выбранную версию?"),isPresented:$confirm,titleVisibility:.visible) {
        Button(rwText(action=="upload" ? "Заменить облачную копию" : "Восстановить на iPhone"),role:.destructive) { Task { await apply() } }
        Button(rwText("Отмена"),role:.cancel) {}
    } message: { Text(notebook.country+". "+rwText(action=="upload" ? "Календарь, заметки, навыки и избранное с iPhone заменят облачную копию." : "Календарь, заметки, навыки и избранное из облака заменят записи на этом iPhone.")+" "+rwText("Удалённые записи тоже будут заменены. При изменениях сначала сравни версии ещё раз.")) }
    }
    private func summary(_ value:DrivingNotebook)->some View {
        VStack(alignment:.leading,spacing:6) {
            Text(rwText("Заметки после вождения")+": \(value.notes.count)")
            Text(rwText("Календарь занятий")+": \(value.appointments.count)")
            Text(rwText("Избранное")+": \(value.favorites.count)")
            Text(rwText("Оценённые навыки")+": \(value.skills.count)")
            ForEach(value.notes.sorted { $0.date>$1.date }.prefix(3)) { note in Text(note.text.isEmpty ? note.question : note.text).font(.caption).lineLimit(3).foregroundStyle(.secondary) }
        }
    }
    private func fetch() async {
        guard !busy,auth.user?.id==notebook.owner else { return }
        let captured=identity, country=notebook.country
        busy=true;defer { busy=false }
        do {
            let result:NotebookEnvelope=try await API.shared.request("v1/learning/notebook",token:auth.token(),query:[.init(name:"country",value:country)])
            guard captured==identity,auth.user?.id==notebook.owner else { return }
            guard result.revision>=0,result.notebook?.valid ?? true else { throw CocoaError(.fileReadCorruptFile) }
            notebook.bind(owner:notebook.owner,country:country)
            remote=result;snapshot=notebook.value;message=nil
        } catch { if captured==identity { message=rwText("Не удалось связаться с облаком. Локальные записи сохранены.") } }
    }
    private func apply() async {
        guard !busy,let remote,let snapshot,auth.user?.id==notebook.owner else { return }
        let captured=identity,country=notebook.country,owner=notebook.owner
        notebook.bind(owner:owner,country:country)
        guard notebook.value==snapshot else { message=rwText("Записи изменились. Сравни версии ещё раз.");self.remote=nil;return }
        busy=true;defer { busy=false }
        do {
            if action=="upload" {
                let result:NotebookEnvelope=try await API.shared.request("v1/learning/notebook",method:"POST",body:JSONEncoder().encode(NotebookUpload(revision:remote.revision,notebook:snapshot)),token:auth.token(),query:[.init(name:"country",value:country)])
                guard captured==identity,auth.user?.id==owner else { return }
                self.remote=result;message=rwText("Сохранено в облаке")
            } else {
                let current:NotebookEnvelope=try await API.shared.request("v1/learning/notebook",token:auth.token(),query:[.init(name:"country",value:country)])
                guard captured==identity,auth.user?.id==owner else { return }
                guard current.revision==remote.revision,let value=current.notebook,value.valid else { throw HTTPFailure(status:409,message:"") }
                notebook.bind(owner:owner,country:country)
                guard notebook.value==snapshot else { throw HTTPFailure(status:409,message:"") }
                if notebook.update({ $0=value }) { self.snapshot=value;message=rwText("Облачные записи восстановлены") }
            }
        } catch let failure as HTTPFailure where failure.status==409 { self.remote=nil;message=rwText("Записи изменились. Сравни версии ещё раз.") }
        catch { message=rwText("Не удалось связаться с облаком. Локальные записи сохранены.") }
    }
}

struct DrivingCalendarView:View {
    @ObservedObject var notebook:NotebookModel
    @State private var selected=Date()
    @State private var editing:DrivingAppointment?
    @State private var deletion:DrivingAppointment?
    @State private var note:DrivingNote?
    @State private var calendarMode=false
    private var day:[DrivingAppointment] { notebook.value.appointments.filter { Calendar.current.isDate($0.date,inSameDayAs:selected) }.sorted { $0.date<$1.date } }
    var body:some View { List {
        Section {
            Toggle(rwText("Выбрать день в календаре"),isOn:$calendarMode)
            if calendarMode { DatePicker(rwText("Дата"),selection:$selected,displayedComponents:.date).datePickerStyle(.graphical) }
        }
        Section(rwText("Календарь занятий")) {
            Button { var item=DrivingAppointment();item.date=Calendar.current.date(bySettingHour:10,minute:0,second:0,of:selected) ?? selected;editing=item } label: { Label(rwText("Запланировать вождение"),systemImage:"plus.circle.fill") }.disabled(!notebook.loaded || notebook.value.appointments.count>=500)
            if calendarMode {
                if day.isEmpty { Text(rwText("На этот день занятий нет.")).foregroundStyle(.secondary) }
                ForEach(day) { item in row(item) }
            }
        }
        if !calendarMode {
            Section(rwText("Ближайшие занятия")) {
                let upcoming=notebook.value.appointments.filter { !$0.completed && $0.date>Date() }.sorted { $0.date<$1.date }
                if upcoming.isEmpty { Text(rwText("Вождение пока не запланировано")).foregroundStyle(RoadTheme.muted) }
                ForEach(upcoming) { item in row(item) }
            }
            Section(rwText("После вождения")) { ForEach(notebook.value.appointments.filter { $0.completed || $0.date<=Date() }.sorted { $0.date>$1.date }) { item in row(item) } }
        }
        if let error=notebook.error { Notice(text:error) }
    }.navigationTitle(rwText("Календарь занятий"))
        .sheet(item:$editing) { item in NavigationStack { AppointmentEditor(initial:item,notebook:notebook) } }
        .sheet(item:$note) { item in NavigationStack { DrivingNoteEditor(initial:item,notebook:notebook) } }
        .confirmationDialog(rwText("Удалить запись?"),isPresented:Binding(get:{deletion != nil},set:{if !$0 {deletion=nil}})) {
            Button(rwText("Удалить"),role:.destructive) { if let id=deletion?.id { _=notebook.update { $0.appointments.removeAll {$0.id==id} } };deletion=nil }
        }
    }
    private func row(_ item:DrivingAppointment)->some View {
        VStack(alignment:.leading,spacing:8) {
        Button { editing=item } label: {
            HStack(spacing:12) { Image(systemName:item.completed ? "checkmark.circle.fill" : "steeringwheel").foregroundStyle(item.completed ? RoadTheme.success : Color.roadBlue)
                VStack(alignment:.leading,spacing:5) { Text(item.date,format:.dateTime.day().month().hour().minute()).font(.headline);Text(item.focus.isEmpty ? rwText("Занятие по вождению") : item.focus).font(.subheadline);if !item.location.isEmpty { Text(item.location).font(.caption).foregroundStyle(.secondary) } }
        } }
        if item.completed || item.date<=Date() { Button(rwText("Записать после вождения")) {
            if let existing=notebook.value.notes.first(where:{$0.appointmentID==item.id}) { note=existing }
            else { var record=DrivingNote();record.date=min(item.date,Date());record.minutes=item.minutes;record.text=item.focus;record.appointmentID=item.id;note=record }
        }.frame(minHeight:44) }
        }.swipeActions { Button(role:.destructive) { deletion=item } label: { Label(rwText("Удалить"),systemImage:"trash") } }
    }
}
private struct AppointmentEditor:View {
    @State var item:DrivingAppointment
    let initial:DrivingAppointment
    @State private var confirmExit=false
    @ObservedObject var notebook:NotebookModel
    @Environment(\.dismiss) private var dismiss
    init(initial:DrivingAppointment,notebook:NotebookModel) { _item=State(initialValue:initial);self.initial=initial;self.notebook=notebook }
    var body:some View { Form {
        DatePicker(rwText("Дата"),selection:$item.date)
        Stepper(rwText("\(item.minutes) мин"),value:$item.minutes,in:5...240,step:5)
        TextField(rwText("Место встречи"),text:$item.location)
        Text("\(item.location.count) / 300").font(.caption).foregroundStyle(item.location.count>300 ? .red : .secondary)
        TextField(rwText("Что потренировать"),text:$item.focus,axis:.vertical)
        Text("\(item.focus.count) / 1000").font(.caption).foregroundStyle(item.focus.count>1000 ? .red : .secondary)
        Toggle(rwText("Занятие завершено"),isOn:$item.completed)
        Text(rwText("Самооценка. Результат не меняет учебный прогресс.")).font(.footnote).foregroundStyle(.secondary)
        if let error=notebook.error { Notice(text:error) }
    }.navigationTitle(rwText("Запланировать вождение")).toolbar {
        ToolbarItem(placement:.cancellationAction) { Button(rwText("Отмена")) { if item != initial { confirmExit=true } else { dismiss() } } }
        ToolbarItem(placement:.confirmationAction) { Button(rwText("Сохранить")) { save() }.disabled(!item.valid) }
    }.interactiveDismissDisabled(item != initial)
        .confirmationDialog(rwText("Сохранить изменения?"),isPresented:$confirmExit,titleVisibility:.visible) {
            Button(rwText("Сохранить")) { save() }.disabled(!item.valid)
            Button(rwText("Не сохранять"),role:.destructive) { dismiss() }
            Button(rwText("Продолжить редактирование"),role:.cancel) {}
        } }
    private func save() { guard item.valid else { return };if notebook.update({ value in if let i=value.appointments.firstIndex(where:{$0.id==item.id}) { value.appointments[i]=item } else { value.appointments.append(item) } }) { dismiss() } }
}
