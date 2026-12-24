import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Model

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let ink = Color(hex: 0x33243D)
    static let plum = Color(hex: 0x2C2136)
}

enum Status: CaseIterable {
    case waiting, working, done, failed, idle

    var label: String {
        switch self {
        case .waiting: return "Needs you"
        case .working: return "Working"
        case .done: return "Done"
        case .failed: return "Failed"
        case .idle: return "Idle"
        }
    }
    /// Color of the time badge and the alert ring. The tile's own color belongs to the project.
    var badge: Color {
        switch self {
        case .waiting: return Color(hex: 0xFFC21A)
        case .working, .idle: return .white.opacity(0.6)
        case .done: return Color(hex: 0x1C7A48)
        case .failed: return Color(hex: 0xD02A48)
        }
    }
    var badgeInk: Color { self == .done || self == .failed ? .white : .ink }
    var needsYou: Bool { self == .waiting || self == .failed }
}

/// Project color: the character's skin plus the tile's pastel background.
enum Tint: String, CaseIterable {
    case orange, blue, green, pink, purple, yellow, teal, gray
    var name: String {
        switch self {
        case .orange: return "Orange"
        case .blue: return "Blue"
        case .green: return "Green"
        case .pink: return "Pink"
        case .purple: return "Purple"
        case .yellow: return "Yellow"
        case .teal: return "Teal"
        case .gray: return "Gray"
        }
    }
    var hex: (skin: UInt32, tile: UInt32) {
        switch self {
        case .orange: return (0xD97757, 0xFFDAC7)
        case .blue: return (0x4A8BEF, 0xC5DEFF)
        case .green: return (0x45AB70, 0xC4EDCF)
        case .pink: return (0xE8699C, 0xFFD0E1)
        case .purple: return (0x9270E3, 0xDED0FF)
        case .yellow: return (0xDFA01C, 0xFFEBAD)
        case .teal: return (0x22A3A8, 0xBCEBEA)
        case .gray: return (0x7D8398, 0xDDE0EA)
        }
    }
    var skin: Color { Color(hex: hex.skin) }
    var tile: Color { Color(hex: hex.tile) }
}

enum Kind: String, CaseIterable {
    case classic, cat, bunny, bear, robot, ghost
    var name: String {
        switch self {
        case .classic: return "Classic"
        case .cat: return "Cat"
        case .bunny: return "Bunny"
        case .bear: return "Bear"
        case .robot: return "Robot"
        case .ghost: return "Ghost"
        }
    }
}

/// An agent that another agent started and manages.
struct Subagent: Identifiable, Equatable {
    let id: String
    var type: String             // "Explore", "general-purpose"…
    var title = ""               // the task its manager gave it
    var status: Status = .working
    var activity = "Getting started"
    var prompt = ""              // the full instructions, shown in the detail view
    var result = ""
    var steps: [Step] = []       // latest last
    var since = Date()
    var finished: Date?
    var seen = Date()
    struct Step: Equatable { let at: Date, text: String }
    var name: String { title.isEmpty ? (type.isEmpty ? "Subagent" : type) : title }
}

struct Agent: Identifiable {
    let id: String               // Claude session id
    var name: String
    var project: String
    var status: Status = .idle
    var since = Date()
    var activity = ""
    var pid: Int32?
    var subagents: [Subagent] = []
    var planned: [(type: String, title: String, prompt: String)] = []   // handed out, not started yet
    var gone: Set<String> = []   // finished subagents, so late events do not bring them back
    var waiter = ""              // subagent that asked for permission (empty for the main agent)
    var listedWaiting = false    // whether Claude's own list has seen this wait too

    var detail: String {
        switch status {
        case .waiting: return activity.isEmpty ? "Waiting for your answer" : activity
        case .working: return activity.isEmpty ? "Working" : activity
        case .done: return "Finished, ready for you to look"
        case .failed: return "Stopped by an API error"
        case .idle: return "Ready for a new task"
        }
    }
}

func projectName(_ cwd: String) -> String {
    var path = cwd
    if let r = path.range(of: "/.claude/worktrees/") { path = String(path[..<r.lowerBound]) }
    if path.contains("/scratch-workspaces/") { return "No folder" }
    if path == NSHomeDirectory() { return "Home folder" }
    let last = (path as NSString).lastPathComponent
    return last.isEmpty ? "No folder" : last
}

func describe(_ tool: String, _ input: [String: Any]) -> String {
    let file = ((input["file_path"] as? String ?? input["notebook_path"] as? String ?? "") as NSString).lastPathComponent
    switch tool {
    case "Bash": return (input["description"] as? String) ?? "Running a command"
    case "Edit", "Write", "NotebookEdit": return "Writing \(file)"
    case "Read": return "Reading \(file)"
    case "Grep", "Glob": return "Searching the code"
    case "WebSearch", "WebFetch": return "Searching the web"
    case "Agent", "Task": return "Running a subagent"
    default: return tool.hasPrefix("mcp__") ? "Using a connected tool" : "Using \(tool)"
    }
}

func request(_ tool: String, _ input: [String: Any]) -> String {
    let file = ((input["file_path"] as? String ?? "") as NSString).lastPathComponent
    switch tool {
    case "AskUserQuestion": return "Asking you a question"
    case "ExitPlanMode": return "Waiting for you to approve the plan"
    case "Bash": return "Asks to run: " + (input["command"] as? String ?? "command").replacingOccurrences(of: "\n", with: " ").prefix(120)
    case "Edit", "Write", "NotebookEdit": return "Asks to write \(file)"
    default: return tool.hasPrefix("mcp__") ? "Asks to use a connected tool" : "Asks to use \(tool)"
    }
}

final class Store: ObservableObject {
    @Published var agents: [Agent] = [] {
        didSet {
            changed()
        }
    }
    @Published var compact: Bool { didSet { defaults.set(compact, forKey: "compact") } }
    @Published var editing = false
    @Published var selected: String?
    @Published var hovered: String?
    @Published var hoveredSub: String?
    @Published var hoveredClose: String?
    /// Managers whose team is unfolded in the full panel. Teams start folded.
    @Published var unfolded: Set<String> = []
    /// The subagent whose details are open; it stays until you close them.
    @Published var openSub: String? {
        didSet {
            guard let old = oldValue, old != openSub else { return }
            for a in agents {
                if let done = a.subagents.first(where: { $0.id == old })?.finished, Date().timeIntervalSince(done) >= goodbye { dismiss(old, of: a.id) }
            }
        }
    }
    @Published private var tints: [String: String]
    @Published private var kinds: [String: String]
    private var order: [String]
    /// Sessions heard from a hook but not yet seen in Claude's list.
    private var unlisted: [String: Agent] = [:]
    private var lastEvent: [String: Date] = [:]
    /// Without a working `claude agents --json`, the hooks alone decide which sessions exist.
    var hooksOnly = false
    /// Sessions that just closed: Claude's list may still show them for a few seconds.
    private var ended: [String: Date] = [:]
    /// Agents you removed from the panel. The session stays open; its card returns when it works or needs you.
    private var parked: [String: Agent] = [:]
    @Published private(set) var hidden: Set<String> { didSet { defaults.set(Array(hidden), forKey: "hidden") } }
    var changed: () -> Void = {}
    var alert: (Agent) -> Void = { _ in }
    var needsPoll: () -> Void = {}
    /// How long a finished subagent stays, so its result can still be opened.
    var goodbye = 60.0
    var open: (Agent) -> Void = { _ in }
    let defaults: UserDefaults

    init(_ d: UserDefaults) {
        defaults = d
        compact = d.object(forKey: "compact") as? Bool ?? true
        tints = d.dictionary(forKey: "colors") as? [String: String] ?? [:]
        kinds = d.dictionary(forKey: "characters") as? [String: String] ?? [:]
        order = d.stringArray(forKey: "order") ?? []
        hidden = Set(d.stringArray(forKey: "hidden") ?? [])
    }

    // MARK: Appearance

    func tint(_ a: Agent) -> Tint { Tint(rawValue: tints[a.project] ?? "") ?? .orange }
    func kind(_ a: Agent) -> Kind { Kind(rawValue: kinds[a.id] ?? "") ?? .classic }
    func setTint(_ t: Tint, _ a: Agent) { tints[a.project] = t.rawValue; defaults.set(tints, forKey: "colors") }
    func setKind(_ k: Kind, _ a: Agent) { kinds[a.id] = k.rawValue; defaults.set(kinds, forKey: "characters") }
    func move(_ id: String, to i: Int) {
        guard let from = agents.firstIndex(where: { $0.id == id }), agents.indices.contains(i), from != i else { return }
        var list = agents
        list.insert(list.remove(at: from), at: i)
        agents = list
        order = list.map(\.id)
        defaults.set(order, forKey: "order")
    }

    /// Give a new session a character unused in its project, and a new project an unused color.
    private func dress(_ a: Agent, among list: [Agent]) {
        if tints[a.project] == nil {
            let open = Set(list.filter { $0.project != a.project }.map { tint($0) })
            let known = Set(tints.values)
            let t = Tint.allCases.first { !known.contains($0.rawValue) } ?? Tint.allCases.first { !open.contains($0) } ?? .gray
            setTint(t, a)
        }
        if kinds[a.id] == nil {
            if kinds.count > 200 { kinds = kinds.filter { k, _ in list.contains { $0.id == k } } }
            let used = Set(list.filter { $0.project == a.project && $0.id != a.id }.map { kind($0) })
            setKind(Kind.allCases.first { !used.contains($0) } ?? .classic, a)
        }
    }

    /// Working agents and agents that need an answer always stay visible.
    func canDismiss(_ a: Agent) -> Bool { a.status != .working && a.status != .waiting }
    func dismissAgent(_ id: String) {
        guard let i = agents.firstIndex(where: { $0.id == id }), canDismiss(agents[i]) else { return }
        parked[id] = agents[i]
        hidden.insert(id)
        hovered = nil; hoveredClose = nil
        agents.remove(at: i)
    }
    func showHidden() {
        let back = Array(parked.values)
        parked = [:]; hidden = []
        agents += back
    }

    // MARK: Live state

    private func set(_ a: inout Agent, _ s: Status) {
        guard a.status != s else { return }
        a.status = s
        a.since = Date()
        if s != .waiting {
            a.listedWaiting = false; a.waiter = ""
            for i in a.subagents.indices where a.subagents[i].status == .waiting { a.subagents[i].status = .working }
        }
    }

    /// An event from a Claude Code hook.
    func apply(_ e: [String: Any]) {
        guard let id = e["session_id"] as? String, let event = e["hook_event_name"] as? String else { return }
        let i = agents.firstIndex { $0.id == id }
        let cwd = e["cwd"] as? String ?? ""
        var a = i.map { agents[$0] } ?? parked[id] ?? unlisted[id] ?? Agent(id: id, name: projectName(cwd), project: projectName(cwd))
        let before = a.status
        if event != "SessionEnd" { ended[id] = nil }
        lastEvent[id] = Date()
        let sub = e["agent_id"] as? String ?? ""
        let tool = e["tool_name"] as? String ?? "", input = e["tool_input"] as? [String: Any] ?? [:]
        // A subagent still running after the main agent finished must not flip the state back to working,
        // and another agent's activity must not clear a pending permission.
        let speaks = a.status == .waiting ? a.waiter == sub : (sub.isEmpty || a.status == .working)

        if ["Agent", "Task"].contains(tool) {
            let job = (type: input["subagent_type"] as? String ?? "general-purpose", title: input["description"] as? String ?? "",
                       prompt: input["prompt"] as? String ?? "")
            if event == "PreToolUse" { a.planned.append(job) }
            // Finished, failed or refused without ever starting
            else if event.hasPrefix("PostToolUse"), let n = a.planned.firstIndex(where: { $0 == job }) { a.planned.remove(at: n) }
        }
        if !sub.isEmpty { follow(&a, sub, event, e, tool, input) }

        switch event {
        case "UserPromptSubmit":
            a.activity = "Reading your request"
            set(&a, .working)
        case "PreToolUse" where tool == "AskUserQuestion", "PermissionRequest":
            a.activity = request(tool, input)
            a.waiter = sub
            set(&a, .waiting)
        case "PreToolUse" where speaks:
            a.activity = describe(tool, input)
            set(&a, .working)
        case "PostToolUse" where speaks, "PostToolUseFailure" where speaks:
            if a.status == .waiting { a.activity = "Carrying on" }
            set(&a, .working)
        case "Stop": set(&a, .done)
        case "StopFailure": set(&a, .failed)
        case "Interrupt":
            a.subagents = []; a.planned = []
            set(&a, .idle)
        case "SessionEnd":
            unlisted[id] = nil
            parked[id] = nil; hidden.remove(id)
            lastEvent[id] = nil
            ended[id] = Date()
            if let i { agents.remove(at: i) }
            needsPoll()
            return
        default: break
        }
        if let i { agents[i] = a }
        else if parked[id] != nil {
            guard !canDismiss(a) else { parked[id] = a; return }
            parked[id] = nil; hidden.remove(id)
            agents.append(a)
            alert(a)
        }
        else if hooksOnly { dress(a, among: agents + [a]); agents.append(a) }
        else { unlisted[id] = a; needsPoll() }
        if i != nil && a.status != before { alert(a) }
    }

