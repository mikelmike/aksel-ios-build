import Foundation
import SwiftUI

public struct ExamHistoryView: View {
    @EnvironmentObject var ctx: AppContext
    private func label(_ k: String) -> String {
        switch k {
        case StatsStore.examDiagnostic: return "Diagnostic"
        case StatsStore.examSection: return "Section test"
        case StatsStore.examMock: return "Full mock"
        case StatsStore.examQuickEval: return "Quick eval"
        default: return "Legacy exam"
        }
    }
    public var body: some View {
        let runs = ctx.stats.examHistory()
        List {
            if runs.isEmpty { Text("No exams yet.").foregroundColor(AkselTheme.dim) }
            ForEach(runs) { run in
                let pct = run.total > 0 ? 100 * run.right / run.total : 0
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(label(run.kind)).bold(); Spacer(); Text("\(pct)%").bold().foregroundColor(pct >= ctx.pack.passPct ? .green : AkselTheme.dim) }
                    Text("\(run.right)/\(run.total) correct · \(run.date)").font(.caption).foregroundColor(AkselTheme.dim)
                    if !run.bySection.isEmpty {
                        Text(run.bySection.keys.sorted().map { sec in let v = run.bySection[sec] ?? (0,0); return "\(ctx.pack.label(sec)) \(v.0)/\(v.1)" }.joined(separator: " · ")).font(.caption2).foregroundColor(AkselTheme.dim)
                    }
                    if !run.misses.isEmpty {
                        Text("Misses: " + run.misses.prefix(5).compactMap { ctx.bank.byId($0.0)?.prompt ?? $0.0 }.joined(separator: " • ")).font(.caption2).foregroundColor(AkselTheme.dim).lineLimit(3)
                    }
                }.padding(.vertical,4)
            }
        }.navigationTitle("Exam history")
    }
}

public struct ProgressDetailView: View {
    @EnvironmentObject var ctx: AppContext
    public var body: some View {
        List {
            Section("Overall") {
                row("Miles", "\(ctx.stats.miles())")
                row("Streak", "\(ctx.stats.streak()) days")
                row("Study time", "\(ctx.stats.studyMs()/60000) minutes")
                row("Receipt taps", "\(ctx.stats.receiptTaps())")
                row("Due reviews", "\(ctx.planner.dueCount())")
            }
            Section("Sections") {
                ForEach(ctx.pack.orderedSections(bank: ctx.bank), id: \.self) { sec in
                    let cov = ctx.stats.sectionCoverage(sec, bank: ctx.bank)
                    let ready = ctx.stats.sectionReadiness(sec, bank: ctx.bank)
                    VStack(alignment:.leading,spacing:5) {
                        HStack { Text(ctx.pack.label(sec)).bold(); Spacer(); Text("\(ready)%").foregroundColor(ctx.pack.sectionColor(sec)) }
                        ProgressView(value: Double(ready), total: 100).tint(ctx.pack.sectionColor(sec))
                        Text("seen \(cov.0)/\(cov.1) · mastered \(ctx.stats.masteredCount(sec,bank:ctx.bank)) · best test \(ctx.stats.sectionExamBest(sec).map { String($0) } ?? "—")%").font(.caption).foregroundColor(AkselTheme.dim)
                    }.padding(.vertical,3)
                }
            }
        }.navigationTitle("Progress")
    }
    private func row(_ a:String,_ b:String)->some View{HStack{Text(a);Spacer();Text(b).foregroundColor(AkselTheme.dim)}}
}

