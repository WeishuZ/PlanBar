import Foundation

// MARK: - Universal Linear-Style Study Plan Schema (Shared across GUI + MCP + CLI)

public struct StudyPlan: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var milestones: [MilestoneItem]

    public init(id: String, title: String, milestones: [MilestoneItem]) {
        self.id = id
        self.title = title
        self.milestones = milestones
    }
}

public struct ResourceLink: Codable, Identifiable, Hashable, Sendable {
    public var id: String { url + title }
    public var title: String
    public var url: String
    public var kind: String? // "course" | "github" | "code" | "docs"

    public init(title: String, url: String, kind: String? = nil) {
        self.title = title
        self.url = url
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
        case title, url, kind
    }
}

public struct SubtaskItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var minutes: Int?

    public init(id: String, title: String, minutes: Int? = nil) {
        self.id = id
        self.title = title
        self.minutes = minutes
    }
}

public struct MilestoneItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var phase: String?
    public var tag: String?
    public var subtitle: String?
    public var summary: String?
    public var url: String?
    public var links: [ResourceLink]?
    public var subtasks: [SubtaskItem]?

    public init(
        id: String,
        title: String,
        phase: String? = nil,
        tag: String? = nil,
        subtitle: String? = nil,
        summary: String? = nil,
        url: String? = nil,
        links: [ResourceLink]? = nil,
        subtasks: [SubtaskItem]? = nil
    ) {
        self.id = id
        self.title = title
        self.phase = phase
        self.tag = tag
        self.subtitle = subtitle
        self.summary = summary
        self.url = url
        self.links = links
        self.subtasks = subtasks
    }

    public var resolvedLinks: [ResourceLink] {
        var result = links ?? []
        if let url, !url.isEmpty, !result.contains(where: { $0.url == url }) {
            result.insert(ResourceLink(title: url, url: url, kind: "docs"), at: 0)
        }
        return result
    }

    public var resolvedSubtasks: [SubtaskItem] {
        subtasks ?? []
    }
}

public struct StudySession: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var date: String // YYYY-MM-DD
    public var timestamp: Date
    public var planId: String
    public var milestoneId: String?
    public var milestoneTitle: String
    public var tag: String?
    public var minutes: Int

    public init(
        id: String,
        date: String,
        timestamp: Date,
        planId: String,
        milestoneId: String?,
        milestoneTitle: String,
        tag: String?,
        minutes: Int
    ) {
        self.id = id
        self.date = date
        self.timestamp = timestamp
        self.planId = planId
        self.milestoneId = milestoneId
        self.milestoneTitle = milestoneTitle
        self.tag = tag
        self.minutes = minutes
    }
}

public struct LocalProgress: Codable, Equatable, Sendable {
    public var activePlanId: String = ""
    public var focusMinutes: Int = 25
    public var completedByPlan: [String: [String]] = [:]
    public var completedSubtasksByPlan: [String: [String]] = [:]
    public var customSubtasksByPlan: [String: [String: [SubtaskItem]]] = [:]
    public var notesByPlan: [String: [String: String]] = [:]
    public var selectedMilestoneByPlan: [String: String] = [:]
    public var sessions: [StudySession] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activePlanId = try c.decodeIfPresent(String.self, forKey: .activePlanId) ?? ""
        focusMinutes = max(5, min(120, try c.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? 25))
        completedByPlan = try c.decodeIfPresent([String: [String]].self, forKey: .completedByPlan) ?? [:]
        completedSubtasksByPlan = try c.decodeIfPresent([String: [String]].self, forKey: .completedSubtasksByPlan) ?? [:]
        customSubtasksByPlan = try c.decodeIfPresent([String: [String: [SubtaskItem]]].self, forKey: .customSubtasksByPlan) ?? [:]
        notesByPlan = try c.decodeIfPresent([String: [String: String]].self, forKey: .notesByPlan) ?? [:]
        selectedMilestoneByPlan = try c.decodeIfPresent([String: String].self, forKey: .selectedMilestoneByPlan) ?? [:]
        sessions = try c.decodeIfPresent([StudySession].self, forKey: .sessions) ?? []
    }
}