    /// Keeps one subagent of `a` up to date.
    private func follow(_ a: inout Agent, _ sub: String, _ event: String, _ e: [String: Any], _ tool: String, _ input: [String: Any]) {
        if event == "SubagentStart" { a.gone.remove(sub) }
        guard !a.gone.contains(sub) else { return }
        if event == "SubagentStop" {
            a.gone.insert(sub)
            guard let i = a.subagents.firstIndex(where: { $0.id == sub }) else { return }
            a.subagents[i].status = .done
            a.subagents[i].activity = "Finished"
            a.subagents[i].finished = Date()
            a.subagents[i].result = (e["last_assistant_message"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let id = a.id
            DispatchQueue.main.asyncAfter(deadline: .now() + goodbye) { [weak self] in self?.dismiss(sub, of: id) }
            return
        }
        let type = e["agent_type"] as? String ?? ""
        if !a.subagents.contains(where: { $0.id == sub }) { a.subagents.append(Subagent(id: sub, type: type)) }
        let i = a.subagents.firstIndex { $0.id == sub }!
        // Its first events can arrive before SubagentStart, so match the task whenever it is still missing.
        if a.subagents[i].title.isEmpty, let n = a.planned.firstIndex(where: { $0.type == type }) ?? (event == "SubagentStart" ? a.planned.indices.first : nil) {
            let job = a.planned.remove(at: n)
            a.subagents[i].title = job.title
            a.subagents[i].prompt = job.prompt
            a.subagents[i].type = type
        }
        a.subagents[i].seen = Date()
        switch event {
        case "PermissionRequest": a.subagents[i].status = .waiting; a.subagents[i].activity = request(tool, input)
        case "PreToolUse":
            a.subagents[i].status = .working
            a.subagents[i].activity = describe(tool, input)
            a.subagents[i].steps = a.subagents[i].steps.suffix(5) + [.init(at: Date(), text: a.subagents[i].activity)]
        case "PostToolUse", "PostToolUseFailure": a.subagents[i].status = .working
        default: break
        }
    }

    private func dismiss(_ sub: String, of id: String) {
        guard let i = agents.firstIndex(where: { $0.id == id }), agents[i].gone.contains(sub), openSub != sub else { return }
        agents[i].subagents.removeAll { $0.id == sub }
        if hoveredSub == sub { hoveredSub = nil }
    }

    /// Output of `claude agents --json`: decides which sessions are open and repairs missed states.
    func merge(_ list: [[String: Any]], polledAt: Date) {
        ended = ended.filter { Date().timeIntervalSince($0.value) < 15 }
        var next: [Agent] = [], alerts: [Agent] = []
        for item in list {
            guard let id = item["sessionId"] as? String ?? item["id"] as? String, ended[id] == nil else { continue }
            let cwd = item["cwd"] as? String ?? "", project = projectName(cwd)
            let known = agents.first { $0.id == id } ?? parked[id] ?? unlisted[id]
            var a = known ?? Agent(id: id, name: project, project: project)
            let isNew = !agents.contains { $0.id == id }, before = a.status
            // Keep the project and its color even if the folder changes mid-session.
            if isNew { a.project = project }
            if let n = item["name"] as? String, !n.isEmpty { a.name = n }
            a.pid = (item["pid"] as? NSNumber)?.int32Value
            let state = item["status"] as? String ?? item["state"] as? String ?? ""
            if known == nil, let ms = item["startedAt"] as? Double { a.since = Date(timeIntervalSince1970: ms / 1000) }
            // If a hook has just reported, that is newer.
            if lastEvent[id].map({ polledAt.timeIntervalSince($0) > 1 }) ?? true {
                switch state {
                case "busy", "working":
                    // The desktop app can report "busy" while waiting; only clear the wait if the list saw it too.
                    if a.status != .waiting || a.listedWaiting {
                        if a.status != .working { a.activity = "" }
                        set(&a, .working)
                    }
                case "waiting", "blocked":
                    if a.status != .waiting {
                        a.activity = (item["waitingFor"] as? String) == "permission prompt" ? "Waiting for your permission" : ""
                    }
                    set(&a, .waiting)
                    a.listedWaiting = true
                case "idle", "done":
                    if a.status == .working || a.status == .waiting || (known == nil && state == "done") { set(&a, .done) }
                case "failed": set(&a, .failed)
                case "stopped": set(&a, .idle)
                default: break
                }
            }
            // A subagent whose end was missed must not hang there forever.
            if a.status != .working && a.status != .waiting { a.subagents.removeAll { Date().timeIntervalSince($0.seen) > 900 } }
            unlisted[id] = nil
            if hidden.contains(id) {
                if canDismiss(a) { parked[id] = a; continue }
                parked[id] = nil; hidden.remove(id)
            }
            if !isNew && a.status != before { alerts.append(a) }
            next.append(a)
        }
        // Existing tiles stay put; new ones follow the saved order, or go last.
        let shown = agents.map(\.id)
        func rank(_ a: Agent) -> Int { shown.firstIndex(of: a.id) ?? (1000 + (order.firstIndex(of: a.id) ?? 1000)) }
        next = next.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        for a in next { dress(a, among: next) }
        let ids = Set(next.map(\.id))
        unlisted = unlisted.filter { k, _ in (lastEvent[k].map { Date().timeIntervalSince($0) < 600 }) ?? false }
        let open = Set(list.compactMap { $0["sessionId"] as? String ?? $0["id"] as? String })
        parked = parked.filter { open.contains($0.key) }
        if !hidden.isSubset(of: open) { hidden.formIntersection(open) }
        lastEvent = lastEvent.filter { ids.contains($0.key) || unlisted[$0.key] != nil || parked[$0.key] != nil }
        if let s = selected, !ids.contains(s) { selected = nil }
        agents = next
        alerts.forEach(alert)
    }

    // MARK: Interaction

    var focus: Agent? {
        agents.first { $0.id == hovered } ?? agents.first { $0.status == .waiting }
            ?? agents.first { $0.status == .failed }
    }
    private func find(_ sub: String?) -> (sub: Subagent, manager: Agent)? {
        for a in agents { if let s = a.subagents.first(where: { $0.id == sub }) { return (s, a) } }
        return nil
    }
    var focusSub: (sub: Subagent, manager: Agent)? { find(hoveredSub) }
    var opened: (sub: Subagent, manager: Agent)? { find(openSub) }
    func showSub(_ id: String) {
        guard compact else { hoveredSub = nil; openSub = id; return }
        transition { self.hoveredSub = nil; self.openSub = id; self.compact = false }
    }
    func hoverSub(_ id: String, _ on: Bool) {
        if on { hoveredSub = id } else if hoveredSub == id { hoveredSub = nil }
    }
    func hover(_ id: String, _ on: Bool) {
        if on { hovered = id } else if hovered == id { hovered = nil }
    }
    func phase(_ a: Agent) -> Double { Double(a.id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 100) * 0.13 }
    func customize(_ id: String?) {
        openSub = nil
        guard compact else { editing = true; selected = id; return }
        transition { self.compact = false; self.editing = true; self.selected = id }
    }
    /// View change; the window wraps it in a short transition.
    var transition: (@escaping () -> Void) -> Void = { $0() }
    func setCompact(_ on: Bool) {
        guard compact != on else { return }
        transition { self.hovered = nil; self.compact = on }
    }

    /// Click: brings the session's app forward and marks a finished one as seen.
    func activate(_ id: String) {
        guard let i = agents.firstIndex(where: { $0.id == id }) else { return }
        open(agents[i])
        if agents[i].status == .done || agents[i].status == .failed { set(&agents[i], .idle) }
    }

    /// --demo: four managers, each with a team.
    func loadTeams() {
        func sub(_ id: String, _ title: String, _ s: Status, _ act: String, _ ago: Double, _ type: String = "general-purpose") -> Subagent {
            let start = Date(timeIntervalSinceNow: -ago)
            return Subagent(id: id, type: type, title: title, status: s, activity: act, prompt: "\(title). Keep the change small, and report what you did and which files you touched.",
                            result: s == .done ? "Done. Everything passes, and nothing outside this task was changed." : "",
                            steps: [.init(at: start.addingTimeInterval(ago * 0.1), text: "Searching the code"), .init(at: start.addingTimeInterval(ago * 0.4), text: "Reading index.ts"),
                                    .init(at: start.addingTimeInterval(ago * 0.8), text: act)], since: start, finished: s == .done ? Date() : nil)
        }
        func agent(_ n: String, _ p: String, _ s: Status, _ ago: Double, _ act: String, _ subs: [Subagent]) -> Agent {
            Agent(id: "demo/" + n, name: n, project: p, status: s, since: .init(timeIntervalSinceNow: -ago), activity: act, subagents: subs)
        }
        agents = [
            agent("Checkout flow", "shop-web", .working, 312, "Running 2 subagents", [
                sub("a1", "Build the form", .working, "Writing Checkout.tsx", 120), sub("a2", "Add Stripe", .working, "Running a command", 95)]),
            agent("Fix the tests", "api-server", .waiting, 41, "Asks to run: npm install", [
                sub("b1", "Find flaky tests", .done, "Finished", 210, "Explore"), sub("b2", "Update packages", .waiting, "Asks to run: npm install", 41), sub("b3", "Review the fix", .working, "Reading session.ts", 33)]),
            agent("Login screen", "mobile-app", .working, 186, "Running a subagent", [
                sub("c1", "Check the design", .working, "Reading Login.swift", 74, "Explore")]),
            agent("Update the docs", "handbook", .working, 260, "Running 4 subagents", [
                sub("d1", "Write the intro", .done, "Finished", 200), sub("d2", "Check the links", .working, "Searching the web", 150), sub("d3", "Translate it", .working, "Writing README.tr.md", 90), sub("d4", "Take screenshots", .working, "Running a command", 45)])]
        for (x, k) in zip(agents, [Kind.classic, .cat, .bunny, .ghost]) { dress(x, among: agents); setKind(k, x) }
    }

    func loadDemo() {
        func a(_ n: String, _ p: String, _ s: Status, _ ago: Double, _ act: String = "", _ subs: [Subagent] = []) -> Agent {
            Agent(id: p + "/" + n, name: n, project: p, status: s, since: .init(timeIntervalSinceNow: -ago), activity: act, subagents: subs)
        }
        agents = [a("Checkout flow", "shop-web", .waiting, 48, "Asks to run: npm install stripe"),
                  a("Fix the tests", "api-server", .working, 252, "Running 3 subagents", [
                    Subagent(id: "1", type: "Explore", title: "Find flaky tests", activity: "Searching the code",
                             prompt: "Look through the test suite for tests that fail only sometimes. Check timers, shared state and network calls, and list each one with its file and line.",
                             steps: [.init(at: .init(timeIntervalSinceNow: -58), text: "Searching the code"), .init(at: .init(timeIntervalSinceNow: -41), text: "Reading session.test.ts"),
                                     .init(at: .init(timeIntervalSinceNow: -22), text: "Reading clock.ts"), .init(at: .init(timeIntervalSinceNow: -6), text: "Searching the code")],
                             since: .init(timeIntervalSinceNow: -64)),
                    Subagent(id: "2", type: "general-purpose", title: "Fix the session tests", activity: "Writing session.test.ts", since: .init(timeIntervalSinceNow: -39)),
                    Subagent(id: "3", type: "general-purpose", title: "Review the fix", status: .done, activity: "Finished",
                             since: .init(timeIntervalSinceNow: -50), finished: Date())]),
                  a("Login screen", "mobile-app", .working, 67), a("Update the docs", "api-server", .done, 190),
                  a("Data migration", "shop-web", .failed, 520), a("Logo variations", "brand", .idle, 11520)]
        for x in agents { dress(x, among: agents) }
    }
}

// MARK: - Characters

let critterLoop = 3.6         // seconds

/// The character's parts on a 16x16 grid.
func critterPixels(_ kind: Kind, _ status: Status, skin: Color, t: Double, extras: Bool = true) -> [(CGRect, Color)] {
    var out: [(CGRect, Color)] = []
    let failed = status == .failed
    let w = 2 * Double.pi / critterLoop
    let dark = Color(hex: 0x2A1A1F)
    var dy = 2.0
    switch status {
    case .waiting:                           // two hops, then a short break
        let k = t.truncatingRemainder(dividingBy: 1.8)
        if k < 1.0 { dy -= 2.2 * abs(sin(k * 2 * .pi)) }
    case .working: dy += sin(t * 5 * w) * 0.2
    case .done: dy += sin(t * w) * 0.3
    case .idle: dy += sin(t * w) * 0.25
    case .failed: break
    }
    func add(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color) {
        // Failed: flipped on its back
        out.append((CGRect(x: x, y: failed ? 16 - y - h : y + dy, width: w, height: h), color))
    }
    // Ears and top
    let inner = Color.white.opacity(0.45)
    switch kind {
    case .classic: break
    case .cat:
        for x in [4.0, 9.6] { add(x, 3, 2.4, 1.1, skin) }
        add(4, 2, 1.2, 1.1, skin); add(10.8, 2, 1.2, 1.1, skin)
    case .bunny:
        for x in [4.9, 9.2] { add(x, 0.6, 1.9, 3.5, skin); add(x + 0.6, 1.4, 0.7, 2.2, inner) }
    case .bear:
        for x in [3.4, 10.2] { add(x, 2.7, 2.4, 2, skin); add(x + 0.7, 3.3, 1, 0.8, inner) }
    case .robot:
        add(7.6, 2.2, 0.8, 1.9, skin)
        add(7.1, 1.0, 1.8, 1.4, Color(hex: sin(t * 2 * w) > 0 ? 0xFFD54A : 0xFFF1B8))
    case .ghost: add(5, 3, 6, 1.1, skin)
    }
    // Legs
    if kind == .ghost {
        for (i, x) in [4.0, 6.9, 9.8].enumerated() {
            add(x, 9.9, 2.2, 1.5 + (sin(t * 2 * w + Double(i) * 2) + 1) * 0.35, skin)
        }
    } else {
        for (i, x) in [4.0, 6, 9, 11].enumerated() {
            let kick = failed ? (sin(t * 3 * w + Double(i) * 1.7) + 1) * 0.5 : 0
            add(x, 9.9, 1, 2.1 - kick, skin)
        }
    }
    add(4, 4, 8, 6, skin)                    // body
    // Arms
    let tap = status == .working ? (sin(t * 8 * w) > 0 ? 0.6 : 0) : 0
    let wave = status == .waiting ? (sin(t * 6 * w) > 0 ? 0.7 : 0) : 0
    add(2, 6 + tap, 2.1, 2, skin)
    if status == .waiting {
        add(11.9, 5.5, 1.6, 1.5, skin)
        add(12.5, 3.4 - wave, 1.5, 2.3 + wave, skin)
    } else {
        add(11.9, 6 + (status == .working ? 0.6 - tap : 0), 2.1, 2, skin)
    }
    // Face
    if kind == .robot { add(4.7, 4.8, 6.6, 3.2, .white.opacity(0.4)) }
    if kind == .bear { add(6.8, 7.2, 2.4, 1.7, .white.opacity(0.45)); add(7.5, 7.2, 1, 0.7, dark) }
    if kind == .cat || kind == .bunny { add(7.6, 7.4, 0.8, 0.7, Color(hex: 0xFFC2CC)) }
    let s = 0.8
    for cx in [5.9, 10.1] {
        switch status {
        case .done:
            for (ox, oy) in [(-s, s), (0, 0), (s, s)] { add(cx + ox - s / 2, 5.4 + oy, s, s, dark) }
            add(cx < 8 ? 4.3 : 10.5, 7.7, 1.2, 0.8, Color(hex: 0xFFB3BE))
        case .failed:
            for (ox, oy) in [(-s, -s), (s, -s), (0, 0), (-s, s), (s, s)] {
                add(cx + ox - s / 2, 6.0 + oy, s, s, dark)
            }
        case .idle: add(cx - 0.9, 6.6, 1.8, 0.6, dark)
        default:
            let blink = (t + 1.5).truncatingRemainder(dividingBy: critterLoop) < 0.14
            let look = status == .working ? sin(t * w) * 0.4 : 0
            add(cx - 0.5 + look, blink ? 6.4 : 5.4, 1, blink ? 0.5 : 2, dark)
        }
    }
    guard extras else { return out }
    switch status {
    case .working:                           // laptop
        add(4.4, 9.0, 7.2, 3.2, Color(hex: 0x4A4F6A))
        add(7.4, 10.1, 1.2, 1, Color(hex: 0xBFD8FF))
        add(3.2, 12.2, 9.6, 0.8, Color(hex: 0x8C93AD))
    case .waiting:                           // exclamation mark
        let red = Color(hex: 0xE0203F)
        out.append((.init(x: 1, y: 1.4, width: 1.5, height: 3.2), red))
        out.append((.init(x: 1, y: 5.2, width: 1.5, height: 1.4), red))
    case .done:                              // check mark
        for (x, y) in [(11.8, 2.4), (12.7, 3.3), (13.6, 2.4), (14.5, 1.5)] {
            out.append((.init(x: x, y: y, width: 1, height: 1), Color(hex: 0x167A45)))
        }
    case .idle:                              // zzz
        let up = t.truncatingRemainder(dividingBy: critterLoop / 2) / (critterLoop / 2) * 1.2
        for (x, y, w) in [(12.6, 2.6, 2.8), (13.9, 3.4, 0.9), (13.1, 4.1, 0.9), (12.6, 4.8, 2.8)] {
            out.append((.init(x: x, y: y - up, width: w, height: 0.8), Color(hex: 0x5C4D6B)))
        }
    case .failed: break
    }
    return out
}

struct CritterLook: Hashable {
    let kind: Kind, status: Status, skin: Color, width: CGFloat, sticker: Bool, extras: Bool

    func draw(_ ctx: CGContext, _ t: Double) {
        let c = width / 16
        let parts = critterPixels(kind, status, skin: skin, t: t, extras: extras)
        func fill(_ grow: CGFloat, _ color: Color?) {
            for (r, own) in parts {
                let x = r.insetBy(dx: -grow, dy: -grow)
                ctx.setFillColor(NSColor(color ?? own).cgColor)
                let box = CGRect(x: x.minX * c, y: x.minY * c, width: x.width * c, height: x.height * c)
                if grow > 0 {
                    ctx.addPath(CGPath(roundedRect: box, cornerWidth: c * 0.5, cornerHeight: c * 0.5, transform: nil))
                    ctx.fillPath()
                } else { ctx.fill(box) }
            }
        }
        if sticker { fill(1.05, Color(hex: 0x8A8090)); fill(0.75, .white) }
        fill(0, nil)
    }

    private static var cache: [CritterLook: [CGImage]] = [:]
    /// Every frame of one loop, drawn once; the graphics layer plays it from then on.
    var frames: [CGImage] {
        if let f = Self.cache[self] { return f }
        let px = Int(width * 2), n = Int(critterLoop * 12)
        let made: [CGImage] = (0..<n).compactMap { i in
            guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.translateBy(x: 0, y: CGFloat(px)); ctx.scaleBy(x: 2, y: -2)
            draw(ctx, Double(i) / 12)
            return ctx.makeImage()
        }
        if Self.cache.count > 60 { Self.cache.removeAll() }
        Self.cache[self] = made
        return made
    }
}

/// A layer-animated view that leaves clicks to SwiftUI.
class LoopView: NSView {
    var animation: CAAnimation? { didSet { restart() } }
    private var watch: NSObjectProtocol?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func restart() {
        layer?.removeAnimation(forKey: "loop")
        if let a = animation { layer?.add(a, forKey: "loop") }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let w = watch { NotificationCenter.default.removeObserver(w); watch = nil }
        guard let window else { return }
        restart()
        // Restart the animation if it was dropped while the panel was hidden.
        watch = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                       object: window, queue: .main) { [weak self] _ in
            if self?.layer?.animation(forKey: "loop") == nil { self?.restart() }
        }
    }
    deinit { if let w = watch { NotificationCenter.default.removeObserver(w) } }
}

struct CritterLayer: NSViewRepresentable {
    let look: CritterLook, phase: Double, still: Bool
    final class View: LoopView { var look: CritterLook?; var still = false }
    func makeNSView(context: Context) -> View { View(frame: .zero) }
    func updateNSView(_ v: View, context: Context) {
        guard v.look != look || v.still != still else { return }
        v.look = look; v.still = still
        let frames = look.frames
        v.layer?.contentsGravity = .resizeAspect
        v.layer?.contentsScale = 2
        v.layer?.contents = frames.first
        guard !still else { v.animation = nil; return }
        let a = CAKeyframeAnimation(keyPath: "contents")
        a.values = frames
        a.calculationMode = .discrete
        a.duration = critterLoop
        a.timeOffset = phase.truncatingRemainder(dividingBy: critterLoop)
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        v.animation = a
    }
}

struct Critter: View {
    /// When capturing previews, draw directly instead of using a layer.
    static var plain = false
    static var plainTime = 0.3
    private let clock = Critter.plainTime   // a change redraws the view
    init(kind: Kind, status: Status, skin: Color, width: CGFloat = 44, phase: Double = 0, sticker: Bool = false, extras: Bool = true) {
        self.kind = kind; self.status = status; self.skin = skin; self.width = width
        self.phase = phase; self.sticker = sticker; self.extras = extras
    }
    let kind: Kind
    let status: Status
    let skin: Color
    var width: CGFloat = 44
    var phase: Double = 0
    var sticker = false      // white outline so it stands out on any wallpaper
    var extras = true
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let look = CritterLook(kind: kind, status: status, skin: skin, width: width, sticker: sticker, extras: extras)
        Group {
            if Self.plain { Canvas { c, _ in c.withCGContext { look.draw($0, clock + phase) } } }
            else { CritterLayer(look: look, phase: phase, still: reduceMotion) }
        }
        .frame(width: width, height: width)
        .accessibilityHidden(true)
    }
}

