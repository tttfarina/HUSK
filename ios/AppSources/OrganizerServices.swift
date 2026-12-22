import Foundation
import CaptureCore
import TaskCore
import ShoppingCore
import PrioritizationCore

/// Stores and shared view models used by the "Organise" tab. Built once in `AppStorage`.
@MainActor
struct OrganizerServices {
    let noteStore: NoteStore
    let taskStore: TaskStore
    let shoppingStore: ShoppingStore
    let noteModel: NoteListViewModel
    let todayModel: TodayViewModel
    let domainModel: DomainListViewModel
    let shoppingModel: ShoppingViewModel
}