// MARK: - Strict Schema Validator (Returns Actionable Field-Level Diagnostics for Agents)

public struct PlanValidationResult: Codable, Sendable {
    public let valid: Bool
    public let errors: [String]
    public let warnings: [String]
    public let summary: String

    public init(valid: Bool, errors: [String], warnings: [String], summary: String) {
        self.valid = valid
        self.errors = errors
        self.warnings = warnings
        self.summary = summary
    }
}

public enum PlanValidator {
    private static let idRegex = try! NSRegularExpression(pattern: #"^[a-z0-9][a-z0-9_-]{0,63}$"#)

    public static func validate(_ plan: StudyPlan) -> PlanValidationResult {
        var errors: [String] = []
        var warnings: [String] = []

        let trimmedId = plan.id.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedId.isEmpty {
            errors.append("id: must be a non-empty slug (e.g. 'mit-6-5840')")
        } else if idRegex.firstMatch(in: trimmedId, range: NSRange(trimmedId.startIndex..., in: trimmedId)) == nil {
            errors.append("id '\(plan.id)': must match ^[a-z0-9][a-z0-9_-]{0,63}$ (lowercase letters, digits, '-' or '_')")
        }

        if plan.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("title: must be non-empty")
        }

        if plan.milestones.isEmpty {
            errors.append("milestones: must contain at least 1 milestone")
        }

        var seenMilestoneIds = Set<String>()
        var seenSubtaskIds = Set<String>()

        for (mi, m) in plan.milestones.enumerated() {
            let prefix = "milestones[\(mi)]"
            let mId = m.id.trimmingCharacters(in: .whitespacesAndNewlines)
            if mId.isEmpty {
                errors.append("\(prefix).id: must be non-empty")
            } else if !seenMilestoneIds.insert(mId).inserted {
                errors.append("\(prefix).id: duplicate milestone id '\(mId)'")
            }

            if m.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(prefix).title: must be non-empty")
            }

            for (li, link) in m.resolvedLinks.enumerated() {
                if link.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    errors.append("\(prefix).links[\(li)].title: must be non-empty")
                }
                if !isValidWebURL(link.url) {
                    errors.append("\(prefix).links[\(li)].url: invalid URL '\(link.url)' (must start with http:// or https://)")
                }
            }

            for (si, sub) in m.resolvedSubtasks.enumerated() {
                let sId = sub.id.trimmingCharacters(in: .whitespacesAndNewlines)
                if sId.isEmpty {
                    errors.append("\(prefix).subtasks[\(si)].id: must be non-empty")
                } else if !seenSubtaskIds.insert(sId).inserted {
                    errors.append("\(prefix).subtasks[\(si)].id: duplicate subtask id '\(sId)'")
                }
                if sub.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    errors.append("\(prefix).subtasks[\(si)].title: must be non-empty")
                }
                if let mins = sub.minutes, (mins < 1 || mins > 600) {
                    errors.append("\(prefix).subtasks[\(si)].minutes: \(mins) out of valid range 1...600")
                }
            }

            if (m.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                warnings.append("\(prefix) ('\(m.title)'): missing summary description (recommended for main desktop view)")
            }
        }

        let totalSubtasks = plan.milestones.reduce(0) { $0 + $1.resolvedSubtasks.count }
        let totalLinks = plan.milestones.reduce(0) { $0 + $1.resolvedLinks.count }
        let summary = errors.isEmpty
            ? "Valid StudyPlan '\(plan.title)' (\(plan.milestones.count) milestones, \(totalSubtasks) subtasks, \(totalLinks) links)"
            : "Validation failed with \(errors.count) error(s)"

        return PlanValidationResult(
            valid: errors.isEmpty,
            errors: errors,
            warnings: warnings,
            summary: summary
        )
    }

    public static func isValidWebURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        return true
    }
}

// MARK: - Native macOS Distributed IPC Bus (Agent -> Running PlanBar.app Live Hot-Reload)

public enum PlanBarIPC {
    public static let dataChangedNotification = Notification.Name("app.planbar.dataDidChange")
    public static let focusCommandNotification = Notification.Name("app.planbar.focusCommand")