/// The pulsing ring around a tile that needs you.
struct PulseRing: NSViewRepresentable {
    let color: Color, still: Bool
    var radius: CGFloat = 24
    func makeNSView(context: Context) -> LoopView { LoopView(frame: .zero) }
    func updateNSView(_ v: LoopView, context: Context) {
        v.layer?.borderColor = NSColor(color).cgColor
        v.layer?.borderWidth = 2.5
        v.layer?.cornerRadius = radius
        v.layer?.cornerCurve = .continuous
        if still { v.animation = nil; return }
        guard v.animation == nil else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0.4
        a.duration = 0.8; a.autoreverses = true
        a.timingFunction = .init(name: .easeInEaseOut)
        a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        v.animation = a
    }
}

// MARK: - Tiles

func rounded(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .rounded) }

struct KeyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: configuration.isPressed)
    }
}

func elapsed(_ since: Date, now: Date) -> String {
    let s = max(0, Int(now.timeIntervalSince(since)))
    if s >= 86400 { return "\(s / 86400) d" }
    return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60)
                    : String(format: "%d h", s / 3600)
}

/// Subagents hanging on strings from the agent that manages them.
struct HangingTeam: View {
    let agent: Agent
    @ObservedObject var store: Store
    var size: CGFloat = 21
    var sticker = false
    static func height(_ size: CGFloat) -> CGFloat { size * 1.1 + 21 }

