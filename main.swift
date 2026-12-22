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
        case .waiting: return "Seni bekliyor"
        case .working: return "Çalışıyor"
        case .done: return "Bitti"
        case .failed: return "Hata"
        case .idle: return "Boşta"
        }
    }
    /// Süre etiketinin ve uyarı halkasının rengi. Kutunun kendi rengi projeye aittir.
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

/// Proje rengi: karakterin rengi + kutunun pastel zemini.
enum Tint: String, CaseIterable {
    case turuncu, mavi, yesil, pembe, mor, sari, turkuaz, gri
    var name: String {
        switch self {
        case .turuncu: return "Turuncu"
        case .mavi: return "Mavi"
        case .yesil: return "Yeşil"
        case .pembe: return "Pembe"
        case .mor: return "Mor"
        case .sari: return "Sarı"
        case .turkuaz: return "Turkuaz"
        case .gri: return "Gri"
        }
    }
    var hex: (skin: UInt32, tile: UInt32) {
        switch self {
        case .turuncu: return (0xD97757, 0xFFDAC7)
        case .mavi: return (0x4A8BEF, 0xC5DEFF)
        case .yesil: return (0x45AB70, 0xC4EDCF)
        case .pembe: return (0xE8699C, 0xFFD0E1)
        case .mor: return (0x9270E3, 0xDED0FF)
        case .sari: return (0xDFA01C, 0xFFEBAD)
        case .turkuaz: return (0x22A3A8, 0xBCEBEA)
        case .gri: return (0x7D8398, 0xDDE0EA)
        }
    }
    var skin: Color { Color(hex: hex.skin) }
    var tile: Color { Color(hex: hex.tile) }
}

enum Kind: String, CaseIterable {
    case klasik, kedi, tavsan, ayi, robot, hayalet
    var name: String {
        switch self {
        case .klasik: return "Klasik"
        case .kedi: return "Kedi"
        case .tavsan: return "Tavşan"
        case .ayi: return "Ayı"
        case .robot: return "Robot"
        case .hayalet: return "Hayalet"
        }
    }
}

struct Agent: Identifiable {
    let id: String               // Claude oturum kimliği
    var name: String
    var project: String
    var status: Status = .idle
    var since = Date()
    var activity = ""
    var pid: Int32?
    var subagents: Set<String> = []
    var waiter = ""              // izni isteyen alt ajan (ana ajan için boş)
    var listedWaiting = false    // bu bekleyişi Claude'un listesi de gördü mü

    var detail: String {
        switch status {
        case .waiting: return activity.isEmpty ? "Senden yanıt bekliyor" : activity
        case .working: return activity.isEmpty ? "Çalışıyor" : activity
        case .done: return "Yanıtını bitirdi, bakmanı bekliyor"
        case .failed: return "API hatası nedeniyle durdu"
        case .idle: return "Yeni iş bekliyor"
        }
    }
}

func projectName(_ cwd: String) -> String {
    var path = cwd
    if let r = path.range(of: "/.claude/worktrees/") { path = String(path[..<r.lowerBound]) }
    if path.contains("/scratch-workspaces/") { return "Klasörsüz" }
    if path == NSHomeDirectory() { return "Ana klasör" }
    let last = (path as NSString).lastPathComponent
    return last.isEmpty ? "Klasörsüz" : last
}

func describe(_ tool: String, _ input: [String: Any]) -> String {
    let file = ((input["file_path"] as? String ?? input["notebook_path"] as? String ?? "") as NSString).lastPathComponent
    switch tool {
    case "Bash": return (input["description"] as? String) ?? "Komut çalıştırıyor"
    case "Edit", "Write", "NotebookEdit": return "\(file) dosyasını yazıyor"
    case "Read": return "\(file) dosyasını okuyor"
    case "Grep", "Glob": return "Kodda arıyor"
    case "WebSearch", "WebFetch": return "Web'de araştırıyor"
    case "Agent", "Task": return "Alt ajan çalıştırıyor"
    default: return tool.hasPrefix("mcp__") ? "Bağlı bir aracı kullanıyor" : "\(tool) kullanıyor"
    }
}

func request(_ tool: String, _ input: [String: Any]) -> String {
    let file = ((input["file_path"] as? String ?? "") as NSString).lastPathComponent
    switch tool {
    case "AskUserQuestion": return "Sana bir soru soruyor"
    case "ExitPlanMode": return "Planını onaylamanı bekliyor"
    case "Bash": return "İzin istiyor: " + (input["command"] as? String ?? "komut").replacingOccurrences(of: "\n", with: " ").prefix(120)
    case "Edit", "Write", "NotebookEdit": return "\(file) dosyasını yazmak için izin istiyor"
    default: return tool.hasPrefix("mcp__") ? "Bağlı bir araç için izin istiyor" : "\(tool) için izin istiyor"
    }
}

final class Store: ObservableObject {
    @Published var agents: [Agent] = [] {
        didSet {
            changed()
        }
    }
    @Published var compact: Bool { didSet { defaults.set(compact, forKey: "kucuk") } }
    @Published var editing = false
    @Published var selected: String?
    @Published var hovered: String?
    @Published private var tints: [String: String]
    @Published private var kinds: [String: String]
    private var order: [String]
    /// Hook'tan duyulan ama Claude'un listesinde henüz görülmeyen oturumlar.
    private var unlisted: [String: Agent] = [:]
    private var lastEvent: [String: Date] = [:]
    /// Yeni kapanan oturumlar: Claude'un listesi onları birkaç saniye daha gösterebilir.
    private var ended: [String: Date] = [:]
    var changed: () -> Void = {}
    var alert: (Agent) -> Void = { _ in }
    var needsPoll: () -> Void = {}
    var open: (Agent) -> Void = { _ in }
    let defaults: UserDefaults

    init(_ d: UserDefaults) {
        defaults = d
        compact = d.object(forKey: "kucuk") as? Bool ?? true
        tints = d.dictionary(forKey: "renkler") as? [String: String] ?? [:]
        kinds = d.dictionary(forKey: "karakterler") as? [String: String] ?? [:]
        order = d.stringArray(forKey: "oturumSirasi") ?? []
    }