    public static func notifyDataChanged(planId: String? = nil, milestoneId: String? = nil) {
        var info: [String: String] = [:]
        if let planId { info["planId"] = planId }
        if let milestoneId { info["milestoneId"] = milestoneId }
        DistributedNotificationCenter.default().postNotificationName(
            dataChangedNotification,
            object: nil,
            userInfo: info,
            deliverImmediately: true
        )
    }

    public static func sendFocusCommand(action: String, planId: String? = nil, milestoneId: String? = nil) {
        var info: [String: String] = ["action": action]
        if let planId { info["planId"] = planId }
        if let milestoneId { info["milestoneId"] = milestoneId }
        DistributedNotificationCenter.default().postNotificationName(
            focusCommandNotification,
            object: nil,
            userInfo: info,
            deliverImmediately: true
        )
    }
}

// MARK: - Pure Local Persistence + JSON / Markdown Plan Store

public final class LocalPlanStore: @unchecked Sendable {
    public let baseDir: URL
    public let plansDir: URL
    public let progressURL: URL

    public init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.baseDir = appSupport.appendingPathComponent("PlanBar", isDirectory: true)
        self.plansDir = baseDir.appendingPathComponent("plans", isDirectory: true)
        self.progressURL = baseDir.appendingPathComponent("progress.json")
        try? FileManager.default.createDirectory(at: plansDir, withIntermediateDirectories: true)
    }

    public func loadAllPlans() -> [StudyPlan] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: plansDir,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }

        let decoder = JSONDecoder()
        var loaded: [StudyPlan] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            if ext == "json",
               let data = try? Data(contentsOf: url),
               let plan = try? decoder.decode(StudyPlan.self, from: data),
               !plan.milestones.isEmpty {
                loaded.append(plan)
            } else if (ext == "md" || ext == "markdown" || ext == "txt"),
                      let text = try? String(contentsOf: url, encoding: .utf8),
                      let plan = try? parseMarkdownPlan(text, fallbackName: url.deletingPathExtension().lastPathComponent) {
                loaded.append(plan)
            }
        }

        return loaded.sorted { a, b in
            a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    public func loadPlan(id: String) -> StudyPlan? {
        loadAllPlans().first { $0.id == id }
    }

    public func savePlan(_ plan: StudyPlan) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let outData = try encoder.encode(plan)
        let dest = plansDir.appendingPathComponent("\(plan.id).json")
        try outData.write(to: dest, options: .atomic)
    }

    public func deletePlan(id: String) throws {
        let dest = plansDir.appendingPathComponent("\(id).json")
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
    }

    public func importPlanFile(from url: URL) throws -> StudyPlan {
        let ext = url.pathExtension.lowercased()
        let plan: StudyPlan
        if ext == "json" {
            let data = try Data(contentsOf: url)
            plan = try JSONDecoder().decode(StudyPlan.self, from: data)
        } else {
            let text = try String(contentsOf: url, encoding: .utf8)
            plan = try parseMarkdownPlan(text, fallbackName: url.deletingPathExtension().lastPathComponent)
        }
        let check = PlanValidator.validate(plan)
        guard check.valid else {
            throw NSError(
                domain: "PlanBar",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: check.errors.joined(separator: "; ")]
            )
        }
        try savePlan(plan)
        return plan
    }

    public func loadProgress() -> LocalProgress {
        guard let data = try? Data(contentsOf: progressURL),
              let progress = try? JSONDecoder().decode(LocalProgress.self, from: data) else {
            return LocalProgress()
        }
        return progress
    }

    public func saveProgress(_ progress: LocalProgress) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(progress) {
            try? data.write(to: progressURL, options: .atomic)
        }
    }

    public func parseMarkdownPlan(_ text: String, fallbackName: String) throws -> StudyPlan {
        var title = fallbackName
        var currentPhase: String? = nil
        var items: [MilestoneItem] = []
        let slug = Self.slugify(fallbackName)

        for rawLine in text.components(separatedBy: .newlines) {
            let indent = rawLine.prefix { $0 == " " || $0 == "\t" }.count
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("# ") {
                let candidate = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty { title = candidate }
            } else if line.hasPrefix("## ") {
                let phase = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if !phase.isEmpty { currentPhase = phase }
            } else if indent >= 2, !items.isEmpty {
                let lastIdx = items.count - 1
                let cleanedBullet = stripBulletPrefix(line)

                if let link = extractMarkdownLink(from: cleanedBullet) {
                    var links = items[lastIdx].links ?? []
                    links.append(link)
                    items[lastIdx].links = links
                } else if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") || line.hasPrefix("- ") {
                    let (subTitle, mins) = extractDuration(from: cleanedBullet)
                    if !subTitle.isEmpty {
                        var subs = items[lastIdx].subtasks ?? []
                        subs.append(
                            SubtaskItem(
                                id: "\(items[lastIdx].id)-s\(subs.count + 1)",
                                title: subTitle,
                                minutes: mins
                            )
                        )
                        items[lastIdx].subtasks = subs
                    }
                } else {
                    let existing = items[lastIdx].summary ?? ""
                    items[lastIdx].summary = existing.isEmpty ? line : "\(existing)\n\(line)"
                }
            } else if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") || line.hasPrefix("- ") {
                let body = stripBulletPrefix(line)
                guard !body.isEmpty else { continue }
                items.append(
                    MilestoneItem(
                        id: "\(slug)-m\(items.count + 1)",
                        title: body,
                        phase: currentPhase
                    )
                )
            }
        }

        return StudyPlan(id: Self.slugify(title), title: title, milestones: items)
    }

    private func stripBulletPrefix(_ line: String) -> String {
        for prefix in ["- [ ] ", "- [x] ", "- [X] ", "- ", "* "] where line.hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    private func extractMarkdownLink(from text: String) -> ResourceLink? {
        let mdPattern = #"^\[([^\]]+)\]\((https?://[^\s\)]+)\)$"#
        if let regex = try? NSRegularExpression(pattern: mdPattern),
           let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let tRange = Range(m.range(at: 1), in: text),
           let uRange = Range(m.range(at: 2), in: text) {
            return ResourceLink(title: String(text[tRange]), url: String(text[uRange]), kind: "docs")
        }
        if text.hasPrefix("http://") || text.hasPrefix("https://") {
            return ResourceLink(title: text, url: text, kind: "docs")
        }
        return nil
    }

    private func extractDuration(from text: String) -> (String, Int?) {
        let pattern = #"\((\d{1,3})\s*(?:m|min|分钟)\)\s*$"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let numRange = Range(match.range(at: 1), in: text),
           let fullRange = Range(match.range(at: 0), in: text),
           let mins = Int(text[numRange]) {
            let cleaned = text.replacingCharacters(in: fullRange, with: "").trimmingCharacters(in: .whitespaces)
            return (cleaned, mins)
        }
        return (text, nil)
    }

    public static func slugify(_ raw: String) -> String {
        let mapped = raw.lowercased().map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "-" }
        let collapsed = String(mapped).replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "plan-\(Int(Date().timeIntervalSince1970) % 10000)" : String(trimmed.prefix(28))
    }
}

// MARK: - Date Formatting Helpers

public enum DateUtil {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static func dateKey(_ date: Date = Date()) -> String {
        formatter.string(from: date)
    }

    public static func addDays(_ key: String, _ delta: Int) -> String {
        guard let dt = formatter.date(from: key),
              let next = Calendar(identifier: .gregorian).date(byAdding: .day, value: delta, to: dt) else {
            return key
        }
        return formatter.string(from: next)
    }

    public static func startOfWeekKey(_ key: String = dateKey()) -> String {
        guard let dt = formatter.date(from: key) else { return key }
        let cal = Calendar(identifier: .gregorian)
        let wd = cal.component(.weekday, from: dt)
        let offset = wd == 1 ? -6 : (2 - wd)
        guard let monday = cal.date(byAdding: .day, value: offset, to: dt) else { return key }
        return formatter.string(from: monday)
    }

    public static func formatClock(_ totalSeconds: Int) -> String {
        let s = max(0, totalSeconds)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    public static func formatDuration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}