    var shown: [Subagent] { Array(agent.subagents.prefix(agent.subagents.count > 4 ? 3 : 4)) }
    var places: Int { max(1, shown.count + (agent.subagents.count > 4 ? 1 : 0)) }
    var step: CGFloat { size * 1.08 }
    /// Neighbours hang at different lengths, like in the icon.
    func drop(_ i: Int) -> CGFloat { i % 2 == 0 ? 9 : 15 }

    var body: some View {
        let width = CGFloat(places) * step, tint = store.tint(agent)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                var strings = Path(), bar = Path()
                for i in shown.indices {
                    let x = (CGFloat(i) + 0.5) * step
                    for d in [-0.17, 0.17] {
                        strings.move(to: .init(x: x + d * size * 0.7, y: 3)); strings.addLine(to: .init(x: x + d * size, y: drop(i) + size * 0.3))
                    }
                }
                bar.move(to: .init(x: 3, y: 3)); bar.addLine(to: .init(x: width - 3, y: 3))
                let round = StrokeStyle(lineWidth: 3.5, lineCap: .round)
                if sticker {
                    ctx.stroke(strings, with: .color(.white), lineWidth: 3)
                    ctx.stroke(bar, with: .color(.white), style: .init(lineWidth: 6, lineCap: .round))
                }
                ctx.stroke(strings, with: .color(Color.ink.opacity(0.6)), lineWidth: 1)
                ctx.stroke(bar, with: .color(Color.ink), style: round)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, sub in
                Critter(kind: store.kind(agent), status: sub.status, skin: tint.skin, width: size,
                        phase: Double(i) * 0.7, sticker: sticker, extras: sub.status == .waiting)
                    .scaleEffect(store.hoveredSub == sub.id ? 1.25 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { store.showSub(sub.id) }
                    .onHover { store.hoverSub(sub.id, $0) }
                    .help("\(sub.name): \(sub.activity)")
                    .position(x: (CGFloat(i) + 0.5) * step, y: drop(i) + size * 0.55)
                    .transition(.scale(scale: 0.2, anchor: .top).combined(with: .opacity))
            }
            if agent.subagents.count > 4 {
                Text("+\(agent.subagents.count - 3)").font(rounded(11, .bold)).foregroundStyle(Color.ink)
                    .padding(.horizontal, sticker ? 4 : 0).background(Capsule().fill(.white.opacity(sticker ? 1 : 0)))
                    .fixedSize().position(x: 3.5 * step, y: 20)
            }
        }
        .frame(width: width, height: Self.height(size))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Managing " + agent.subagents.map { "\($0.name): \($0.status.label)" }.joined(separator: ", "))
    }
}

let tile = CGSize(width: 114, height: 128)
let gap: CGFloat = 10

struct TileFace: View {
    let agent: Agent
    @ObservedObject var store: Store
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let s = agent.status, tint = store.tint(agent)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Critter(kind: store.kind(agent), status: s, skin: tint.skin, width: 50, phase: store.phase(agent))
                    .padding(.leading, -5)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 5) {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        Text(elapsed(agent.since, now: t.date))
                            .font(rounded(11, .bold)).monospacedDigit().fixedSize()
                            .foregroundStyle(s.badgeInk)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(s.badge))
                    }
                }
                .padding(.trailing, -3)
            }
            Spacer(minLength: 0)
            Text(agent.name)
                .font(rounded(13, .bold)).foregroundStyle(Color.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(agent.project)
                .font(rounded(11)).foregroundStyle(Color.ink.opacity(0.75))
                .lineLimit(1).padding(.top, 1)
        }
        .padding(11)
        .frame(width: tile.width, height: tile.height)
        .background(shape.fill(tint.tile))
        .overlay {
            // Needs you: a pulsing ring outside the tile
            if s.needsYou {
                if Critter.plain {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(s.badge, lineWidth: 2.5).padding(-4)
                } else {
                    PulseRing(color: s.badge, still: reduceMotion).padding(-4).allowsHitTesting(false)
                }
            } else if store.hovered == agent.id {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.7), lineWidth: 1.5).padding(-4)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(agent.name), \(agent.project), \(s.label)")
    }
}

/// Removes a card from the panel. The session itself stays open.
struct CloseButton: View {
    let id: String
    @ObservedObject var store: Store
    var size: CGFloat = 22
    var body: some View {
        Button { store.dismissAgent(id) } label: {
            Image(systemName: "xmark").font(.system(size: size * 0.42, weight: .black)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.ink))
                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(KeyPress())
        .onHover { if $0 { store.hoveredClose = id } else if store.hoveredClose == id { store.hoveredClose = nil } }
        .help("Hide until it works again")
        .accessibilityLabel("Hide until it works again")
    }
}

/// Shows how many subagents an agent has; unfolds and folds their cards.
struct TeamButton: View {
    let agent: Agent
    @ObservedObject var store: Store
    @State private var over = false
    static let size = CGSize(width: 54, height: 24)
    /// From the middle of the tile: right below the time badge.
    static let offset = CGSize(width: tile.width / 2 - 8 - size.width / 2, height: -tile.height / 2 + 34 + size.height / 2)

    var body: some View {
        let open = store.unfolded.contains(agent.id), n = agent.subagents.count
        let asks = agent.subagents.contains { $0.status == .waiting }
        Button { if open { store.unfolded.remove(agent.id) } else { store.unfolded.insert(agent.id) } } label: {
            HStack(spacing: 3) {
                Critter(kind: store.kind(agent), status: asks ? .waiting : agent.subagents.contains { $0.status == .working } ? .working : .done,
                        skin: store.tint(agent).skin, width: 18, extras: false)
                Text("\(n)").font(rounded(12, .bold)).monospacedDigit()
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .black))
            }
            .foregroundStyle(Color.ink)
            .frame(width: Self.size.width, height: Self.size.height)
            .background(Capsule().fill(asks ? Status.waiting.badge : .white.opacity(over ? 1 : 0.7)))
            .contentShape(Capsule())
        }
        .buttonStyle(KeyPress())
        .onHover { over = $0 }
        .help(open ? "Hide subagents" : "Show \(n) \(n == 1 ? "subagent" : "subagents")")
        .accessibilityLabel("\(n) \(n == 1 ? "subagent" : "subagents") of \(agent.name), \(open ? "shown" : "hidden")")
    }
}

/// A subagent under its manager: smaller, same color and character.
struct SubagentCard: View {
    let sub: Subagent, manager: Agent
    @ObservedObject var store: Store
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let tint = store.tint(manager), shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 3) {
            Critter(kind: store.kind(manager), status: sub.status, skin: tint.skin, width: 32, phase: Double(sub.id.count % 7) * 0.4)
            Text(sub.name).font(rounded(11, .bold)).foregroundStyle(Color.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.leading, 5).padding(.trailing, 6)
        .frame(width: TileGrid.card.width, height: TileGrid.card.height)
        .background(shape.fill(tint.tile))
        .overlay {
            if sub.status == .waiting {
                if Critter.plain { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(sub.status.badge, lineWidth: 2.5).padding(-4) }
                else { PulseRing(color: sub.status.badge, still: reduceMotion, radius: 17).padding(-4).allowsHitTesting(false) }
            } else if store.hoveredSub == sub.id {
                RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5).padding(-4)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(sub.name), subagent of \(manager.name), \(sub.status.label)")
    }
}

/// Everything known about one subagent.
struct SubagentDetail: View {
    let sub: Subagent, manager: Agent
    @ObservedObject var store: Store

    func section(_ title: String, _ text: String, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(rounded(12, .bold)).foregroundStyle(.white)
            Text(text).font(rounded(12)).foregroundStyle(.white.opacity(0.8))
                .lineLimit(lines).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        let tint = store.tint(manager), s = sub.status
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Critter(kind: store.kind(manager), status: s, skin: tint.skin, width: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(sub.name).font(rounded(15, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if !sub.type.isEmpty { Text(sub.type).font(rounded(11)).opacity(0.75) }
                }
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    Text("\(s.label) \(elapsed(sub.since, now: sub.finished ?? t.date))")
                        .font(rounded(11, .bold)).monospacedDigit().fixedSize().foregroundStyle(s.badgeInk)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(s.badge))
                }
            }
            .foregroundStyle(Color.ink).padding(12)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(tint.tile))

            HStack(spacing: 8) {
                Critter(kind: store.kind(manager), status: manager.status, skin: tint.skin, width: 30, extras: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Managed by").font(rounded(11)).foregroundStyle(.white.opacity(0.75))
                    Text(manager.name).font(rounded(12, .bold)).foregroundStyle(.white).lineLimit(1)
                }
                Spacer()
                Button { store.open(manager) } label: {
                    Text("Open its window").font(rounded(12, .bold)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 12).frame(height: 26).background(Capsule().fill(.white)).contentShape(Capsule())
                }
                .buttonStyle(KeyPress())
            }

            if s == .done { section("Result", sub.result.isEmpty ? "Finished without a message" : sub.result, lines: 10) }
            else { section("Right now", sub.activity, lines: 3) }
            if !sub.steps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Latest steps").font(rounded(12, .bold)).foregroundStyle(.white)
                    ForEach(Array(sub.steps.enumerated()), id: \.offset) { _, step in
                        HStack(spacing: 8) {
                            Text(elapsed(sub.since, now: step.at)).monospacedDigit().foregroundStyle(.white.opacity(0.65)).frame(width: 34, alignment: .leading)
                            Text(step.text).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                        .font(rounded(12))
                    }
                }
            }
            if !sub.prompt.isEmpty { section("Task", sub.prompt, lines: 6) }
        }
        .padding(.horizontal, 2).padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A button normally; in edit mode it wiggles, drags to a new place, and a click opens customization.
struct TileGrid: View {
    @ObservedObject var store: Store
    @State private var drag: (id: String, start: CGPoint, now: CGPoint)?
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    struct Card: Identifiable { let id: String, sub: Subagent?, more: Int, center: CGPoint, above: CGFloat }   // above: where its strings start
    struct Team: Identifiable { let id: String, manager: Agent, from: CGPoint, bar: CGFloat, cards: [Card] }

    static let card = CGSize(width: tile.width, height: 50)
    func column(_ c: Int) -> CGFloat { CGFloat(c) * (tile.width + gap) + tile.width / 2 }

