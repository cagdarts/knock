import Foundation

extension Row {
    /// Made-up sessions for screenshots.
    public static func demo(now: Date) -> [Row] {
        func row(_ agent: Agent, _ title: String, _ project: String, _ detail: String, _ state: State, _ minutes: Double) -> Row {
            Row(id: title, title: title, project: project, detail: detail, source: agent.name, state: state, since: now - minutes * 60, place: .unknown)
        }
        return [row(.claude, "Release 2.1", "weather-app", "Needs permission · git push origin main", .blocked, 0),
                row(.codex, "Checkout redesign", "web-store", "Asking · Keep the guest checkout?", .blocked, 3),
                row(.claude, "Fix login flow", "web-store", "Done · All 48 tests pass.", .done, 6),
                row(.claude, "Update the docs", "weather-app", "Working · weather-app", .working, 2)]
    }
}
