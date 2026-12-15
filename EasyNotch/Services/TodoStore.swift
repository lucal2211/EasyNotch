import Foundation
import Combine

/// A quick to-do list that lives in EasyNotch (unlike Reminders, no syncing and no dates).
final class TodoStore: ObservableObject {
    struct Todo: Identifiable, Codable, Equatable {
        var id = UUID()
        var text: String
        var isDone = false
        var doneAt: Date?
    }

    @Published private(set) var todos: [Todo] = [] { didSet { save() } }

    private static var fileURL: URL {
        NotesStore.fileURL.deletingLastPathComponent().appendingPathComponent("todos.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode([Todo].self, from: data) {
            // Finished items disappear the day after they were checked off
            todos = decoded.filter { todo in
                guard todo.isDone, let doneAt = todo.doneAt else { return true }
                return Calendar.current.isDateInToday(doneAt)
            }
        }
    }

    var openCount: Int { todos.filter { !$0.isDone }.count }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        todos.insert(Todo(text: trimmed), at: 0)
    }

    func toggle(_ todo: Todo) {
        guard let index = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        todos[index].isDone.toggle()
        todos[index].doneAt = todos[index].isDone ? Date() : nil
        // Open items first, finished ones at the bottom
        let item = todos.remove(at: index)
        if item.isDone { todos.append(item) } else { todos.insert(item, at: 0) }
    }

    func remove(_ todo: Todo) {
        todos.removeAll { $0.id == todo.id }
    }

    func clearDone() {
        todos.removeAll { $0.isDone }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(todos) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }
}