    /// Tiles in rows of three; under each row, the teams of the agents in it hang as smaller cards.
    var layout: (slots: [CGPoint], teams: [Team], height: CGFloat) {
        var slots: [CGPoint] = [], teams: [Team] = [], y: CGFloat = 0
        for r in stride(from: 0, to: store.agents.count, by: 3) {
            let row = Array(store.agents.dropFirst(r).prefix(3)), bottom = y + tile.height
            for c in row.indices { slots.append(.init(x: column(c), y: y + tile.height / 2)) }
            y = bottom
            // Sorting tiles stays simple: teams step aside while you edit.
            let managers = row.enumerated().filter { !store.editing && !$0.element.subagents.isEmpty && store.unfolded.contains($0.element.id) }
            // One team in the row spreads out sideways. Several each hang in their manager's column, so strings never cross.
            let wide = managers.count == 1, limit = wide ? 6 : 4, line = Self.card.height + 10
            let bar = bottom + 13, top = bar + 12
            for (c, a) in managers {
                let all = a.subagents, count = min(all.count, limit), shown = all.count > limit ? Array(all.prefix(limit - 1)) : all
                let first = count >= 3 ? 0 : min(max(c - (count - 1) / 2, 0), 3 - count)
                var cards: [Card] = []
                for i in 0..<count {
                    let sub = shown.indices.contains(i) ? shown[i] : nil, level = wide ? i / 3 : i
                    let center = CGPoint(x: column(wide ? (count < 3 ? first + i : i % 3) : c),
                                         y: top + CGFloat(level) * line + Self.card.height / 2 + (wide && i % 2 == 1 ? 4 : 0))
                    cards.append(Card(id: sub?.id ?? a.id + "+", sub: sub, more: all.count - shown.count, center: center,
                                      above: level == 0 ? bar : cards[wide ? i - 3 : i - 1].center.y))
                    y = max(y, center.y + Self.card.height / 2 + 4)
                }
                teams.append(Team(id: a.id, manager: a, from: .init(x: column(c), y: bottom - 6), bar: bar, cards: cards))
            }
            y += gap
        }
        return (slots, teams, max(tile.height, y - gap))
    }
    func slot(_ i: Int) -> CGPoint { layout.slots[i] }

    /// The control bar and strings between a manager and its cards.
    func strings(_ teams: [Team]) -> some View {
        Canvas { ctx, _ in
            for t in teams {
                let color = store.tint(t.manager).skin, xs = t.cards.filter { $0.above == t.bar }.map(\.center.x)
                var bar = Path(), lines = Path()
                bar.move(to: t.from); bar.addLine(to: .init(x: t.from.x, y: t.bar))
                bar.move(to: .init(x: min(xs.min()!, t.from.x) - 18, y: t.bar)); bar.addLine(to: .init(x: max(xs.max()!, t.from.x) + 18, y: t.bar))
                for card in t.cards {
                    for d in [-14.0, 14] {
                        lines.move(to: .init(x: card.center.x + d * (card.above == t.bar ? 0.75 : 1), y: card.above))
                        lines.addLine(to: .init(x: card.center.x + d, y: card.center.y))
                    }
                }
                ctx.stroke(lines, with: .color(.white.opacity(0.55)), lineWidth: 1.5)
                ctx.stroke(bar, with: .color(color), style: .init(lineWidth: 5, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }

    var body: some View {
        let layout = layout
        ZStack(alignment: .topLeading) {
            strings(layout.teams)
            ForEach(layout.teams) { t in
                ForEach(t.cards) { c in
                    if let sub = c.sub {
                        Button { store.showSub(sub.id) } label: { SubagentCard(sub: sub, manager: t.manager, store: store) }
                            .buttonStyle(KeyPress())
                            .onHover { store.hoverSub(sub.id, $0) }
                            .position(c.center)
                    } else {
                        Text("+\(c.more) more").font(rounded(12, .bold)).foregroundStyle(Color.ink)
                            .frame(width: Self.card.width, height: Self.card.height)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(store.tint(t.manager).tile))
                            .position(c.center)
                    }
                }
            }
            ForEach(Array(store.agents.enumerated()), id: \.element.id) { i, a in
                let held = drag?.id == a.id
                cell(a, i)
                    .scaleEffect(held ? 1.07 : 1)
                    .shadow(color: .black.opacity(held ? 0.4 : 0), radius: 8, y: 5)
                    .position(held ? drag!.now : layout.slots[i])
                    .zIndex(held ? 1 : 0)
                if !store.editing && store.canDismiss(a) && (store.hovered == a.id || store.hoveredClose == a.id) {
                    CloseButton(id: a.id, store: store)
                        .position(x: layout.slots[i].x - tile.width / 2 + 7, y: layout.slots[i].y - tile.height / 2 + 7)
                        .zIndex(3)
                }
                if !store.editing && !a.subagents.isEmpty {
                    TeamButton(agent: a, store: store)
                        .position(x: layout.slots[i].x + TeamButton.offset.width, y: layout.slots[i].y + TeamButton.offset.height)
                        .zIndex(2)
                }
            }
        }
        .frame(width: 3 * tile.width + 2 * gap, height: layout.height)
        .coordinateSpace(name: "grid")
    }

    @ViewBuilder func cell(_ a: Agent, _ i: Int) -> some View {
        if store.editing {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { t in
                TileFace(agent: a, store: store)
                    .rotationEffect(.degrees(reduceMotion ? 0 :
                        sin(t.date.timeIntervalSinceReferenceDate * 13 + store.phase(a) * 9) * 1.1))
            }
            .onTapGesture { store.selected = a.id }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("grid"))
                .onChanged { g in
                    let start = drag?.id == a.id ? drag!.start : slot(i)
                    let now = CGPoint(x: start.x + g.translation.width, y: start.y + g.translation.height)
                    drag = (a.id, start, now)
                    let near = store.agents.indices.min {
                        hypot(slot($0).x - now.x, slot($0).y - now.y) < hypot(slot($1).x - now.x, slot($1).y - now.y)
                    }
                    if let near { withAnimation(.spring(duration: 0.3)) { store.move(a.id, to: near) } }
                }
                .onEnded { _ in withAnimation(.spring(duration: 0.3)) { drag = nil } })
            .accessibilityAddTraits(.isButton)
        } else {
            Button { store.activate(a.id) } label: { TileFace(agent: a, store: store) }
                .buttonStyle(KeyPress())
                .onHover { store.hover(a.id, $0) }
                .contextMenu {
                    if store.canDismiss(a) { Button("Hide until it works again") { store.dismissAgent(a.id) } }
                    Button("Change color and character") { store.customize(a.id) }
                    Button("Rearrange tiles") { store.customize(nil) }
                }
        }
    }
}

// MARK: - Customizing

struct Customizer: View {
    let agent: Agent
    @ObservedObject var store: Store