public struct GoalsBadgesView: View {
    @EnvironmentObject var ctx: AppContext
    struct G: Identifiable { let id:String; let title:String; let detail:String; let done:Bool; let progress:Double }
    public var body: some View {
        let mockPassed = ctx.stats.examHistory().contains { $0.kind==StatsStore.examMock && $0.total>0 && 100*$0.right/$0.total >= ctx.pack.passPct }
        let secs = ctx.pack.orderedSections(bank:ctx.bank)
        let passed = secs.filter { (ctx.stats.sectionExamBest($0) ?? 0) >= ctx.pack.passPct }
        let goals=[
            G(id:"m",title:"Earn 1,000 miles",detail:"\(ctx.stats.miles())/1000",done:ctx.stats.miles()>=1000,progress:min(1,Double(ctx.stats.miles())/1000)),
            G(id:"s",title:"Study 7 days in a row",detail:"\(ctx.stats.streak())/7",done:ctx.stats.streak()>=7,progress:min(1,Double(ctx.stats.streak())/7)),
            G(id:"r",title:"Open 25 receipts",detail:"\(ctx.stats.receiptTaps())/25",done:ctx.stats.receiptTaps()>=25,progress:min(1,Double(ctx.stats.receiptTaps())/25)),
            G(id:"p",title:"Finish a perfect session",detail:ctx.stats.perfectSessions()>0 ? "done" : "not yet",done:ctx.stats.perfectSessions()>0,progress:ctx.stats.perfectSessions()>0 ? 1:0),
            G(id:"x",title:"Pass a full mock exam",detail:mockPassed ? "passed" : "not yet",done:mockPassed,progress:mockPassed ? 1:0),
            G(id:"a",title:"Pass every section test",detail:"\(passed.count)/\(secs.count)",done:!secs.isEmpty && passed.count==secs.count,progress:secs.isEmpty ? 0:Double(passed.count)/Double(secs.count))
        ]
        List(goals){g in VStack(alignment:.leading,spacing:6){HStack{Text(g.done ? "🏅" : "○");Text(g.title).bold();Spacer();Text(g.detail).font(.caption).foregroundColor(AkselTheme.dim)};ProgressView(value:g.progress).tint(g.done ? .green:Color(hex:ctx.pack.accentHex))}.padding(.vertical,4)}.navigationTitle("Goals & badges")
    }
}

public struct AskParityView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var query=""
    @State private var activeSession:ActiveSessionConfig?=nil
    private let stop:Set<String>=["the","and","for","are","was","were","what","which","how","why","does","did","with","from","that","this","you","your","can","could","should","would","about","into","over","after","before","between","through","during","each","other","some","such","not","only","than","who","whom","their","they","them","she","his","her"]
    private func words()->[String]{query.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).filter{$0.count>=3 && !stop.contains($0)}}
    private func hits()->[BankItem]{
        let ws=words(); guard !ws.isEmpty else{return []}
        return ctx.bank.items.map{it in
            let hay="\(it.prompt) \(it.answer) \(it.explanation) \(it.stimulus) \(it.options.joined(separator:" "))".lowercased()
            return (it,ws.reduce(0){$0+(hay.contains($1) ? 1:0)})
        }.filter{$0.1>0}.sorted{$0.1>$1.1}.prefix(12).map{$0.0}
    }
    public var body: some View {
        VStack{
            TextField(ctx.pack.s("ask_hint").isEmpty ? "Search a rule, term, or formula" : ctx.pack.s("ask_hint"),text:$query).textFieldStyle(.roundedBorder).padding()
            if words().isEmpty {Text("Type a topic — matching questions and worked explanations appear below.").foregroundColor(AkselTheme.dim).padding();Spacer()}
            else if hits().isEmpty {Text("Nothing in the bank covers that yet — try a broader term.").foregroundColor(AkselTheme.dim).padding();Spacer()}
            else {List(hits()){item in VStack(alignment:.leading,spacing:6){Text("\(ctx.pack.label(item.section)) · \(item.unitId)").font(.caption).foregroundColor(AkselTheme.dim);Text(item.prompt).font(.headline);if !item.explanation.isEmpty{Text(item.explanation).font(.caption).foregroundColor(AkselTheme.dim).lineLimit(5)};Button("Drill this →"){activeSession=ActiveSessionConfig(title:"Ask result",subtitle:"One focused question",items:[item],examMode:false)}.foregroundColor(Color(hex:ctx.pack.accentHex))}.padding(.vertical,4)}.listStyle(.plain)}
        }.navigationTitle("Ask")
        .fullScreenCover(item:$activeSession){cfg in SessionRunnerModal(config:cfg).environmentObject(ctx)}
    }
}

