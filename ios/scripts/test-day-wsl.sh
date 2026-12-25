#!/usr/bin/env bash
# Run in husk-swift after tests/run.sh builds the in-memory Core modules.
# Test the app models directly. Only replace UI, drawing and localization dependencies.
set -eu
A=$(cd "$(dirname "$0")/../AppSources" && pwd)
D=$(mktemp -d)
cd "$D"

B=/root/husk-core/.build/debug
cat > Check.swift <<'EOF'
import Foundation
import SwiftData
import Observation
typealias LocalizedStringKey = String
struct DropMap {}
struct CarriedTask {}
enum L10n { static func string(_ s:String) -> String {s} }
enum PlannerFormat { static func minutes(_ n:Int) -> String {String(n)} }
extension String { init(localized:String){self=localized} }
enum AccessibilityNotification {
    struct Announcement { init(_ s:String){}; func post(){} }
}
EOF
sed '/^struct UndoToast/,$d; /^import/d' "$A/Support/UndoCenter.swift" >> Check.swift
sed '/^enum TaskColour/,$d; /^import SwiftUI/d' "$A/Calendar/AgendaTask.swift" >> Check.swift
sed '/^import SwiftUI/d' "$A/Calendar/AgendaModel.swift" >> Check.swift
cat >> Check.swift <<'EOF'

@main struct Check {
    @MainActor static func main() throws {
        let c = try ModelContainer(for: TaskItem.self, TaskStep.self, RepeatSeries.self, configurations: ModelConfiguration(isStoredInMemoryOnly:true))
        let store = TaskStore(context:c.mainContext)
        let agenda = AgendaStore(store:store, context:c.mainContext)
        let undo=UndoCenter()
        var draft=TaskDraft(period:.anytime,day:Date())
        draft.title="A"
        let a=try agenda.add(draft)
        draft.title="B"
        let b=try agenda.add(draft)
        let model=AgendaModel(agenda:agenda,undo:undo)
        model.toggleDone(a.id)
        let first=model.completedAt
        precondition(first != nil && undo.message?.canUndo==true)
        model.toggleDone(b.id)
        precondition(model.completedAt! >= first!)
        undo.undo()
        precondition(a.state == .done && b.state != .done && model.completedAt==nil)
        model.toggleDone(b.id)
        model.toggleDone(a.id)
        precondition(model.completedAt==nil && undo.message==nil)
        undo.undo()
        precondition(a.state != .done && b.state == .done)
        model.delete(a.id)
        draft.title="C"
        model.add(draft)
        precondition(undo.message==nil)
        undo.undo()
        let titles=try agenda.tasks(on:Date()).map(\.title)
        precondition(titles.contains("C") && !titles.contains("A"))
        enum Failure:Error {case save}
        let result:Bool?=model.act({ _ in throw Failure.save },message:{ _ in fatalError("success on failure") })
        precondition(result==nil && undo.message?.canUndo==false && model.completedAt==nil)
        print("OK: consecutive completions, undo, reopen, silent add, simulated failed change")
    }
}
EOF
/opt/swift/usr/bin/swiftc -swift-version 5 -parse-as-library -I "$B/Modules" Check.swift "$B"/{SwiftData,TaskCore,PlannerCore,CaptureCore}.build/*.swift.o -o check
./check