    func title(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(a).font(rounded(13, .bold)).foregroundStyle(.white)
            Text(b).font(rounded(11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
    }

    var body: some View {
        let tint = store.tint(agent), kind = store.kind(agent)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                TileFace(agent: agent, store: store).padding(4)
                VStack(alignment: .leading, spacing: 12) {
                    title("Project color", "All \(agent.project) agents")
                    LazyVGrid(columns: Array(repeating: .init(.fixed(34), spacing: 10), count: 4), alignment: .leading, spacing: 10) {
                        ForEach(Tint.allCases, id: \.self) { t in
                            Button { store.setTint(t, agent) } label: {
                                Circle().fill(t.skin).frame(width: 26, height: 26).padding(4)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: t == tint ? 2.5 : 0))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(KeyPress()).help(t.name).accessibilityLabel(t.name)
                            .accessibilityAddTraits(t == tint ? .isSelected : [])
                        }
                    }
                }
                .padding(.top, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                title("Character", "Only this agent")
                HStack(spacing: 6) {
                    ForEach(Kind.allCases, id: \.self) { k in
                        let on = k == kind
                        Button { store.setKind(k, agent) } label: {
                            VStack(spacing: 3) {
                                Critter(kind: k, status: .done, skin: tint.skin, width: 40, extras: false)
                                Text(k.name).font(rounded(10, .semibold)).foregroundStyle(on ? Color.ink : .white)
                            }
                            .padding(.vertical, 6).frame(width: 55)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(on ? tint.tile : .white.opacity(0.1)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(KeyPress()).accessibilityLabel(k.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Panel

struct ToolButton: View {
    let symbol: String, title: String
    var solid = false
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(over || solid ? 1 : 0.7))
                .frame(width: 24, height: 24)
                .background(Circle().fill(solid ? Color.plum : .white.opacity(over ? 0.16 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(title).accessibilityLabel(title)
    }
}

struct PanelView: View {
    @ObservedObject var store: Store
    var hide: () -> Void
    var measured: (CGSize) -> Void = { _ in }
    @State private var overStrip = false

    var summary: String {
        let n = store.agents.filter { $0.status.needsYou }.count
        let w = store.agents.filter { $0.status == .working }.count
        if n > 0 { return "\(n) \(n == 1 ? "agent needs" : "agents need") you" }
        if store.agents.isEmpty { return store.hidden.isEmpty ? "No open sessions" : "\(store.hidden.count) hidden" }
        return w > 0 ? "\(w) \(w == 1 ? "agent" : "agents") working" : "No agents working"
    }

    var body: some View {
        Group { if store.compact { strip } else { deck } }
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { measured($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .environment(\.colorScheme, .dark)
    }

    var header: some View {
        HStack(spacing: 4) {
            let detail = !store.editing && store.opened != nil
            if store.selected != nil || detail {
                ToolButton(symbol: "chevron.left", title: "Back") { store.selected = nil; store.openSub = nil }.padding(.leading, -6)
            }
            Text(store.editing ? "Customize" : detail ? "Subagent" : summary).font(rounded(14, .bold)).foregroundStyle(.white)
            Spacer()
            if store.editing {
                Button { store.selected = nil; store.editing = false } label: {
                    Text("Done").font(rounded(12, .bold)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 12).frame(height: 24)
                        .background(Capsule().fill(.white)).contentShape(Capsule())
                }
                .buttonStyle(KeyPress())
            } else {
                ToolButton(symbol: "paintbrush.fill", title: "Customize") { store.customize(nil) }
                ToolButton(symbol: "arrow.down.right.and.arrow.up.left", title: "Shrink") { store.setCompact(true) }
                ToolButton(symbol: "xmark", title: "Hide") { hide() }
            }
        }
        .frame(height: 24).padding(.leading, 6)
    }

    var deck: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if store.editing, let a = store.agents.first(where: { $0.id == store.selected }) {
                Customizer(agent: a, store: store)
            } else if !store.editing, let (sub, manager) = store.opened {
                SubagentDetail(sub: sub, manager: manager, store: store)
            } else {
                if store.agents.isEmpty {
                    VStack(spacing: 8) {
                        Critter(kind: .classic, status: .idle, skin: Tint.orange.skin, width: 60, sticker: true)
                        Text(store.hidden.isEmpty ? "Start a Claude Code session and it shows up here" : "Hidden agents come back when they work again")
                            .font(rounded(12, .semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity, minHeight: tile.height)
                } else {
                    TileGrid(store: store)
                }
                HStack(spacing: 6) {
                    if store.editing {
                        Text("Drag to rearrange, click to change color and character")
                            .foregroundStyle(.white.opacity(0.8))
                    } else if let (sub, manager) = store.focusSub {
                        Text(sub.name).fontWeight(.bold).foregroundStyle(.white).layoutPriority(1)
                        Text("\(sub.activity) · for \(manager.name)").foregroundStyle(.white.opacity(0.75))
                    } else if let a = store.focus {
                        Text(a.name).fontWeight(.bold).foregroundStyle(.white).layoutPriority(1)
                        Text(a.detail).foregroundStyle(.white.opacity(0.75))
                    } else {
                        Text("Nothing needs you right now").foregroundStyle(.white.opacity(0.75))
                    }
                }
                .font(rounded(11)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
                .padding(.horizontal, 6)
            }
        }
        .padding(14).frame(width: 3 * tile.width + 2 * gap + 28)
        .background(Color.plum)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    /// Compact view: no background, only the characters. Name and expand button appear on hover.
    var strip: some View {
            HStack(alignment: .top, spacing: 4) {
                if store.agents.isEmpty {
                    Critter(kind: .classic, status: .idle, skin: Tint.orange.skin, width: 46, sticker: true)
                }
                ForEach(store.agents) { a in
                  VStack(spacing: -3) {
                    Critter(kind: store.kind(a), status: a.status, skin: store.tint(a).skin,
                            width: 46, phase: store.phase(a), sticker: true)
                        .scaleEffect(store.hovered == a.id ? 1.12 : 1, anchor: .bottom)
                        .animation(.spring(duration: 0.25, bounce: 0.5), value: store.hovered)
                        .contentShape(Rectangle())
                        .onTapGesture { store.activate(a.id) }
                        .overlay(alignment: .topLeading) {
                            if store.canDismiss(a) && store.hovered == a.id { CloseButton(id: a.id, store: store, size: 17) }
                        }
                        .onHover { store.hover(a.id, $0) }
                        .accessibilityElement()
                        .accessibilityLabel("\(a.name), \(a.project), \(a.status.label)")
                        .accessibilityAddTraits(.isButton)
                    if !a.subagents.isEmpty { HangingTeam(agent: a, store: store, size: 20, sticker: true) }
                  }
                }
                ToolButton(symbol: "arrow.up.left.and.arrow.down.right", title: "Expand", solid: true) {
                    store.setCompact(false)
                }
                .opacity(overStrip ? 1 : 0)
            }
            .contentShape(Rectangle())
            .onHover { overStrip = $0 }
            .frame(minWidth: 330, alignment: .trailing)
            .padding(.bottom, 23)
            .overlay(alignment: .bottomTrailing) {
                let label = store.focusSub.map { "\($0.sub.name) · for \($0.manager.name): \($0.sub.activity)" }
                    ?? store.agents.first { $0.id == store.hovered }.map { "\($0.name) · \($0.project): \($0.status.label)" }
                if let label {
                    Text(label)
                        .font(rounded(11, .semibold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(Color.plum))
                        .allowsHitTesting(false)
                }
            }
            .padding(8)
        .contextMenu {
            Button("Expand") { store.setCompact(false) }
            Button("Customize") { store.customize(nil) }
            Button("Hide") { hide() }
        }
    }
}

// MARK: - Claude connection

/// Local socket the hooks report to. Only this user can reach it and nothing is written to disk.
final class EventSocket {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Deckless")
    }
    private let fd: Int32

    init?(path: String, handler: @escaping ([String: Any]) -> Void) {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes.map { UInt8(bitPattern: $0) }) }
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        unlink(path)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0, chmod(path, 0o600) == 0, listen(fd, 64) == 0 else { close(fd); return nil }
        let server = fd
        Thread.detachNewThread {
            while true {
                let c = accept(server, nil, nil)
                if c < 0 { if errno == EINTR { continue }; return }
                var limit = timeval(tv_sec: 1, tv_usec: 0)
                setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
                var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
                while data.count < 32 << 20 {
                    let n = read(c, &buf, buf.count)
                    if n <= 0 { break }
                    data.append(contentsOf: buf[0..<n])
                }
                close(c)
                if let e = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    DispatchQueue.main.async { handler(e) }
                }
            }
        }
    }
}

/// Reads Claude's own session list at regular intervals.
final class Poller {
    let store: Store
    private let queue = DispatchQueue(label: "sessions")
    private var running = false, again = false, listed = false
    private var next = Date.distantPast
    private var timer: Timer?

    init(_ s: Store) { store = s }

    func start() {
        store.needsPoll = { [weak self] in
            // The session can reach the list a few hundred ms late, so look twice.
            for d in [0.3, 2.0] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { self?.poll() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, Date() >= self.next else { return }
            self.poll()
        }
        poll()
    }

    static var claude: String? {
        let home = NSHomeDirectory()
        // install.sh saves where it found claude, so npm, nvm and other setups work too.
        let saved = UserDefaults.standard.string(forKey: "claudePath") ?? ""
        return [saved, "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func poll() {
        if running { again = true; return }
        guard let path = Self.claude else { store.hooksOnly = true; return }
        running = true
        let started = Date()
        queue.async {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["agents", "--json"]
            p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            var list: [[String: Any]]?
            if (try? p.run()) != nil {
                let kill = DispatchWorkItem { p.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: kill)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                kill.cancel()
                if p.terminationStatus == 0 { list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] }
            }
            DispatchQueue.main.async {
                // If the command failed, keep what we have.
                if let list {
                    self.store.hooksOnly = false
                    self.listed = true
                    self.store.merge(list, polledAt: started)
                } else if !self.listed { self.store.hooksOnly = true }
                self.running = false
                self.next = Date().addingTimeInterval(self.store.agents.contains { $0.status == .waiting } ? 2 : 10)
                if self.again { self.again = false; self.poll() }
            }
        }
    }
}

/// The app a session runs in: walks up the process chain to the first regular app (Terminal, Claude, VS Code…).
func owner(_ pid: Int32?) -> NSRunningApplication? {
    var p = pid ?? 0
    for _ in 0..<15 where p > 1 {
        if let a = NSRunningApplication(processIdentifier: p), a.activationPolicy == .regular { return a }
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, p]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        p = info.kp_eproc.e_ppid
    }
    return nil
}

/// The terminal line a process is attached to, such as /dev/ttys002.
func ttyPath(_ pid: Int32) -> String? {
    var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_eproc.e_tdev != -1,
          let name = devname(info.kp_eproc.e_tdev, S_IFCHR) else { return nil }
    let s = String(cString: name)
    return s.hasPrefix("tty") ? "/dev/" + s : nil
}

let terminalScript = """
on run argv
  set wanted to item 1 of argv
  tell application "Terminal"
    repeat with w in windows
      try
        repeat with t in tabs of w
          if tty of t is wanted then
            if miniaturized of w then set miniaturized of w to false
            set selected of t to true
            set index of w to 1
            return "found"
          end if
        end repeat
      end try
    end repeat
  end tell
  return "missing"
end run
"""

/// Brings only the app's top window forward; its other windows stay where they are.
func frontOnly(_ app: NSRunningApplication, fallback: @escaping () -> Void) {
    NSApp.activate()
    NSApp.yieldActivation(to: app)
    app.activate(from: .current, options: [])
    // If macOS declines, open with all windows rather than not at all.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !app.isActive { fallback() } }
}

/// Brings a session forward: its exact window and tab in Terminal, the app itself elsewhere.
func reveal(_ pid: Int32?, denied: @escaping () -> Void = {}, done: @escaping (Bool) -> Void = { _ in }) {
    guard let app = owner(pid) else { return done(false) }
    func openApp() {
        if let url = app.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }
    guard app.bundleIdentifier == "com.apple.Terminal", let pid, let tty = ttyPath(pid) else { openApp(); return done(false) }
    DispatchQueue.global(qos: .userInitiated).async {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", terminalScript, tty]
        p.standardOutput = out; p.standardError = err
        guard (try? p.run()) != nil else { return DispatchQueue.main.async { openApp(); done(false) } }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let error = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        DispatchQueue.main.async {
            let found = text.contains("found")
            if found { frontOnly(app, fallback: openApp) } else { openApp() }
            if error.contains("-1743") { denied() }     // Automation permission not granted
            done(found)
        }
    }
}

// MARK: - Window

final class ClickThroughHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A panel you can drag from anywhere, tiles included. A move under 4 points counts as a click.
final class DragPanel: NSPanel {
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    /// A drag starting here belongs to the content (tile sorting), not the window.
    var moved: () -> Void = {}
    var contentDrag: (NSPoint) -> Bool = { _ in false }
    private var grab: (mouse: NSPoint, origin: NSPoint)?
    private var dragging = false

    override func sendEvent(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            grab = contentDrag(e.locationInWindow) ? nil : (mouse(), frame.origin)
            dragging = false
        case .leftMouseDragged:
            guard let g = grab else { break }
            let m = mouse(), dx = m.x - g.mouse.x, dy = m.y - g.mouse.y
            if !dragging && hypot(dx, dy) > 4 {
                dragging = true
                // Cancel the pressed button as if released outside, so a drag never counts as a click.
                for type in [NSEvent.EventType.leftMouseDragged, .leftMouseUp] {
                    if let c = NSEvent.mouseEvent(with: type, location: .init(x: -9999, y: -9999),
                                                  modifierFlags: [], timestamp: e.timestamp,
                                                  windowNumber: windowNumber, context: nil,
                                                  eventNumber: e.eventNumber, clickCount: 1, pressure: 0) {
                        super.sendEvent(c)
                    }
                }
            }
            if dragging { setFrameOrigin(.init(x: g.origin.x + dx, y: g.origin.y + dy)) }
            return
        case .leftMouseUp:
            grab = nil
            if dragging { dragging = false; moved(); return }
        default: break
        }
        super.sendEvent(e)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store!
    var panel: DragPanel!
    var host: NSView!
    var statusItem: NSStatusItem?
    var socket: EventSocket?
    var poller: Poller?
    var userHid = false          // you hid it: does not reopen by itself
    var testDefaults = ""
    var askedWhileEmpty = false  // opened from the menu while there were no sessions

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        // --reveal <pid>: tries on its own what clicking a character does.
        if let i = args.firstIndex(of: "--reveal"), args.count > i + 1 {
            reveal(Int32(args[i + 1]), done: { print($0 ? "opened the exact window" : "opened the app only")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) } })
            return
        }
        if args.contains("--login-off") {
            try? SMAppService.mainApp.unregister()
            print("start at login:", SMAppService.mainApp.status == .enabled)
            exit(0)
        }
        if args.contains("--login-on") {
            do { try SMAppService.mainApp.register() } catch { print("error:", error.localizedDescription) }
            print("start at login:", SMAppService.mainApp.status == .enabled)
            exit(0)
        }
        let testing = args.contains("--selftest") || args.contains("--snapshot") || args.contains("--film") || args.contains("--eventtest")
            || args.contains("--demo") || args.contains("--stresstest") || args.contains("--resizetest") || args.contains("--loadtest")
        // Tests use separate settings so they never touch yours.
        let testDomain = "local.deckless.test\(getpid())"
        Critter.plain = args.contains("--snapshot") || args.contains("--film")
        store = Store(testing ? UserDefaults(suiteName: testDomain)! : .standard)
        if testing && !args.contains("--eventtest") { store.compact = false; if args.contains("--demo") || args.contains("--teams") { store.loadTeams() } else { store.loadDemo() } }
        testDefaults = testDomain

        let host = ClickThroughHost(rootView: PanelView(
            store: store, hide: { [weak self] in self?.hide() },
            // Never touch the window during a layout pass; resize on the next turn.
            measured: { [weak self] s in DispatchQueue.main.async { self?.fit(s) } }))
        // Letting NSHostingView constrain the window size sent AppKit into an endless loop and a crash.
        host.sizingOptions = []
        self.host = host
        panel = DragPanel(contentRect: .init(x: 0, y: 0, width: 200, height: 80),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let root = NSView(frame: .init(x: 0, y: 0, width: 200, height: 80))
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        root.addSubview(host)
        panel.contentView = root
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.contentDrag = { [weak self] p in
            guard let self, self.store.editing, !self.store.compact, self.store.selected == nil else { return false }
            return p.y > 42 && p.y < self.panel.frame.height - 48
        }
        if let v = NSScreen.main?.visibleFrame {
            var corner = NSPoint(x: v.maxX - 20, y: v.maxY - 20)
            // Where you last left it, if that is still on a screen
            if !testing, let s = store.defaults.string(forKey: "position") {
                let p = NSPointFromString(s)
                if NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(.init(x: p.x - 40, y: p.y - 20)) }) { corner = p }
            }
            panel.setFrameTopLeftPoint(.init(x: corner.x - panel.frame.width, y: corner.y))
        }
        store.transition = { [weak self] change in self?.changeView(change) }
        panel.hasShadow = !store.compact
        panel.moved = { [weak self] in
            guard let self, !testing else { return }
            self.store.defaults.set(NSStringFromPoint(.init(x: self.panel.frame.maxX, y: self.panel.frame.maxY)), forKey: "position")
        }

        if args.contains("--selftest") {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in self.panel.orderFrontRegardless(); self.selfTest() }
        } else if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in MainActor.assumeIsolated { self.snapshots(args[i + 1]) } }
        } else if args.contains("--demo") {
            if let v = NSScreen.main?.visibleFrame { panel.setFrameTopLeftPoint(.init(x: v.midX - 200, y: v.maxY - 60)) }
            panel.orderFrontRegardless()
        } else if args.contains("--stresstest") {
            stressTest()
        } else if let i = args.firstIndex(of: "--film"), args.count > i + 1 {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in MainActor.assumeIsolated { self.film(args[i + 1]) } }
        } else if args.contains("--resizetest") {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in self.resizeTest() }
        } else if args.contains("--loadtest") {
            loadTest()
        } else if args.contains("--eventtest") {
            Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in self.eventTest() }
        } else {
            addStatusItem()
            connect()
        }
    }

    func connect() {
        let dir = EventSocket.folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        socket = EventSocket(path: dir.appendingPathComponent("events.sock").path) { [weak self] e in
            self?.store.apply(e)
            self?.trace("event \(e["hook_event_name"] ?? "?") \(e["tool_name"] ?? "") \((e["session_id"] as? String ?? "").prefix(8))")
        }
        store.open = { [weak self] a in reveal(a.pid, denied: { self?.explainPermission() }) }
        store.alert = { [weak self] a in self?.sound(a) }
        poller = Poller(store)
        poller?.start()
    }

    private var explained = false
    /// If Terminal access was denied, explain why once.
    func explainPermission() {
        guard !explained else { return }
        explained = true
        let a = NSAlert()
        a.messageText = "Can't open the right Terminal window"
        a.informativeText = "In System Settings > Privacy & Security > Automation, turn on Terminal for Deckless."
        a.addButton(withTitle: "Open Settings"); a.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        }
    }