struct GlossaryTerm:Identifiable{var id:String{term};let term:String;let definition:String;let section:String}
public struct GlossaryParityView: View {
    @EnvironmentObject var ctx:AppContext
    @State private var query=""
    private func terms()->[GlossaryTerm]{
        guard let url=AppContext.findPackResourceURL(dir:ctx.currentPackDir,relativePath:"glossary.json"),let data=try?Data(contentsOf:url),let arr=try?JSONSerialization.jsonObject(with:data) as? [[String:Any]] else{return []}
        return arr.map{GlossaryTerm(term:$0["term"] as? String ?? "",definition:$0["definition"] as? String ?? "",section:$0["section"] as? String ?? "")}.filter{!$0.term.isEmpty}
    }
    public var body: some View{
        let all=terms();let q=query.lowercased();let shown=all.filter{q.isEmpty || $0.term.lowercased().contains(q) || $0.definition.lowercased().contains(q)}
        VStack{TextField("Search terms…",text:$query).textFieldStyle(.roundedBorder).padding();if shown.isEmpty{Text(all.isEmpty ? "No glossary in this pack." : "No terms match.").foregroundColor(AkselTheme.dim).padding();Spacer()}else{List(shown){t in VStack(alignment:.leading,spacing:5){Text(t.term).bold();Text(t.definition).font(.caption).foregroundColor(AkselTheme.dim);if !t.section.isEmpty{Text(ctx.pack.label(t.section)).font(.caption2).foregroundColor(Color(hex:ctx.pack.accentHex))}}.padding(.vertical,3)}.listStyle(.plain)}}.navigationTitle(ctx.pack.s("glossary_title").isEmpty ? "Glossary" : ctx.pack.s("glossary_title"))
    }
}

struct Lesson:Identifiable{var id:String{section+topic+title};let section:String;let topic:String;let title:String;let body:String}
public struct LessonsParityView: View {
    @EnvironmentObject var ctx:AppContext
    @State private var selected:Lesson?=nil
    private func lessons()->[Lesson]{
        guard let url=AppContext.findPackResourceURL(dir:ctx.currentPackDir,relativePath:"lessons.json"),let data=try?Data(contentsOf:url),let arr=try?JSONSerialization.jsonObject(with:data) as? [[String:Any]] else{return []}
        return arr.map{Lesson(section:$0["section"] as? String ?? "",topic:$0["topic"] as? String ?? "",title:$0["title"] as? String ?? "",body:$0["body"] as? String ?? "")}.filter{!$0.title.isEmpty}
    }
    public var body: some View{
        let all=lessons()
        Group{if all.isEmpty{Text("No study guides in this pack.").foregroundColor(AkselTheme.dim).padding()}else{List(all){l in Button(action:{selected=l}){VStack(alignment:.leading,spacing:5){Text(ctx.pack.label(l.section)).font(.caption).foregroundColor(Color(hex:ctx.pack.accentHex));Text(l.title).font(.headline).foregroundColor(AkselTheme.text);Text(String(l.body.prefix(150))+(l.body.count>150 ? "…" : "")).font(.caption).foregroundColor(AkselTheme.dim)}.padding(.vertical,4)}.buttonStyle(.plain)}}}
        .navigationTitle(ctx.pack.s("lessons_title").isEmpty ? "Study guides" : ctx.pack.s("lessons_title"))
        .sheet(item:$selected){l in NavigationStack{ScrollView{Text(l.body).padding(20).frame(maxWidth:.infinity,alignment:.leading)}.navigationTitle(l.title).navigationBarTitleDisplayMode(.inline)}}
    }
}