    // MARK: Görünüm seçimleri

    func tint(_ a: Agent) -> Tint { Tint(rawValue: tints[a.project] ?? "") ?? .turuncu }
    func kind(_ a: Agent) -> Kind { Kind(rawValue: kinds[a.id] ?? "") ?? .klasik }
    func setTint(_ t: Tint, _ a: Agent) { tints[a.project] = t.rawValue; defaults.set(tints, forKey: "renkler") }
    func setKind(_ k: Kind, _ a: Agent) { kinds[a.id] = k.rawValue; defaults.set(kinds, forKey: "karakterler") }
    func move(_ id: String, to i: Int) {
        guard let from = agents.firstIndex(where: { $0.id == id }), agents.indices.contains(i), from != i else { return }
        var list = agents
        list.insert(list.remove(at: from), at: i)
        agents = list
        order = list.map(\.id)
        defaults.set(order, forKey: "oturumSirasi")
    }

    /// Yeni oturuma, projesinde kullanılmayan bir karakter; yeni projeye, kullanılmayan bir renk ver.
    private func dress(_ a: Agent, among list: [Agent]) {
        if tints[a.project] == nil {
            let open = Set(list.filter { $0.project != a.project }.map { tint($0) })
            let known = Set(tints.values)
            let t = Tint.allCases.first { !known.contains($0.rawValue) } ?? Tint.allCases.first { !open.contains($0) } ?? .gri
            setTint(t, a)
        }
        if kinds[a.id] == nil {
            if kinds.count > 200 { kinds = kinds.filter { k, _ in list.contains { $0.id == k } } }
            let used = Set(list.filter { $0.project == a.project && $0.id != a.id }.map { kind($0) })
            setKind(Kind.allCases.first { !used.contains($0) } ?? .klasik, a)
        }
    }

    // MARK: Gerçek durum

    private func set(_ a: inout Agent, _ s: Status) {
        guard a.status != s else { return }
        a.status = s
        a.since = Date()
        if s != .waiting { a.listedWaiting = false; a.waiter = "" }
    }

    /// Claude Code hook'undan gelen olay.
    func apply(_ e: [String: Any]) {
        guard let id = e["session_id"] as? String, let event = e["hook_event_name"] as? String else { return }
        let i = agents.firstIndex { $0.id == id }
        let cwd = e["cwd"] as? String ?? ""
        var a = i.map { agents[$0] } ?? unlisted[id] ?? Agent(id: id, name: projectName(cwd), project: projectName(cwd))
        let before = a.status
        if event != "SessionEnd" { ended[id] = nil }
        lastEvent[id] = Date()
        let sub = e["agent_id"] as? String ?? ""
        let tool = e["tool_name"] as? String ?? "", input = e["tool_input"] as? [String: Any] ?? [:]
        // Ana ajan bitmişken arkada süren alt ajan, durumu yeniden "çalışıyor" yapmasın;
        // başka bir ajanın hareketi de bekleyen izni kapatmasın.
        let speaks = a.status == .waiting ? a.waiter == sub : (sub.isEmpty || a.status == .working)

        switch event {
        case "UserPromptSubmit":
            a.activity = "İsteğini okuyor"
            set(&a, .working)
        case "PreToolUse" where tool == "AskUserQuestion", "PermissionRequest":
            a.activity = request(tool, input)
            a.waiter = sub
            set(&a, .waiting)
        case "PreToolUse" where speaks:
            a.activity = describe(tool, input)
            set(&a, .working)
        case "PostToolUse" where speaks, "PostToolUseFailure" where speaks:
            if a.status == .waiting { a.activity = "Devam ediyor" }
            set(&a, .working)
        case "Stop": set(&a, .done)
        case "StopFailure": set(&a, .failed)
        case "Interrupt": set(&a, .idle)
        case "SubagentStart": a.subagents.insert(sub)
        case "SubagentStop": a.subagents.remove(sub)
        case "SessionEnd":
            unlisted[id] = nil
            lastEvent[id] = nil
            ended[id] = Date()
            if let i { agents.remove(at: i) }
            needsPoll()
            return
        default: break
        }
        if let i { agents[i] = a } else { unlisted[id] = a; needsPoll() }
        if i != nil && a.status != before { alert(a) }
    }