    /// Stay silent for waits that clear by themselves, and for finishes in the app you are looking at.
    func sound(_ a: Agent) {
        guard !store.defaults.bool(forKey: "muted") else { return }
        switch a.status {
        case .waiting:
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard self?.store.agents.first(where: { $0.id == a.id })?.status == .waiting else { return }
                NSSound(named: "Ping")?.play()
            }
        case .done, .failed:
            if owner(a.pid)?.isActive != true { NSSound(named: a.status == .done ? "Glass" : "Basso")?.play() }
        default: break
        }
    }

    /// --trace: prints event names and states (never contents) for debugging.
    func trace(_ what: String) {
        guard CommandLine.arguments.contains("--trace") else { return }
        let states = store.agents.map { a in a.subagents.map { "[\($0.name): \($0.status.label), \($0.steps.count) steps, task \($0.prompt.count), result \($0.result.count)]" }.joined() + "\(a.id.prefix(8))=\(a.status.label) owner=\(owner(a.pid)?.localizedName ?? "?")" }
        print(what, "->", states.joined(separator: ", "), "| panel visible:", panel.isVisible)
        fflush(stdout)
    }

    private var fadeToken = 0
    /// The old view fades out, the window resizes once while invisible, the new view fades in.
    func changeView(_ change: @escaping () -> Void) {
        guard panel.isVisible else { return change() }
        fadeToken += 1
        let token = fadeToken
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.08; panel.animator().alphaValue = 0 }) { [self] in
            change()
            // The content reports its new size on the next layout turn; wait for it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                guard token == fadeToken else { return }
                NSAnimationContext.runAnimationGroup { $0.duration = 0.14; panel.animator().alphaValue = 1 }
            }
        }
    }

    /// The top right corner stays put when the size changes.
    func fit(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let s = CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
        panel.hasShadow = !store.compact
        let f = panel.frame
        if f.size != s {
            panel.setFrame(.init(x: f.maxX - s.width, y: f.maxY - s.height, width: s.width, height: s.height), display: true)
        }
        panel.invalidateShadow()
    }

    func show() { userHid = false; askedWhileEmpty = store.agents.isEmpty; panel.orderFrontRegardless() }
    func hide() {
        if CommandLine.arguments.contains("--demo") { finish() }     // the demo has no menu bar icon to come back from
        userHid = true; askedWhileEmpty = false; panel.orderOut(nil) }
    /// Visible while there are sessions, hidden otherwise.
    func updateVisibility() {
        if store.agents.isEmpty {
            if !askedWhileEmpty { panel.orderOut(nil) }
        } else {
            askedWhileEmpty = false
            if !userHid && !panel.isVisible { panel.orderFrontRegardless() }
        }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    // MARK: Menu bar

    func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let image = NSImage(size: .init(width: 20, height: 18), flipped: true) { _ in
            let c = 20.0 / 13
            for (r, color) in critterPixels(.classic, .working, skin: Tint.orange.skin, t: 1, extras: false) {
                NSColor(color).setFill()
                NSRect(x: (r.minX - 1.5) * c, y: (r.minY - 3.8) * c, width: r.width * c, height: r.height * c).fill()
            }
            return true
        }
        item.button?.image = image
        item.button?.imagePosition = .imageLeft
        item.button?.toolTip = "Deckless"
        item.button?.target = self
        item.button?.action = #selector(statusClick)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        store.changed = { [weak self] in self?.refreshStatus() }
        refreshStatus()
    }

    func refreshStatus() {
        updateVisibility()
        trace("state")
        statusItem?.button?.title = store.agents.contains { $0.status.needsYou } ? " !" : ""
    }

    @objc func statusClick() {
        guard NSApp.currentEvent?.type == .rightMouseUp else { return toggle() }
        let menu = NSMenu()
        for (title, action) in [(panel.isVisible ? "Hide panel" : "Show panel", #selector(toggle)),
                                ("Customize", #selector(openCustomize)), ("Sounds", #selector(toggleSound)),
                                ("Start with Mac", #selector(toggleLogin)), ("Quit", #selector(quit))] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            if action == #selector(openCustomize), !store.hidden.isEmpty {
                menu.addItem(withTitle: "Show \(store.hidden.count) hidden", action: #selector(showHidden), keyEquivalent: "").target = self
            }
            if action == #selector(toggleSound) { item.state = store.defaults.bool(forKey: "muted") ? .off : .on }
            if action == #selector(toggleLogin) { item.state = SMAppService.mainApp.status == .enabled ? .on : .off }
        }
        if let b = statusItem?.button { menu.popUp(positioning: nil, at: .init(x: 0, y: b.bounds.maxY + 4), in: b) }
    }
    @objc func showHidden() { store.showHidden(); show() }
    @objc func toggle() { panel.isVisible ? hide() : show() }
    @objc func toggleSound() { store.defaults.set(!store.defaults.bool(forKey: "muted"), forKey: "muted") }
    @objc func toggleLogin() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSSound.beep() }
    }
    @objc func openCustomize() { store.customize(nil); show() }
    @objc func quit() { NSApp.terminate(nil) }

    // MARK: Tests and previews

    func wait(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }

    /// --selftest: tries clicking, window dragging, tile sorting and customizing with synthetic mouse events.
    func selfTest() {
        var pos = NSPoint.zero
        panel.mouse = { pos }
        func send(_ t: NSEvent.EventType, _ p: NSPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            wait(0.06)
        }
        func click(_ p: NSPoint) { send(.leftMouseDown, p); send(.leftMouseUp, p); wait(0.4) }
        func drag(_ p: NSPoint, _ dx: Double, _ dy: Double) -> NSPoint {
            let o = panel.frame.origin
            pos = p
            send(.leftMouseDown, p)
            for i in 1...10 {
                pos = .init(x: p.x + dx * Double(i) / 10, y: p.y + dy * Double(i) / 10)
                send(.leftMouseDragged, pos)
            }
            send(.leftMouseUp, pos); wait(0.5)
            return .init(x: panel.frame.origin.x - o.x, y: panel.frame.origin.y - o.y)
        }
        var opened = 0
        store.open = { _ in opened += 1 }

        for compact in [false, true] {
            store.compact = compact; wait(0.6)
            let p = compact ? NSPoint(x: 30, y: panel.frame.height - 32) : NSPoint(x: 70, y: panel.frame.height - 130)
            let label = compact ? "compact" : "full", before = opened
            click(p)
            let after = opened
            check("\(label): click", after == before + 1)
            check("\(label): window drag", drag(p, -100, -60) == .init(x: -100, y: -60))
            check("\(label): drag did not count as a click", opened == after)
        }
        store.compact = false; wait(0.6)
        let folded = panel.frame.height, clicks = opened
        let button = NSPoint(x: 14 + tile.width * 1.5 + gap + TeamButton.offset.width, y: folded - 50 - tile.height / 2 - TeamButton.offset.height)
        click(button)
        check("team: starts folded, its button unfolds it", store.unfolded.count == 1 && panel.frame.height > folded && opened == clicks)
        click(.init(x: 71, y: panel.frame.height - 222))
        check("card: click opened the subagent's details", store.opened?.sub.name == "Find flaky tests")
        click(.init(x: 24, y: panel.frame.height - 26))
        check("details: back returned to the panel", store.openSub == nil)
        store.compact = true; wait(0.5); store.showSub("2"); wait(0.6)
        check("compact: opening a subagent expands to its details", !store.compact && store.opened?.sub.id == "2")
        store.openSub = nil; wait(0.5)
        click(.init(x: button.x, y: panel.frame.height - folded + button.y))
        check("team: the button folds it again", store.unfolded.isEmpty && panel.frame.height == folded)
        store.editing = true; wait(0.6)
        let h = panel.frame.height, first = NSPoint(x: 70, y: h - 130), ids = store.agents.map(\.id)
        let moved = drag(first, 248, 0)
        check("editing: tile moved from 1st to 3rd", store.agents.map(\.id) == [ids[1], ids[2], ids[0]] + ids[3...])
        check("editing: window stayed put", moved == .zero)
        check("editing: window drag from the header", drag(.init(x: 150, y: h - 24), -40, -20) == .init(x: -40, y: -20))
        click(first)
        check("editing: click opened customization", store.selected == store.agents[0].id)
        store.selected = nil
        let a = store.agents.first { $0.project == "api-server" }!
        store.setTint(.purple, a); store.setKind(.robot, a)
        let same = store.agents.filter { $0.project == a.project }
        check("color applied to every agent in the project", same.count == 2 && same.allSatisfy { store.tint($0) == .purple })
        check("character changed only for that agent", same.filter { store.kind($0) == .robot }.count == 1)
        store.editing = false; wait(0.6)
        let last = store.agents[5], opens = opened
        store.hovered = last.id; wait(0.3)
        click(.init(x: 14 + 2 * (tile.width + gap) + 7, y: panel.frame.height - (50 + tile.height + gap + 7)))
        check("close button hides the card without opening it", !store.agents.contains { $0.id == last.id } && opened == opens)
        store.showHidden(); check("hidden agents can be brought back", store.agents.contains { $0.id == last.id })
        let again = Store(UserDefaults(suiteName: testDefaults)!)
        again.merge(ids.map { ["sessionId": $0, "cwd": "/x/" + $0.split(separator: "/")[0], "status": "idle"] }, polledAt: Date())
        check("choices and order remembered after reopening", again.agents.map(\.id) == store.agents.map(\.id)
              && again.tint(a) == .purple && again.kind(a) == .robot)
        finish()
    }

    func check(_ name: String, _ ok: Bool) { print(ok ? "PASS" : "FAIL", name) }
    func finish() -> Never { UserDefaults.standard.removePersistentDomain(forName: testDefaults); exit(0) }

    /// --stresstest: rapidly changes sessions, view and visibility for 12 s, looking for crashes.
    func stressTest() {
        store.changed = { [weak self] in self?.updateVisibility() }
        let all = store.agents
        var n = 0
        Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [self] _ in
            n += 1
            store.agents = Array(all.shuffled().prefix(Int.random(in: 0...6)))
            if n % 7 == 0 { store.compact.toggle() }
            if n % 11 == 0 { store.editing.toggle() }
            if n % 13 == 0 { store.selected = store.agents.first?.id }
            if n % 5 == 0 { store.hovered = store.agents.last?.id }
            if n >= 400 { check("400 rapid changes without a crash", true); finish() }
        }
    }

    /// --resizetest: hovering, expanding and shrinking must not make the window jump.
    func resizeTest() {
        panel.orderFrontRegardless()
        var frames: [NSRect] = []
        // Rapid repeated presses must not leave it stuck
        for _ in 0..<5 { store.setCompact(!store.compact); wait(0.03) }
        wait(0.6)
        check("panel stayed visible after rapid presses", panel.alphaValue == 1)
        let watch = [NSWindow.didResizeNotification, NSWindow.didMoveNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: panel, queue: nil) { [self] _ in frames.append(panel.frame) }
        }
        let all = store.agents
        for n in [1, 2, 6] {
            store.compact = true
            store.agents = Array(all.prefix(n)); wait(0.4)
            frames = []
            for a in store.agents + store.agents { store.hovered = a.id; wait(0.08); store.hovered = nil; wait(0.08) }
            check("\(n) agents: hovering did not move the window (\(frames.count) changes)", frames.isEmpty)
        }
        let corner = NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)
        for i in 1...6 {
            frames = []
            switchView(!store.compact); wait(0.5)
            let sizes = Set(frames.map { NSStringFromSize($0.size) })
            check("transition \(i): resized once (\(sizes.count)), corner fixed",
                  sizes.count == 1 && panel.frame.maxX == corner.x && panel.frame.maxY == corner.y && panel.alphaValue == 1)
        }
        watch.forEach(NotificationCenter.default.removeObserver)
        finish()
    }
    func switchView(_ compact: Bool) { store.setCompact(compact) }

    /// --loadtest: measures CPU use of both views with 6 agents.
    func loadTest() {
        func cpu() -> Double {
            var u = rusage(); getrusage(RUSAGE_SELF, &u)
            return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        }
        panel.orderFrontRegardless()
        func measure(_ compact: Bool, then: @escaping () -> Void) {
            store.compact = compact
            Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in
                let a = cpu()
                Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { _ in
                    print(compact ? "compact" : "full", "cpu %:", (cpu() - a) / 5 * 100)
                    then()
                }
            }
        }
        measure(true) { measure(false) { self.finish() } }
    }

    /// --eventtest: sends hook events through a real socket and session lists as sample data.
    func eventTest() {
        let path = NSTemporaryDirectory() + "agent\(getpid()).sock"
        var received = 0
        socket = EventSocket(path: path) { [weak self] e in self?.store.apply(e); received += 1 }
        check("socket opened", socket != nil)
        var alerts: [Status] = []
        store.alert = { alerts.append($0.status) }
        func hook(_ event: String, _ id: String = "s1", _ more: [String: Any] = [:]) {
            var e: [String: Any] = ["session_id": id, "hook_event_name": event, "cwd": "/x/project"]
            e.merge(more) { $1 }
            let p = Process(), input = Pipe(), target = received + 1
            p.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
            p.arguments = ["-U", "-w", "1", path]
            p.standardInput = input
            try! p.run()
            input.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject: e))
            try! input.fileHandleForWriting.close()
            p.waitUntilExit()
            let limit = Date().addingTimeInterval(1)
            while received < target && Date() < limit { wait(0.005) }
            if received < target { check("event delivered: \(event)", false) }
        }
        func list(_ items: [(String, String)], late: Double = 5) {
            store.merge(items.map { ["sessionId": $0.0, "cwd": "/x/project", "name": "name-" + $0.0, "status": $0.1] },
                        polledAt: Date().addingTimeInterval(late))
        }
        func s(_ id: String = "s1") -> Status? { store.agents.first { $0.id == id }?.status }
        let bash: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "npm test"]]

        hook("SessionStart")
        check("unlisted session is not shown", store.agents.isEmpty)
        list([("s1", "idle"), ("s2", "busy")])
        check("list: open sessions arrived", s() == .idle && s("s2") == .working && store.agents[0].name == "name-s1")
        check("same project: different characters, same color", store.kind(store.agents[0]) != store.kind(store.agents[1])
              && store.tint(store.agents[0]) == store.tint(store.agents[1]))
        hook("UserPromptSubmit"); check("prompt -> working", s() == .working)
        list([("s1", "idle"), ("s2", "busy")], late: 0)
        check("stale list does not override a newer event", s() == .working)
        hook("PreToolUse", "s1", bash); hook("PermissionRequest", "s1", bash)
        check("permission -> waiting", s() == .waiting && store.agents[0].detail == "Asks to run: npm test")
        hook("PostToolUse", "s1", ["agent_id": "sub", "tool_name": "Read"])
        check("another subagent does not clear the wait", s() == .waiting)
        list([("s1", "busy"), ("s2", "busy")])
        check("desktop: 'busy' does not clear the wait", s() == .waiting)
        list([("s1", "waiting"), ("s2", "busy")]); list([("s1", "busy"), ("s2", "busy")])
        check("terminal: working once allowed", s() == .working)
        hook("PermissionRequest", "s1", bash); hook("PostToolUse", "s1", bash)
        check("working after the allowed tool ran", s() == .working)
        let task: [String: Any] = ["tool_name": "Agent", "tool_input": ["description": "Find the bug", "subagent_type": "Explore", "prompt": "Look everywhere"]]
        func subs() -> [Subagent] { store.agents[0].subagents }
        store.goodbye = 0.1
        hook("PreToolUse", "s1", task); hook("SubagentStart", "s1", ["agent_id": "sub", "agent_type": "Explore"])
        check("subagent hangs under its manager with its task", subs().map(\.name) == ["Find the bug"] && subs()[0].status == .working && subs()[0].prompt == "Look everywhere")
        hook("PreToolUse", "s1", ["agent_id": "sub", "tool_name": "Grep"]); check("subagent shows its own activity", subs()[0].activity == "Searching the code")
        hook("PermissionRequest", "s1", bash.merging(["agent_id": "sub"]) { $1 })
        check("subagent asks: it and its manager both wait", subs()[0].status == .waiting && s() == .waiting)
        hook("PostToolUse", "s1", bash.merging(["agent_id": "sub"]) { $1 })
        check("subagent allowed: both work again", subs()[0].status == .working && s() == .working)
        hook("PreToolUse", "s1", ["agent_id": "late", "agent_type": "Plan", "tool_name": "Read"]); check("subagent whose start was missed appears", subs().map(\.name) == ["Find the bug", "Plan"])
        hook("Stop"); check("done", s() == .done)
        hook("PreToolUse", "s1", ["agent_id": "sub", "tool_name": "Read"]); check("background subagent does not undo done", s() == .done)
        store.openSub = "sub"
        hook("SubagentStop", "s1", ["agent_id": "sub", "last_assistant_message": "Found it"])
        check("finished subagent keeps its result and steps", subs().first?.status == .done && subs().first?.result == "Found it" && subs().first?.steps.isEmpty == false)
        wait(0.3); check("it stays while its details are open", subs().count == 2)
        store.openSub = nil; check("then it leaves", subs().map(\.id) == ["late"])
        hook("PostToolUse", "s1", ["agent_id": "sub", "tool_name": "Read"]); check("late event does not bring it back", subs().map(\.id) == ["late"])
        hook("SubagentStop", "s1", ["agent_id": "late"]); wait(0.3); check("subagent removed", subs().isEmpty)
        store.activate("s1"); check("click marks it seen", s() == .idle)
        hook("PreToolUse", "s1", ["tool_name": "AskUserQuestion"]); check("question -> waiting", s() == .waiting)
        hook("StopFailure"); check("API error", s() == .failed)
        hook("UserPromptSubmit"); hook("Interrupt"); check("interrupt -> idle", s() == .idle)
        list([("s1", "idle"), ("s2", "idle")]); check("missed finish repaired from the list", s("s2") == .done)
        hook("SessionEnd"); check("closed session is gone", s() == nil)
        list([("s1", "idle"), ("s2", "idle")]); check("closed session did not come back", s() == nil && s("s2") != nil)
        list([]); check("all closed", store.agents.isEmpty)
        hook("Stop", "s3", ["last_assistant_message": String(repeating: "x", count: 1_000_000)])
        list([("s3", "idle")]); check("1 MB event went through", s("s3") == .done)
        list([("s3", "idle"), ("s5", "busy")])
        store.dismissAgent("s5"); check("a working agent cannot be hidden", s("s5") == .working)
        store.dismissAgent("s3"); check("finished agent is hidden", s("s3") == nil && store.hidden == ["s3"])
        list([("s3", "idle"), ("s5", "busy")]); hook("SubagentStop", "s3", ["agent_id": "old"])
        check("it stays hidden while idle", s("s3") == nil)
        let reopened = Store(store.defaults)
        reopened.merge([["sessionId": "s3", "cwd": "/x/project", "status": "idle"], ["sessionId": "s5", "cwd": "/x/project", "status": "busy"]], polledAt: Date())
        check("it stays hidden after a restart", reopened.agents.map(\.id) == ["s5"])
        hook("UserPromptSubmit", "s3"); check("it comes back when it works", s("s3") == .working && store.hidden.isEmpty)
        hook("Stop", "s3"); store.dismissAgent("s3"); list([("s3", "waiting"), ("s5", "busy")])
        check("it comes back when it needs you", s("s3") == .waiting)
        list([("s3", "idle"), ("s5", "busy")]); store.dismissAgent("s3"); list([("s5", "busy")])
        check("a closed session is forgotten", store.hidden.isEmpty)
        store.hooksOnly = true
        hook("UserPromptSubmit", "s4"); check("no claude command: hooks alone show the session", s("s4") == .working)
        hook("SessionEnd", "s4"); check("no claude command: closed session is gone", s("s4") == nil)
        print("alerts:", alerts.map(\.label))
        unlink(path)
        finish()
    }

    /// The view at 3x resolution.
    @MainActor func capture() -> NSBitmapImageRep? {
        let r = ImageRenderer(content: PanelView(store: store, hide: {}))
        r.scale = 3
        return r.cgImage.map(NSBitmapImageRep.init(cgImage:))
    }

    /// --film <folder>: frames of the demo animation (12 fps).
    @MainActor func film(_ dir: String) {
        wait(0.6)
        for i in 0..<86 {
            Critter.plainTime = Double(i) / 12
            if i == 30 { store.agents[2].status = .waiting; store.agents[2].since = Date(); store.agents[2].activity = "Asks to run: git push" }
            if i == 46 { for k in store.agents[1].subagents.indices { store.agents[1].subagents[k].status = .done } }
            if i == 58 { store.agents[1].status = .done; store.agents[1].since = Date() }
            store.objectWillChange.send()
            wait(0.03)
            try? capture()?.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir + String(format: "/frame-%03d.png", i)))
        }
        finish()
    }

    @MainActor func snapshots(_ dir: String) {
        // Single characters, one per state
        for (st, k, t) in [(Status.working, Kind.cat, Tint.blue), (.waiting, .classic, .orange), (.done, .bunny, .green), (.failed, .robot, .purple), (.idle, .bear, .pink)] {
            let look = CritterLook(kind: k, status: st, skin: t.skin, width: 200, sticker: false, extras: true)
            if let img = look.frames.first { try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/character-\(st).png")) }
        }
        @MainActor func save(_ name: String) {
            wait(0.7)
            try? capture()?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
        }
        if CommandLine.arguments.contains("--teams") { save("teams-folded.png"); store.unfolded = Set(store.agents.map(\.id)); save("teams.png"); store.compact = true; save("teams-compact.png"); finish() }
        for (i, k) in [Kind.classic, .cat, .bunny, .bear, .robot, .ghost].enumerated() { store.setKind(k, store.agents[i]) }
        store.unfolded = [store.agents[1].id]
        save("panel.png")
        store.hovered = store.agents[3].id; save("close.png"); store.hovered = nil
        store.editing = true; save("edit.png")
        store.selected = store.agents[1].id; save("customize.png")
        store.editing = false; store.selected = nil; store.openSub = "1"; save("subagent.png")
        store.openSub = nil; store.compact = true
        store.hoveredSub = "1"; save("compact.png")
        store.compact = false; store.agents = []; save("empty.png")
        finish()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