    /// `claude agents --json` çıktısı: hangi oturumların açık olduğunu o belirler, kaçan durumları düzeltir.
    func merge(_ list: [[String: Any]], polledAt: Date) {
        ended = ended.filter { Date().timeIntervalSince($0.value) < 15 }
        var next: [Agent] = [], alerts: [Agent] = []
        for item in list {
            guard let id = item["sessionId"] as? String ?? item["id"] as? String, ended[id] == nil else { continue }
            let cwd = item["cwd"] as? String ?? "", project = projectName(cwd)
            let known = agents.first { $0.id == id } ?? unlisted[id]
            var a = known ?? Agent(id: id, name: project, project: project)
            let isNew = !agents.contains { $0.id == id }, before = a.status
            // Oturum içinde klasör değişse de proje ve rengi sabit kalsın.
            if isNew { a.project = project }
            if let n = item["name"] as? String, !n.isEmpty { a.name = n }
            a.pid = (item["pid"] as? NSNumber)?.int32Value
            let state = item["status"] as? String ?? item["state"] as? String ?? ""
            if known == nil, let ms = item["startedAt"] as? Double { a.since = Date(timeIntervalSince1970: ms / 1000) }
            // Az önce hook haberi geldiyse o daha yenidir.
            if lastEvent[id].map({ polledAt.timeIntervalSince($0) > 1 }) ?? true {
                switch state {
                case "busy", "working":
                    // Masaüstü uygulaması beklerken de "busy" diyebilir; yalnızca liste de beklemeyi gördüyse kapat.
                    if a.status != .waiting || a.listedWaiting {
                        if a.status != .working { a.activity = "" }
                        set(&a, .working)
                    }
                case "waiting", "blocked":
                    if a.status != .waiting {
                        a.activity = (item["waitingFor"] as? String) == "permission prompt" ? "Senden izin bekliyor" : ""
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
            unlisted[id] = nil
            if !isNew && a.status != before { alerts.append(a) }
            next.append(a)
        }
        // Var olanlar yerinde kalır; yeniler kayıtlı sıraya göre, yoksa sona eklenir.
        let shown = agents.map(\.id)
        func rank(_ a: Agent) -> Int { shown.firstIndex(of: a.id) ?? (1000 + (order.firstIndex(of: a.id) ?? 1000)) }
        next = next.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        for a in next { dress(a, among: next) }
        let ids = Set(next.map(\.id))
        unlisted = unlisted.filter { k, _ in (lastEvent[k].map { Date().timeIntervalSince($0) < 600 }) ?? false }
        lastEvent = lastEvent.filter { ids.contains($0.key) || unlisted[$0.key] != nil }
        if let s = selected, !ids.contains(s) { selected = nil }
        agents = next
        alerts.forEach(alert)
    }

    // MARK: Etkileşim

    var focus: Agent? {
        agents.first { $0.id == hovered } ?? agents.first { $0.status == .waiting }
            ?? agents.first { $0.status == .failed }
    }
    func hover(_ id: String, _ on: Bool) {
        if on { hovered = id } else if hovered == id { hovered = nil }
    }
    func phase(_ a: Agent) -> Double { Double(a.id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 100) * 0.13 }
    func customize(_ id: String?) {
        guard compact else { editing = true; selected = id; return }
        transition { self.compact = false; self.editing = true; self.selected = id }
    }
    /// Görünüm değişimi; pencere bunu kısa bir geçişle sarar.
    var transition: (@escaping () -> Void) -> Void = { $0() }
    func setCompact(_ on: Bool) {
        guard compact != on else { return }
        transition { self.hovered = nil; self.compact = on }
    }

    /// Tıklama: oturumun uygulamasını öne getirir, biteni "görüldü" sayar.
    func activate(_ id: String) {
        guard let i = agents.firstIndex(where: { $0.id == id }) else { return }
        open(agents[i])
        if agents[i].status == .done || agents[i].status == .failed { set(&agents[i], .idle) }
    }

    func loadDemo() {
        func a(_ n: String, _ p: String, _ s: Status, _ ago: Double, _ act: String = "", _ subs: Set<String> = []) -> Agent {
            Agent(id: p + "/" + n, name: n, project: p, status: s, since: .init(timeIntervalSinceNow: -ago), activity: act, subagents: subs)
        }
        agents = [a("Ödeme akışı", "magaza-web", .waiting, 48, "İzin istiyor: npm install stripe"),
                  a("Testleri düzelt", "api-sunucu", .working, 252, "npm test çalıştırıyor", ["1", "2", "3"]),
                  a("Giriş ekranı", "mobil-app", .working, 67), a("Belgeleri güncelle", "api-sunucu", .done, 190),
                  a("Veri taşıma", "magaza-web", .failed, 520), a("Logo varyasyonları", "marka", .idle, 11520)]
        for x in agents { dress(x, among: agents) }
    }
}

// MARK: - Karakterler

let critterLoop = 3.6         // saniye

/// 16x16 hücrelik ızgarada karakterin parçaları.
func critterPixels(_ kind: Kind, _ status: Status, skin: Color, t: Double, extras: Bool = true) -> [(CGRect, Color)] {
    var out: [(CGRect, Color)] = []
    let failed = status == .failed
    let w = 2 * Double.pi / critterLoop
    let dark = Color(hex: 0x2A1A1F)
    var dy = 2.0
    switch status {
    case .waiting:                           // iki zıplayış, kısa mola
        let k = t.truncatingRemainder(dividingBy: 1.8)
        if k < 1.0 { dy -= 2.2 * abs(sin(k * 2 * .pi)) }
    case .working: dy += sin(t * 5 * w) * 0.2
    case .done: dy += sin(t * w) * 0.3
    case .idle: dy += sin(t * w) * 0.25
    case .failed: break
    }
    func add(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color) {
        // Hata: sırtüstü devrilmiş
        out.append((CGRect(x: x, y: failed ? 16 - y - h : y + dy, width: w, height: h), color))
    }
    // Kulaklar ve tepe
    let inner = Color.white.opacity(0.45)
    switch kind {
    case .klasik: break
    case .kedi:
        for x in [4.0, 9.6] { add(x, 3, 2.4, 1.1, skin) }
        add(4, 2, 1.2, 1.1, skin); add(10.8, 2, 1.2, 1.1, skin)
    case .tavsan:
        for x in [4.9, 9.2] { add(x, 0.6, 1.9, 3.5, skin); add(x + 0.6, 1.4, 0.7, 2.2, inner) }
    case .ayi:
        for x in [3.4, 10.2] { add(x, 2.7, 2.4, 2, skin); add(x + 0.7, 3.3, 1, 0.8, inner) }
    case .robot:
        add(7.6, 2.2, 0.8, 1.9, skin)
        add(7.1, 1.0, 1.8, 1.4, Color(hex: sin(t * 2 * w) > 0 ? 0xFFD54A : 0xFFF1B8))
    case .hayalet: add(5, 3, 6, 1.1, skin)
    }
    // Bacaklar
    if kind == .hayalet {
        for (i, x) in [4.0, 6.9, 9.8].enumerated() {
            add(x, 9.9, 2.2, 1.5 + (sin(t * 2 * w + Double(i) * 2) + 1) * 0.35, skin)
        }
    } else {
        for (i, x) in [4.0, 6, 9, 11].enumerated() {
            let kick = failed ? (sin(t * 3 * w + Double(i) * 1.7) + 1) * 0.5 : 0
            add(x, 9.9, 1, 2.1 - kick, skin)
        }
    }
    add(4, 4, 8, 6, skin)                    // gövde
    // Kollar
    let tap = status == .working ? (sin(t * 8 * w) > 0 ? 0.6 : 0) : 0
    let wave = status == .waiting ? (sin(t * 6 * w) > 0 ? 0.7 : 0) : 0
    add(2, 6 + tap, 2.1, 2, skin)
    if status == .waiting {
        add(11.9, 5.5, 1.6, 1.5, skin)
        add(12.5, 3.4 - wave, 1.5, 2.3 + wave, skin)
    } else {
        add(11.9, 6 + (status == .working ? 0.6 - tap : 0), 2.1, 2, skin)
    }
    // Yüz
    if kind == .robot { add(4.7, 4.8, 6.6, 3.2, .white.opacity(0.4)) }
    if kind == .ayi { add(6.8, 7.2, 2.4, 1.7, .white.opacity(0.45)); add(7.5, 7.2, 1, 0.7, dark) }
    if kind == .kedi || kind == .tavsan { add(7.6, 7.4, 0.8, 0.7, Color(hex: 0xFFC2CC)) }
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
    case .working:                           // dizüstü bilgisayar
        add(4.4, 9.0, 7.2, 3.2, Color(hex: 0x4A4F6A))
        add(7.4, 10.1, 1.2, 1, Color(hex: 0xBFD8FF))
        add(3.2, 12.2, 9.6, 0.8, Color(hex: 0x8C93AD))
    case .waiting:                           // ünlem
        let red = Color(hex: 0xE0203F)
        out.append((.init(x: 1, y: 1.4, width: 1.5, height: 3.2), red))
        out.append((.init(x: 1, y: 5.2, width: 1.5, height: 1.4), red))
    case .done:                              // onay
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
    /// Bir turun bütün kareleri; bir kez çizilir, animasyonu sonra grafik katmanı oynatır.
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

/// Tıklamaları SwiftUI'a bırakan, katman animasyonlu görünüm.
class LoopView: NSView {
    var animation: CAAnimation? { didSet { restart() } }
    private var watch: NSObjectProtocol?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func restart() {
        layer?.removeAnimation(forKey: "dongu")
        if let a = animation { layer?.add(a, forKey: "dongu") }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let w = watch { NotificationCenter.default.removeObserver(w); watch = nil }
        guard let window else { return }
        restart()
        // Panel gizlenip açıldığında animasyon düşmüşse yeniden başlat.
        watch = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                       object: window, queue: .main) { [weak self] _ in
            if self?.layer?.animation(forKey: "dongu") == nil { self?.restart() }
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
    /// Önizleme görüntüsü alınırken katman yerine doğrudan çizilir.
    static var plain = false
    static var plainTime = 0.3
    private let clock = Critter.plainTime   // değişince görünüm yeniden çizilir
    init(kind: Kind, status: Status, skin: Color, width: CGFloat = 44, phase: Double = 0, sticker: Bool = false, extras: Bool = true) {
        self.kind = kind; self.status = status; self.skin = skin; self.width = width
        self.phase = phase; self.sticker = sticker; self.extras = extras
    }
    let kind: Kind
    let status: Status
    let skin: Color
    var width: CGFloat = 44
    var phase: Double = 0
    var sticker = false      // masaüstünde her zeminde seçilsin diye beyaz kenar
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

/// Seni bekleyen kutunun çevresinde yanıp sönen halka.
struct PulseRing: NSViewRepresentable {
    let color: Color, still: Bool
    func makeNSView(context: Context) -> LoopView { LoopView(frame: .zero) }
    func updateNSView(_ v: LoopView, context: Context) {
        v.layer?.borderColor = NSColor(color).cgColor
        v.layer?.borderWidth = 2.5
        v.layer?.cornerRadius = 24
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

// MARK: - Kutular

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
    if s >= 86400 { return "\(s / 86400) gün" }
    return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60)
                    : String(format: "%d sa", s / 3600)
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
                    if agent.subagents.count > 0 && s == .working {
                        HStack(spacing: -1) {
                            ForEach(0..<min(agent.subagents.count, 3), id: \.self) {
                                Critter(kind: store.kind(agent), status: .working, skin: tint.skin, width: 15,
                                        phase: Double($0) * 0.4, extras: false)
                            }
                        }
                        .help("\(agent.subagents.count) alt ajan çalışıyor")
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
            // Seni bekleyen ajan: kutunun dışında yanıp sönen halka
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

/// Normalde tuş; düzenleme modunda sallanır, sürüklenince yer değiştirir, tıklanınca özelleştirme açılır.
struct TileGrid: View {
    @ObservedObject var store: Store
    @State private var drag: (id: String, start: CGPoint, now: CGPoint)?
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    func slot(_ i: Int) -> CGPoint {
        .init(x: CGFloat(i % 3) * (tile.width + gap) + tile.width / 2,
              y: CGFloat(i / 3) * (tile.height + gap) + tile.height / 2)
    }

    var body: some View {
        let rows = CGFloat(max(1, (store.agents.count + 2) / 3))
        ZStack(alignment: .topLeading) {
            ForEach(Array(store.agents.enumerated()), id: \.element.id) { i, a in
                let held = drag?.id == a.id
                cell(a, i)
                    .scaleEffect(held ? 1.07 : 1)
                    .shadow(color: .black.opacity(held ? 0.4 : 0), radius: 8, y: 5)
                    .position(held ? drag!.now : slot(i))
                    .zIndex(held ? 1 : 0)
            }
        }
        .frame(width: 3 * tile.width + 2 * gap, height: rows * tile.height + (rows - 1) * gap)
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
                    Button("Rengini ve karakterini değiştir") { store.customize(a.id) }
                    Button("Kutuların yerini düzenle") { store.customize(nil) }
                }
        }
    }
}

// MARK: - Özelleştirme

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
                    title("Proje rengi", "Tüm \(agent.project) ajanları")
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
                title("Karakter", "Yalnızca bu ajan")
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
        if n > 0 { return "\(n) ajan seni bekliyor" }
        if store.agents.isEmpty { return "Açık oturum yok" }
        return w > 0 ? "\(w) ajan çalışıyor" : "Çalışan ajan yok"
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
            if store.selected != nil {
                ToolButton(symbol: "chevron.left", title: "Geri") { store.selected = nil }.padding(.leading, -6)
            }
            Text(store.editing ? "Özelleştir" : summary).font(rounded(14, .bold)).foregroundStyle(.white)
            Spacer()
            if store.editing {
                Button { store.selected = nil; store.editing = false } label: {
                    Text("Tamam").font(rounded(12, .bold)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 12).frame(height: 24)
                        .background(Capsule().fill(.white)).contentShape(Capsule())
                }
                .buttonStyle(KeyPress())
            } else {
                ToolButton(symbol: "paintbrush.fill", title: "Özelleştir") { store.customize(nil) }
                ToolButton(symbol: "arrow.down.right.and.arrow.up.left", title: "Küçült") { store.setCompact(true) }
                ToolButton(symbol: "xmark", title: "Gizle") { hide() }
            }
        }
        .frame(height: 24).padding(.leading, 6)
    }

    var deck: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if store.editing, let a = store.agents.first(where: { $0.id == store.selected }) {
                Customizer(agent: a, store: store)
            } else {
                if store.agents.isEmpty {
                    VStack(spacing: 8) {
                        Critter(kind: .klasik, status: .idle, skin: Tint.turuncu.skin, width: 60, sticker: true)
                        Text("Claude Code'da bir oturum başlat, burada belirsin")
                            .font(rounded(12, .semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity, minHeight: tile.height)
                } else {
                    TileGrid(store: store)
                }
                HStack(spacing: 6) {
                    if store.editing {
                        Text("Yerini değiştirmek için sürükle, renk ve karakter için tıkla")
                            .foregroundStyle(.white.opacity(0.8))
                    } else if let a = store.focus {
                        Text(a.name).fontWeight(.bold).foregroundStyle(.white).layoutPriority(1)
                        Text(a.detail).foregroundStyle(.white.opacity(0.75))
                    } else {
                        Text("Seni bekleyen bir şey yok").foregroundStyle(.white.opacity(0.75))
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

    /// Küçük görünüm: zemin yok, yalnızca karakterler. Ad ve büyütme düğmesi üzerine gelince çıkar.
    var strip: some View {
            HStack(spacing: 4) {
                if store.agents.isEmpty {
                    Critter(kind: .klasik, status: .idle, skin: Tint.turuncu.skin, width: 46, sticker: true)
                }
                ForEach(store.agents) { a in
                    Critter(kind: store.kind(a), status: a.status, skin: store.tint(a).skin,
                            width: 46, phase: store.phase(a), sticker: true)
                        .scaleEffect(store.hovered == a.id ? 1.12 : 1, anchor: .bottom)
                        .animation(.spring(duration: 0.25, bounce: 0.5), value: store.hovered)
                        .contentShape(Rectangle())
                        .onTapGesture { store.activate(a.id) }
                        .onHover { store.hover(a.id, $0) }
                        .accessibilityElement()
                        .accessibilityLabel("\(a.name), \(a.project), \(a.status.label)")
                        .accessibilityAddTraits(.isButton)
                }
                ToolButton(symbol: "arrow.up.left.and.arrow.down.right", title: "Büyüt", solid: true) {
                    store.setCompact(false)
                }
                .opacity(overStrip ? 1 : 0)
            }
            .contentShape(Rectangle())
            .onHover { overStrip = $0 }
            .frame(minWidth: 330, alignment: .trailing)
            .padding(.bottom, 23)
            .overlay(alignment: .bottomTrailing) {
                if let a = store.agents.first(where: { $0.id == store.hovered }) {
                    Text("\(a.name) · \(a.project): \(a.status.label)")
                        .font(rounded(11, .semibold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(Color.plum))
                        .allowsHitTesting(false)
                }
            }
            .padding(8)
        .contextMenu {
            Button("Büyüt") { store.setCompact(false) }
            Button("Özelleştir") { store.customize(nil) }
            Button("Gizle") { hide() }
        }
    }
}

// MARK: - Claude bağlantısı

/// Hook'ların haber bıraktığı yerel soket. Yalnızca bu kullanıcı erişebilir, diske bir şey yazılmaz.
final class EventSocket {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AjanPaneli")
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

/// Claude'un kendi oturum listesini düzenli okur.
final class Poller {
    let store: Store
    private let queue = DispatchQueue(label: "liste")
    private var running = false, again = false
    private var next = Date.distantPast
    private var timer: Timer?

    init(_ s: Store) { store = s }

    func start() {
        store.needsPoll = { [weak self] in
            // Oturum listeye birkaç yüz ms sonra yazılabildiği için iki kez bak.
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
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func poll() {
        if running { again = true; return }
        guard let path = Self.claude else { return }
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
                // Komut başarısızsa eldeki bilgiyi koru.
                if let list { self.store.merge(list, polledAt: started) }
                self.running = false
                self.next = Date().addingTimeInterval(self.store.agents.contains { $0.status == .waiting } ? 2 : 10)
                if self.again { self.again = false; self.poll() }
            }
        }
    }
}

/// Oturumun çalıştığı uygulama: süreç zincirinde yukarı çıkıp ilk normal uygulamayı bulur (Terminal, Claude, VS Code…).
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

/// Sürecin bağlı olduğu terminal hattı, örneğin /dev/ttys002.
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
  set hat to item 1 of argv
  tell application "Terminal"
    repeat with w in windows
      try
        repeat with t in tabs of w
          if tty of t is hat then
            if miniaturized of w then set miniaturized of w to false
            set selected of t to true
            set index of w to 1
            return "bulundu"
          end if
        end repeat
      end try
    end repeat
  end tell
  return "yok"
end run
"""

/// Uygulamanın yalnızca en üstteki penceresini öne getirir; diğer pencereleri oldukları yerde kalır.
func frontOnly(_ app: NSRunningApplication, fallback: @escaping () -> Void) {
    NSApp.activate()
    NSApp.yieldActivation(to: app)
    app.activate(from: .current, options: [])
    // macOS isteği geri çevirirse hiç açılmamasındansa bütün pencereleriyle açılsın.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !app.isActive { fallback() } }
}

/// Oturumu öne getirir: Terminal'de tam kendi penceresi ve sekmesi, diğerlerinde uygulamanın kendisi.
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
            let found = text.contains("bulundu")
            if found { frontOnly(app, fallback: openApp) } else { openApp() }
            if error.contains("-1743") { denied() }     // Otomasyon izni verilmemiş
            done(found)
        }
    }
}

// MARK: - Pencere

final class ClickThroughHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Her yerinden (tuşların üstü dahil) sürüklenebilen panel. 4 noktadan kısa hareket tıklama sayılır.
final class DragPanel: NSPanel {
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    /// Bu noktadan başlayan sürüklemeyi pencere değil içerik kullanır (kutu sıralama).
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
                // Basılı tuşu, dışarıda bırakılmış gibi iptal et ki sürükleme tıklama sayılmasın.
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
    var userHid = false          // sen gizledin: kendiliğinden açılmaz
    var testDefaults = ""
    var askedWhileEmpty = false  // oturum yokken menüden açtın

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        // --reveal <pid>: karaktere tıklamanın yaptığını tek başına dener.
        if let i = args.firstIndex(of: "--reveal"), args.count > i + 1 {
            reveal(Int32(args[i + 1]), done: { print($0 ? "tam pencere açıldı" : "yalnızca uygulama açıldı")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) } })
            return
        }
        if args.contains("--login-on") {
            do { try SMAppService.mainApp.register() } catch { print("hata:", error.localizedDescription) }
            print("açılışta başlat:", SMAppService.mainApp.status == .enabled)
            exit(0)
        }
        let testing = args.contains("--selftest") || args.contains("--snapshot") || args.contains("--film") || args.contains("--eventtest")
            || args.contains("--stresstest") || args.contains("--resizetest") || args.contains("--loadtest")
        // Testler senin seçimlerini bozmasın diye ayrı ayar alanı kullanır.
        let testDomain = "local.ajanpaneli.test\(getpid())"
        Critter.plain = args.contains("--snapshot") || args.contains("--film")
        store = Store(testing ? UserDefaults(suiteName: testDomain)! : .standard)
        if testing && !args.contains("--eventtest") { store.compact = false; store.loadDemo() }
        testDefaults = testDomain

        let host = ClickThroughHost(rootView: PanelView(
            store: store, hide: { [weak self] in self?.hide() },
            // Düzen geçişinin içinde pencereye dokunma, bir sonraki turda boyutlandır.
            measured: { [weak self] s in DispatchQueue.main.async { self?.fit(s) } }))
        // NSHostingView'ın pencereye boyut kısıtı koyması AppKit'te sonsuz döngüye ve çökmeye yol açıyordu.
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
            // Son bıraktığın yer, hâlâ bir ekranın içindeyse
            if !testing, let s = store.defaults.string(forKey: "yer") {
                let p = NSPointFromString(s)
                if NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(.init(x: p.x - 40, y: p.y - 20)) }) { corner = p }
            }
            panel.setFrameTopLeftPoint(.init(x: corner.x - panel.frame.width, y: corner.y))
        }
        store.transition = { [weak self] change in self?.changeView(change) }
        panel.hasShadow = !store.compact
        panel.moved = { [weak self] in
            guard let self, !testing else { return }
            self.store.defaults.set(NSStringFromPoint(.init(x: self.panel.frame.maxX, y: self.panel.frame.maxY)), forKey: "yer")
        }

        if args.contains("--selftest") {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in self.panel.orderFrontRegardless(); self.selfTest() }
        } else if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in self.snapshots(args[i + 1]) }
        } else if args.contains("--stresstest") {
            stressTest()
        } else if let i = args.firstIndex(of: "--film"), args.count > i + 1 {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in self.film(args[i + 1]) }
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
        socket = EventSocket(path: dir.appendingPathComponent("olay.sock").path) { [weak self] e in
            self?.store.apply(e)
            self?.trace("olay \(e["hook_event_name"] ?? "?") \(e["tool_name"] ?? "") \((e["session_id"] as? String ?? "").prefix(8))")
        }
        store.open = { [weak self] a in reveal(a.pid, denied: { self?.explainPermission() }) }
        store.alert = { [weak self] a in self?.sound(a) }
        poller = Poller(store)
        poller?.start()
    }

    private var explained = false
    /// Terminal izni reddedildiyse nedenini bir kez anlat.
    func explainPermission() {
        guard !explained else { return }
        explained = true
        let a = NSAlert()
        a.messageText = "Doğru terminal penceresini açamıyorum"
        a.informativeText = "Sistem Ayarları > Gizlilik ve Güvenlik > Otomasyon bölümünde Ajan Paneli için Terminal'i aç."
        a.addButton(withTitle: "Ayarları Aç"); a.addButton(withTitle: "Şimdi Değil")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        }
    }

    /// Kısa süren (kendiliğinden kapanan) beklemelerde ses çıkarma; baktığın uygulamadaki bitişi de duyurma.
    func sound(_ a: Agent) {
        guard !store.defaults.bool(forKey: "sessiz") else { return }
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

    /// --trace: olay adlarını ve durumları (içerik olmadan) standart çıktıya yazar; sorun ararken kullanılır.
    func trace(_ what: String) {
        guard CommandLine.arguments.contains("--trace") else { return }
        let states = store.agents.map { "\($0.id.prefix(8))=\($0.status.label) sahibi=\(owner($0.pid)?.localizedName ?? "?")" }
        print(what, "->", states.joined(separator: ", "), "| panel görünür:", panel.isVisible)
        fflush(stdout)
    }

    private var fadeToken = 0
    /// Eski görünüm söner, pencere görünmezken tek adımda boyutlanır, yenisi belirir.
    func changeView(_ change: @escaping () -> Void) {
        guard panel.isVisible else { return change() }
        fadeToken += 1
        let token = fadeToken
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.08; panel.animator().alphaValue = 0 }) { [self] in
            change()
            // İçerik yeni boyutunu bir sonraki düzen turunda bildirir; onu bekle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                guard token == fadeToken else { return }
                NSAnimationContext.runAnimationGroup { $0.duration = 0.14; panel.animator().alphaValue = 1 }
            }
        }
    }

    /// Boyut değişince sağ üst köşe yerinde kalır.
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
    func hide() { userHid = true; askedWhileEmpty = false; panel.orderOut(nil) }
    /// Oturum varsa görünür, yoksa gizlenir.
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

    // MARK: Menü çubuğu

    func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let image = NSImage(size: .init(width: 20, height: 18), flipped: true) { _ in
            let c = 20.0 / 13
            for (r, color) in critterPixels(.klasik, .working, skin: Tint.turuncu.skin, t: 1, extras: false) {
                NSColor(color).setFill()
                NSRect(x: (r.minX - 1.5) * c, y: (r.minY - 3.8) * c, width: r.width * c, height: r.height * c).fill()
            }
            return true
        }
        item.button?.image = image
        item.button?.imagePosition = .imageLeft
        item.button?.toolTip = "Ajan Paneli"
        item.button?.target = self
        item.button?.action = #selector(statusClick)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        store.changed = { [weak self] in self?.refreshStatus() }
        refreshStatus()
    }

    func refreshStatus() {
        updateVisibility()
        trace("durum")
        statusItem?.button?.title = store.agents.contains { $0.status.needsYou } ? " !" : ""
    }

    @objc func statusClick() {
        guard NSApp.currentEvent?.type == .rightMouseUp else { return toggle() }
        let menu = NSMenu()
        for (title, action) in [(panel.isVisible ? "Paneli gizle" : "Paneli göster", #selector(toggle)),
                                ("Özelleştir", #selector(openCustomize)), ("Sesler", #selector(toggleSound)),
                                ("Mac'le birlikte başlat", #selector(toggleLogin)), ("Çık", #selector(quit))] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            if action == #selector(toggleSound) { item.state = store.defaults.bool(forKey: "sessiz") ? .off : .on }
            if action == #selector(toggleLogin) { item.state = SMAppService.mainApp.status == .enabled ? .on : .off }
        }
        if let b = statusItem?.button { menu.popUp(positioning: nil, at: .init(x: 0, y: b.bounds.maxY + 4), in: b) }
    }
    @objc func toggle() { panel.isVisible ? hide() : show() }
    @objc func toggleSound() { store.defaults.set(!store.defaults.bool(forKey: "sessiz"), forKey: "sessiz") }
    @objc func toggleLogin() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSSound.beep() }
    }
    @objc func openCustomize() { store.customize(nil); show() }
    @objc func quit() { NSApp.terminate(nil) }

    // MARK: Test ve önizleme

    func wait(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }

    /// --selftest: tıklama, pencere taşıma, kutu sıralama ve özelleştirmeyi yapay fare olaylarıyla dener.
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
            let label = compact ? "küçük" : "büyük", before = opened
            click(p)
            let after = opened
            check("\(label): tıklama", after == before + 1)
            check("\(label): pencere taşıma", drag(p, -100, -60) == .init(x: -100, y: -60))
            check("\(label): taşıma tıklama sayılmadı", opened == after)
        }
        store.compact = false; store.editing = true; wait(0.6)
        let h = panel.frame.height, first = NSPoint(x: 70, y: h - 130), ids = store.agents.map(\.id)
        let moved = drag(first, 248, 0)
        check("düzenleme: kutu 1. sıradan 3. sıraya geçti", store.agents.map(\.id) == [ids[1], ids[2], ids[0]] + ids[3...])
        check("düzenleme: pencere yerinde kaldı", moved == .zero)
        check("düzenleme: başlıktan pencere taşıma", drag(.init(x: 150, y: h - 24), -40, -20) == .init(x: -40, y: -20))
        click(first)
        check("düzenleme: tıklayınca özelleştirme açıldı", store.selected == store.agents[0].id)
        store.selected = nil
        let a = store.agents.first { $0.project == "api-sunucu" }!
        store.setTint(.mor, a); store.setKind(.robot, a)
        let same = store.agents.filter { $0.project == a.project }
        check("renk projedeki tüm ajanlara geçti", same.count == 2 && same.allSatisfy { store.tint($0) == .mor })
        check("karakter yalnızca o ajanda değişti", same.filter { store.kind($0) == .robot }.count == 1)
        let again = Store(UserDefaults(suiteName: testDefaults)!)
        again.merge(ids.map { ["sessionId": $0, "cwd": "/x/" + $0.split(separator: "/")[0], "status": "idle"] }, polledAt: Date())
        check("seçimler ve sıra yeniden açılınca hatırlandı", again.agents.map(\.id) == store.agents.map(\.id)
              && again.tint(a) == .mor && again.kind(a) == .robot)
        finish()
    }

    func check(_ name: String, _ ok: Bool) { print(ok ? "GEÇTİ " : "KALDI ", name) }
    func finish() -> Never { UserDefaults.standard.removePersistentDomain(forName: testDefaults); exit(0) }

    /// --stresstest: oturum sayısını, görünümü ve görünürlüğü 12 sn boyunca hızla değiştirir (çökme arar).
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
            if n >= 400 { check("400 hızlı değişiklik çökmeden geçti", true); finish() }
        }
    }

    /// --resizetest: fareyle üzerine gelmek ve büyütüp küçültmek pencereyi oynatmamalı.
    func resizeTest() {
        panel.orderFrontRegardless()
        var frames: [NSRect] = []
        // Hızlı art arda basış da takılı kalmamalı
        for _ in 0..<5 { store.setCompact(!store.compact); wait(0.03) }
        wait(0.6)
        check("hızlı art arda basışta panel görünür kaldı", panel.alphaValue == 1)
        let watch = [NSWindow.didResizeNotification, NSWindow.didMoveNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: panel, queue: nil) { [self] _ in frames.append(panel.frame) }
        }
        let all = store.agents
        for n in [1, 2, 6] {
            store.compact = true
            store.agents = Array(all.prefix(n)); wait(0.4)
            frames = []
            for a in store.agents + store.agents { store.hovered = a.id; wait(0.08); store.hovered = nil; wait(0.08) }
            check("\(n) ajan: üzerine gelince pencere oynamadı (\(frames.count) değişim)", frames.isEmpty)
        }
        let corner = NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)
        for i in 1...6 {
            frames = []
            switchView(!store.compact); wait(0.5)
            let sizes = Set(frames.map { NSStringFromSize($0.size) })
            check("geçiş \(i): tek adımda boyutlandı (\(sizes.count)), köşe sabit",
                  sizes.count == 1 && panel.frame.maxX == corner.x && panel.frame.maxY == corner.y && panel.alphaValue == 1)
        }
        watch.forEach(NotificationCenter.default.removeObserver)
        finish()
    }
    func switchView(_ compact: Bool) { store.setCompact(compact) }

    /// --loadtest: 6 ajanla iki görünümün işlemci kullanımını ölçer.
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
                    print(compact ? "küçük" : "büyük", "işlemci: %", (cpu() - a) / 5 * 100)
                    then()
                }
            }
        }
        measure(true) { measure(false) { self.finish() } }
    }

    /// --eventtest: hook olaylarını gerçek soketten, liste çıktısını örnek veriyle geçirir.
    func eventTest() {
        let path = NSTemporaryDirectory() + "ajan\(getpid()).sock"
        var received = 0
        socket = EventSocket(path: path) { [weak self] e in self?.store.apply(e); received += 1 }
        check("soket açıldı", socket != nil)
        var alerts: [Status] = []
        store.alert = { alerts.append($0.status) }
        func hook(_ event: String, _ id: String = "s1", _ more: [String: Any] = [:]) {
            var e: [String: Any] = ["session_id": id, "hook_event_name": event, "cwd": "/x/proje"]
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
            if received < target { check("olay ulaştı: \(event)", false) }
        }
        func list(_ items: [(String, String)], late: Double = 5) {
            store.merge(items.map { ["sessionId": $0.0, "cwd": "/x/proje", "name": "ad-" + $0.0, "status": $0.1] },
                        polledAt: Date().addingTimeInterval(late))
        }
        func s(_ id: String = "s1") -> Status? { store.agents.first { $0.id == id }?.status }
        let bash: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "npm test"]]

        hook("SessionStart")
        check("listede olmayan oturum gösterilmez", store.agents.isEmpty)
        list([("s1", "idle"), ("s2", "busy")])
        check("liste: açık oturumlar geldi", s() == .idle && s("s2") == .working && store.agents[0].name == "ad-s1")
        check("aynı projede farklı karakter, aynı renk", store.kind(store.agents[0]) != store.kind(store.agents[1])
              && store.tint(store.agents[0]) == store.tint(store.agents[1]))
        hook("UserPromptSubmit"); check("istek -> çalışıyor", s() == .working)
        list([("s1", "idle"), ("s2", "busy")], late: 0)
        check("bayat liste yeni olayı ezmez", s() == .working)
        hook("PreToolUse", "s1", bash); hook("PermissionRequest", "s1", bash)
        check("izin -> bekliyor", s() == .waiting && store.agents[0].detail == "İzin istiyor: npm test")
        hook("PostToolUse", "s1", ["agent_id": "alt", "tool_name": "Read"])
        check("başka alt ajan beklemeyi kapatmaz", s() == .waiting)
        list([("s1", "busy"), ("s2", "busy")])
        check("masaüstü: 'busy' beklemeyi kapatmaz", s() == .waiting)
        list([("s1", "waiting"), ("s2", "busy")]); list([("s1", "busy"), ("s2", "busy")])
        check("terminal: izin verilince çalışıyor", s() == .working)
        hook("PermissionRequest", "s1", bash); hook("PostToolUse", "s1", bash)
        check("izinli iş bitince çalışıyor", s() == .working)
        hook("SubagentStart", "s1", ["agent_id": "alt"]); check("alt ajan sayıldı", store.agents[0].subagents.count == 1)
        hook("Stop"); check("bitti", s() == .done)
        hook("PreToolUse", "s1", ["agent_id": "alt", "tool_name": "Read"]); check("arkadaki alt ajan bitişi bozmaz", s() == .done)
        hook("SubagentStop", "s1", ["agent_id": "alt"]); check("alt ajan düştü", store.agents[0].subagents.isEmpty)
        store.activate("s1"); check("tıklayınca görüldü", s() == .idle)
        hook("PreToolUse", "s1", ["tool_name": "AskUserQuestion"]); check("soru -> bekliyor", s() == .waiting)
        hook("StopFailure"); check("API hatası", s() == .failed)
        hook("UserPromptSubmit"); hook("Interrupt"); check("durdurma -> boşta", s() == .idle)
        list([("s1", "idle"), ("s2", "idle")]); check("kaçan bitiş listeden düzeldi", s("s2") == .done)
        hook("SessionEnd"); check("kapanan oturum gitti", s() == nil)
        list([("s1", "idle"), ("s2", "idle")]); check("kapanan oturum geri belirmedi", s() == nil && s("s2") != nil)
        list([]); check("hepsi kapandı", store.agents.isEmpty)
        hook("Stop", "s3", ["last_assistant_message": String(repeating: "x", count: 1_000_000)])
        list([("s3", "idle")]); check("1 MB'lık olay geçti", s("s3") == .done)
        print("uyarılar:", alerts.map(\.label))
        unlink(path)
        finish()
    }

    /// Görünümün 2x çözünürlükte görüntüsü.
    func capture() -> NSBitmapImageRep? {
        let b = host.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = b.size
        host.cacheDisplay(in: b, to: rep)
        return rep
    }

    /// --film <klasör>: tanıtım animasyonunun kareleri (12 kare/sn).
    func film(_ dir: String) {
        wait(0.6)
        for i in 0..<86 {
            Critter.plainTime = Double(i) / 12
            if i == 30 { store.agents[2].status = .waiting; store.agents[2].since = Date(); store.agents[2].activity = "İzin istiyor: git push" }
            if i == 58 { store.agents[1].status = .done; store.agents[1].since = Date() }
            store.objectWillChange.send()
            wait(0.03)
            try? capture()?.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir + String(format: "/kare-%03d.png", i)))
        }
        finish()
    }

    func snapshots(_ dir: String) {
        func save(_ name: String) {
            wait(0.7)
            try? capture()?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
        }
        for (i, k) in [Kind.klasik, .kedi, .tavsan, .ayi, .robot, .hayalet].enumerated() { store.setKind(k, store.agents[i]) }
        save("panel.png")
        store.editing = true; save("duzenle.png")
        store.selected = store.agents[1].id; save("ozellestir.png")
        store.editing = false; store.selected = nil; store.compact = true
        store.hovered = store.agents[1].id; save("mini.png")
        store.compact = false; store.agents = []; save("bos.png")
        finish()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
