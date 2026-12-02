import Foundation
import PlanBarCore

// MARK: - Native Agent-Native MCP Server (JSON-RPC 2.0 over stdio) + CLI Dual-Mode Binary

@main
struct PlanBarMCPMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let first = args.first, !first.hasPrefix("--stdio") {
            runCLI(args: args)
        } else {
            runMCPStdioServer()
        }
    }

    // MARK: - CLI Subcommands (For Shell-Native Agents & Direct Terminal Use)

    private static func runCLI(args: [String]) {
        let store = LocalPlanStore()
        let cmd = args[0]

        switch cmd {
        case "help", "-h", "--help":
            print("""
            planbar-mcp — Agent-Native MCP Server & CLI for PlanBar.app

            MCP Server Mode (default, no args):
              planbar-mcp                         Start JSON-RPC 2.0 MCP server on stdio

            CLI Mode:
              planbar-mcp list                    List all installed Study Plans
              planbar-mcp status                  Show study time overview & active milestone
              planbar-mcp schema                  Print the StudyPlan JSON schema & example
              planbar-mcp validate <file>         Validate a .json or .md Study Plan file
              planbar-mcp import <file> [--activate]
                                                  Validate, install, and live-reload in PlanBar.app
              planbar-mcp focus <milestoneId> [--plan <planId>]
                                                  Switch to milestone & start 25m focus in PlanBar.app
            """)

        case "list":
            let plans = store.loadAllPlans()
            let progress = store.loadProgress()
            let output: [[String: Any]] = plans.map { p in
                let done = Set(progress.completedByPlan[p.id] ?? [])
                return [
                    "id": p.id,
                    "title": p.title,
                    "active": p.id == progress.activePlanId,
                    "completedMilestones": p.milestones.filter { done.contains($0.id) }.count,
                    "totalMilestones": p.milestones.count
                ]
            }
            printJSON(output)

        case "status":
            let result = ToolRouter(store: store).handleTool(name: "get_study_overview", arguments: [:])
            print(result.text)

        case "schema":
            let result = ToolRouter(store: store).handleTool(name: "get_plan_schema", arguments: [:])
            print(result.text)

        case "validate":
            guard args.count >= 2 else {
                fputs("Usage: planbar-mcp validate <file.json|file.md>\n", stderr)
                exit(1)
            }
            let url = URL(fileURLWithPath: args[1])
            do {
                let plan = try loadPlanWithoutSaving(url: url, store: store)
                let res = PlanValidator.validate(plan)
                printCodable(res)
                exit(res.valid ? 0 : 2)
            } catch {
                printJSON(["valid": false, "errors": [error.localizedDescription]])
                exit(2)
            }

        case "import":
            guard args.count >= 2 else {
                fputs("Usage: planbar-mcp import <file.json|file.md> [--activate]\n", stderr)
                exit(1)
            }
            let url = URL(fileURLWithPath: args[1])
            let activate = args.contains("--activate")
            do {
                let plan = try loadPlanWithoutSaving(url: url, store: store)
                let check = PlanValidator.validate(plan)
                guard check.valid else {
                    printCodable(check)
                    exit(2)
                }
                try store.savePlan(plan)
                if activate {
                    var prog = store.loadProgress()
                    prog.activePlanId = plan.id
                    if let first = plan.milestones.first {
                        prog.selectedMilestoneByPlan[plan.id] = first.id
                    }
                    store.saveProgress(prog)
                }
                PlanBarIPC.notifyDataChanged(planId: plan.id)
                printJSON([
                    "ok": true,
                    "planId": plan.id,
                    "title": plan.title,
                    "milestones": plan.milestones.count,
                    "activated": activate,
                    "summary": check.summary
                ])
            } catch {
                printJSON(["ok": false, "error": error.localizedDescription])
                exit(1)
            }

        case "focus":
            guard args.count >= 2 else {
                fputs("Usage: planbar-mcp focus <milestoneId> [--plan <planId>]\n", stderr)
                exit(1)
            }
            let milestoneId = args[1]
            var planId: String? = nil
            if let idx = args.firstIndex(of: "--plan"), idx + 1 < args.count {
                planId = args[idx + 1]
            }
            let result = ToolRouter(store: store).handleTool(
                name: "control_focus",
                arguments: [
                    "action": "start_focus",
                    "milestoneId": milestoneId,
                    "planId": planId as Any
                ]
            )
            print(result.text)
            exit(result.isError ? 1 : 0)

        default:
            fputs("Unknown command '\(cmd)'. Run 'planbar-mcp --help'.\n", stderr)
            exit(1)
        }
    }

    private static func loadPlanWithoutSaving(url: URL, store: LocalPlanStore) throws -> StudyPlan {
        if url.pathExtension.lowercased() == "json" {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(StudyPlan.self, from: data)
        } else {
            let text = try String(contentsOf: url, encoding: .utf8)
            return try store.parseMarkdownPlan(text, fallbackName: url.deletingPathExtension().lastPathComponent)
        }
    }

    // MARK: - Spec-Compliant MCP JSON-RPC 2.0 Stdio Loop

    private static func runMCPStdioServer() {
        let router = ToolRouter(store: LocalPlanStore())

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            guard let data = trimmed.data(using: .utf8),
                  let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                writeMCPResponse([
                    "jsonrpc": "2.0",
                    "id": NSNull(),
                    "error": ["code": -32700, "message": "Parse error: invalid JSON"]
                ])
                continue
            }

            let method = req["method"] as? String ?? ""
            let id = req["id"]
            let params = req["params"] as? [String: Any] ?? [:]

            // Notifications have no id -> no response required
            if id == nil {
                continue
            }
            let responseId = id!

            switch method {
            case "initialize":
                let clientVersion = (params["protocolVersion"] as? String) ?? "2024-11-05"
                writeMCPResponse([
                    "jsonrpc": "2.0",
                    "id": responseId,
                    "result": [
                        "protocolVersion": clientVersion,
                        "capabilities": [
                            "tools": ["listChanged": false]
                        ],
                        "serverInfo": [
                            "name": "planbar-mcp",
                            "version": "1.0.0"
                        ]
                    ]
                ])

            case "ping":
                writeMCPResponse([
                    "jsonrpc": "2.0",
                    "id": responseId,
                    "result": [:]
                ])

            case "tools/list":
                writeMCPResponse([
                    "jsonrpc": "2.0",
                    "id": responseId,
                    "result": [
                        "tools": router.toolDefinitions()
                    ]
                ])

            case "tools/call":
                let toolName = params["name"] as? String ?? ""
                let toolArgs = params["arguments"] as? [String: Any] ?? [:]
                let toolResult = router.handleTool(name: toolName, arguments: toolArgs)
                writeMCPResponse([
                    "jsonrpc": "2.0",
                    "id": responseId,
                    "result": [
                        "content": [
                            [
                                "type": "text",
                                "text": toolResult.text
                            ]
                        ],
                        "isError": toolResult.isError
                    ]
                ])

            default:
                writeMCPResponse([
                    "jsonrpc": "2.0",
                    "id": responseId,
                    "error": [
                        "code": -32601,
                        "message": "Method not found: \(method)"
                    ]
                ])
            }
        }
    }

    private static func writeMCPResponse(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return
        }
        FileHandle.standardOutput.write(Data((str + "\n").utf8))
    }

    private static func printJSON(_ obj: Any) {
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }

    private static func printCodable<T: Encodable>(_ value: T) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(value), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }
}

// MARK: - MCP Tool Definitions & Handlers

struct ToolOutput {
    let text: String
    let isError: Bool
}

struct ToolRouter {
    let store: LocalPlanStore

    func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "get_plan_schema",
                "description": "Return the exact StudyPlan JSON schema, validation rules, and a minimal example. Call this first when creating a new study plan so validation passes on the first try.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:]
                ]
            ],
            [
                "name": "list_plans",
                "description": "List all local study plans installed in PlanBar.app along with completion counts and which plan is currently active.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:]
                ]
            ],
            [
                "name": "get_plan",
                "description": "Read a specific study plan's milestones, descriptions, links, subtasks, completion state, real focused minutes per milestone, Today queue pinning, and local user notes.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to currently active plan if omitted)"]
                    ]
                ]
            ],
            [
                "name": "validate_study_plan",
                "description": "Strictly validate a StudyPlan JSON object without saving it. Returns exact field-level errors and warnings so the agent can self-correct before upserting.",
                "inputSchema": [
                    "type": "object",
                    "required": ["plan"],
                    "properties": [
                        "plan": ["type": "object", "description": "StudyPlan object matching get_plan_schema"]
                    ]
                ]
            ],
            [
                "name": "upsert_study_plan",
                "description": "Validate and install (or update) a StudyPlan directly into PlanBar.app. Accepts either a structured JSON `plan` object or a `markdown` checklist string. Automatically hot-reloads the running PlanBar.app UI with zero manual import.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "plan": ["type": "object", "description": "Structured StudyPlan JSON object (id, title, milestones[])"],
                        "markdown": ["type": "string", "description": "Alternative: Markdown checklist with # Title, ## Phase, - [ ] Milestone, indented subtasks & [label](url) links"],
                        "activate": ["type": "boolean", "description": "If true (default), switch PlanBar.app to this plan immediately"]
                    ]
                ]
            ],
            [
                "name": "delete_plan",
                "description": "Permanently delete a study plan and clean up its local progress state, then hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["planId"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID to delete"]
                    ]
                ]
            ],
            [
                "name": "add_milestone",
                "description": "Atomically add a single milestone to an existing plan without rewriting the whole plan JSON.",
                "inputSchema": [
                    "type": "object",
                    "required": ["title"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "id": ["type": "string", "description": "Optional unique milestone ID (auto-generated if omitted)"],
                        "title": ["type": "string", "description": "Milestone title"],
                        "phase": ["type": "string"],
                        "tag": ["type": "string"],
                        "subtitle": ["type": "string"],
                        "summary": ["type": "string"],
                        "insertAt": ["type": "integer", "description": "Optional 0-based index to insert at (appends if omitted)"]
                    ]
                ]
            ],
            [
                "name": "update_milestone",
                "description": "Atomically update fields (title, phase, tag, subtitle, summary) of a single milestone and hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Target milestone ID"],
                        "title": ["type": "string"],
                        "phase": ["type": "string"],
                        "tag": ["type": "string"],
                        "subtitle": ["type": "string"],
                        "summary": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "delete_milestone",
                "description": "Atomically delete a single milestone from a plan (and clean its subtasks/notes) without rewriting the whole plan, then hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Milestone ID to delete"]
                    ]
                ]
            ],
            [
                "name": "add_subtasks",
                "description": "Append one or more atomic subtasks (recommended 15-30m steps) to an existing milestone and hot-reload PlanBar.app live.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId", "subtasks"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Target milestone ID"],
                        "subtasks": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "required": ["title"],
                                "properties": [
                                    "id": ["type": "string"],
                                    "title": ["type": "string"],
                                    "minutes": ["type": "integer"]
                                ]
                            ]
                        ]
                    ]
                ]
            ],
            [
                "name": "update_subtask",
                "description": "Atomically edit a subtask's title or estimated minutes and hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId", "subtaskId"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Parent milestone ID"],
                        "subtaskId": ["type": "string", "description": "Subtask ID to update"],
                        "title": ["type": "string"],
                        "minutes": ["type": "integer"]
                    ]
                ]
            ],
            [
                "name": "delete_subtask",
                "description": "Atomically delete any subtask (plan-defined or user-added) from a milestone and hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId", "subtaskId"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Parent milestone ID"],
                        "subtaskId": ["type": "string", "description": "Subtask ID to delete"]
                    ]
                ]
            ],
            [
                "name": "add_links",
                "description": "Attach validated HTTP/HTTPS resource links (course slides, GitHub PRs, papers, source files) to an existing milestone and hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId", "links"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Target milestone ID"],
                        "links": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "required": ["title", "url"],
                                "properties": [
                                    "title": ["type": "string"],
                                    "url": ["type": "string"],
                                    "kind": ["type": "string", "enum": ["course", "github", "code", "docs"]]
                                ]
                            ]
                        ]
                    ]
                ]
            ],
            [
                "name": "update_note",
                "description": "Set or append to a milestone's local user note (e.g., recording a summary, code path, or stuck-point diagnosis) and hot-reload PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneId", "note"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneId": ["type": "string", "description": "Target milestone ID"],
                        "note": ["type": "string", "description": "Note text to write or append"],
                        "mode": ["type": "string", "enum": ["replace", "append"], "description": "Defaults to 'append' so user notes are never accidentally wiped"]
                    ]
                ]
            ],
            [
                "name": "set_today_queue",
                "description": "Curate the calm Today runway (recommended 1-3 milestone IDs) that feeds the user's Now stage in PlanBar.app.",
                "inputSchema": [
                    "type": "object",
                    "required": ["milestoneIds"],
                    "properties": [
                        "planId": ["type": "string", "description": "Plan ID (defaults to active plan)"],
                        "milestoneIds": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Ordered list of milestone IDs pinned to Today"
                        ]
                    ]
                ]
            ],
            [
                "name": "get_study_overview",
                "description": "Closed-loop execution readout: today/week/total focus minutes, active milestone & active subtask on stage, Today runway, per-milestone time spent & user notes, and recent sessions.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:]
                ]
            ],
            [
                "name": "control_focus",
                "description": "Agent-native control of PlanBar.app without Computer Use: switch active plan/milestone/subtask, complete current step or milestone, or start/pause/stop focus timer or 5m break live.",
                "inputSchema": [
                    "type": "object",
                    "required": ["action"],
                    "properties": [
                        "action": [
                            "type": "string",
                            "enum": ["select_milestone", "start_focus", "pause", "stop", "start_break", "complete_step", "complete_milestone"]
                        ],
                        "planId": ["type": "string", "description": "Optional plan ID to activate"],
                        "milestoneId": ["type": "string", "description": "Optional milestone ID to select or complete"],
                        "subtaskId": ["type": "string", "description": "Optional subtask ID to place on the Now stage"]
                    ]
                ]
            ]
        ]
    }

    func handleTool(name: String, arguments: [String: Any]) -> ToolOutput {
        switch name {
        case "get_plan_schema":
            return handleGetSchema()
        case "list_plans":
            return handleListPlans()
        case "get_plan":
            return handleGetPlan(arguments)
        case "validate_study_plan":
            return handleValidatePlan(arguments)
        case "upsert_study_plan":
            return handleUpsertPlan(arguments)
        case "delete_plan":
            return handleDeletePlan(arguments)
        case "add_milestone":
            return handleAddMilestone(arguments)
        case "update_milestone":
            return handleUpdateMilestone(arguments)
        case "delete_milestone":
            return handleDeleteMilestone(arguments)
        case "add_subtasks":
            return handleAddSubtasks(arguments)
        case "update_subtask":
            return handleUpdateSubtask(arguments)
        case "delete_subtask":
            return handleDeleteSubtask(arguments)
        case "add_links":
            return handleAddLinks(arguments)
        case "update_note":
            return handleUpdateNote(arguments)
        case "set_today_queue":
            return handleSetTodayQueue(arguments)
        case "get_study_overview":
            return handleStudyOverview()
        case "control_focus":
            return handleControlFocus(arguments)
        default:
            return errorJSON("Unknown tool '\(name)'")
        }
    }

    private func handleGetSchema() -> ToolOutput {
        let example: [String: Any] = [
            "id": "mit-6-5840",
            "title": "MIT 6.5840 Distributed Systems",
            "milestones": [
                [
                    "id": "lab1-mapreduce",
                    "phase": "M1 · Foundations",
                    "tag": "Lab 1",
                    "subtitle": "MapReduce Paper & Coordinator/Worker Lab",
                    "title": "Lab 1: Build Distributed MapReduce in Go",
                    "summary": "Implement fault-tolerant MapReduce coordinator and workers handling stragglers and crashed RPC calls.",
                    "links": [
                        ["title": "Lab 1 Spec", "url": "https://pdos.csail.mit.edu/6.824/labs/lab-mr.html", "kind": "course"],
                        ["title": "MapReduce Paper (OSDI 2004)", "url": "https://pdos.csail.mit.edu/6.824/papers/mapreduce.pdf", "kind": "docs"]
                    ],
                    "subtasks": [
                        ["id": "mr-1", "title": "Read MapReduce paper & run sequential test", "minutes": 35],
                        ["id": "mr-2", "title": "Implement Coordinator RPC & task state machine", "minutes": 45],
                        ["id": "mr-3", "title": "Implement Worker map/reduce & atomic rename", "minutes": 45],
                        ["id": "mr-4", "title": "Handle worker crash timeout (10s) & pass test-mr.sh", "minutes": 40]
                    ]
                ]
            ]
        ]
        return okJSON([
            "rules": [
                "id: lowercase slug matching ^[a-z0-9][a-z0-9_-]{0,63}$",
                "title: non-empty display title",
                "milestones: non-empty array with unique milestone ids",
                "links[].url: must be valid http:// or https:// URL",
                "subtasks[].id: unique across the plan; minutes optional (1...600)"
            ],
            "example": example
        ])
    }

    private func handleListPlans() -> ToolOutput {
        let plans = store.loadAllPlans()
        let progress = store.loadProgress()
        let items: [[String: Any]] = plans.map { p in
            let done = Set(progress.completedByPlan[p.id] ?? [])
            let focusedMins = progress.sessions
                .filter { $0.planId == p.id }
                .reduce(0) { $0 + $1.minutes }
            let todayCount = (progress.todayQueueByPlan[p.id] ?? []).count
            return [
                "id": p.id,
                "title": p.title,
                "active": p.id == progress.activePlanId,
                "completedMilestones": p.milestones.filter { done.contains($0.id) }.count,
                "totalMilestones": p.milestones.count,
                "totalSubtasks": p.milestones.reduce(0) { $0 + $1.resolvedSubtasks.count },
                "focusedMinutes": focusedMins,
                "todayQueueCount": todayCount
            ]
        }
        return okJSON(["activePlanId": progress.activePlanId, "plans": items])
    }

    private func handleGetPlan(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let plan = store.loadPlan(id: planId) else {
            return errorJSON("Plan '\(planId)' not found. Call list_plans to see available IDs.")
        }
        let doneM = Set(progress.completedByPlan[plan.id] ?? [])
        let doneS = Set(progress.completedSubtasksByPlan[plan.id] ?? [])
        let notes = progress.notesByPlan[plan.id] ?? [:]
        let todaySet = Set(progress.todayQueueByPlan[plan.id] ?? [])

        var minsByMilestone: [String: Int] = [:]
        for s in progress.sessions where s.planId == plan.id {
            if let mId = s.milestoneId {
                minsByMilestone[mId, default: 0] += s.minutes
            }
        }

        let milestonesOut: [[String: Any]] = plan.milestones.map { m in
            let allSubs = m.resolvedSubtasks + (progress.customSubtasksByPlan[plan.id]?[m.id] ?? [])
            return [
                "id": m.id,
                "phase": m.phase as Any,
                "tag": m.tag as Any,
                "title": m.title,
                "subtitle": m.subtitle as Any,
                "summary": m.summary as Any,
                "completed": doneM.contains(m.id),
                "pinnedToday": todaySet.contains(m.id),
                "focusedMinutes": minsByMilestone[m.id] ?? 0,
                "links": m.resolvedLinks.map { ["title": $0.title, "url": $0.url, "kind": $0.kind ?? "docs"] },
                "subtasks": allSubs.map {
                    ["id": $0.id, "title": $0.title, "minutes": $0.minutes as Any, "completed": doneS.contains($0.id)]
                },
                "note": notes[m.id] ?? ""
            ]
        }

        return okJSON([
            "id": plan.id,
            "title": plan.title,
            "selectedMilestoneId": progress.selectedMilestoneByPlan[plan.id] as Any,
            "selectedSubtaskId": progress.selectedSubtaskByPlan[plan.id] as Any,
            "todayQueue": progress.todayQueueByPlan[plan.id] ?? [],
            "milestones": milestonesOut
        ])
    }

    private func handleValidatePlan(_ args: [String: Any]) -> ToolOutput {
        guard let planDict = args["plan"] as? [String: Any] else {
            return errorJSON("Missing required argument 'plan' (object).")
        }
        do {
            let plan = try decodeStudyPlan(from: planDict)
            let result = PlanValidator.validate(plan)
            return okCodable(result, isError: !result.valid)
        } catch {
            return okJSON([
                "valid": false,
                "errors": ["JSON decode error: \(error.localizedDescription)"],
                "hint": "Call get_plan_schema to inspect the exact structure."
            ], isError: true)
        }
    }

    private func handleUpsertPlan(_ args: [String: Any]) -> ToolOutput {
        let activate = (args["activate"] as? Bool) ?? true
        let plan: StudyPlan

        do {
            if let planDict = args["plan"] as? [String: Any] {
                plan = try decodeStudyPlan(from: planDict)
            } else if let md = args["markdown"] as? String, !md.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                plan = try store.parseMarkdownPlan(md, fallbackName: "imported-plan")
            } else {
                return errorJSON("Provide either 'plan' (JSON object) or 'markdown' (string).")
            }
        } catch {
            return okJSON([
                "ok": false,
                "valid": false,
                "errors": ["Decode error: \(error.localizedDescription)"],
                "hint": "Call get_plan_schema for exact field names."
            ], isError: true)
        }

        let check = PlanValidator.validate(plan)
        guard check.valid else {
            return okCodable(check, isError: true)
        }

        do {
            try store.savePlan(plan)
            if activate {
                var progress = store.loadProgress()
                progress.activePlanId = plan.id
                let done = Set(progress.completedByPlan[plan.id] ?? [])
                if let next = plan.milestones.first(where: { !done.contains($0.id) }) ?? plan.milestones.first {
                    progress.selectedMilestoneByPlan[plan.id] = next.id
                }
                store.saveProgress(progress)
            }
            PlanBarIPC.notifyDataChanged(planId: plan.id)
            return okJSON([
                "ok": true,
                "valid": true,
                "planId": plan.id,
                "title": plan.title,
                "activated": activate,
                "milestones": plan.milestones.count,
                "subtasks": plan.milestones.reduce(0) { $0 + $1.resolvedSubtasks.count },
                "warnings": check.warnings,
                "message": "Plan installed and live-reloaded in PlanBar.app."
            ])
        } catch {
            return errorJSON("Failed to write plan to disk: \(error.localizedDescription)")
        }
    }

    private func handleDeletePlan(_ args: [String: Any]) -> ToolOutput {
        guard let planId = (args["planId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !planId.isEmpty else {
            return errorJSON("Missing required argument 'planId'.")
        }
        guard let existing = store.loadPlan(id: planId) else {
            return errorJSON("Plan '\(planId)' not found.")
        }
        do {
            try store.deletePlan(id: planId)
            var prog = store.loadProgress()
            prog.completedByPlan.removeValue(forKey: planId)
            prog.completedSubtasksByPlan.removeValue(forKey: planId)
            prog.customSubtasksByPlan.removeValue(forKey: planId)
            prog.notesByPlan.removeValue(forKey: planId)
            prog.selectedMilestoneByPlan.removeValue(forKey: planId)
            prog.selectedSubtaskByPlan.removeValue(forKey: planId)
            prog.todayQueueByPlan.removeValue(forKey: planId)
            if prog.activePlanId == planId {
                prog.activePlanId = store.loadAllPlans().first?.id ?? ""
            }
            store.saveProgress(prog)
            PlanBarIPC.notifyDataChanged(planId: planId, summary: "删除了计划「\(existing.title)」")
            return okJSON([
                "ok": true,
                "deletedPlanId": planId,
                "activePlanId": prog.activePlanId
            ])
        } catch {
            return errorJSON("Failed to delete plan '\(planId)': \(error.localizedDescription)")
        }
    }

    private func handleAddMilestone(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return errorJSON("Required argument: non-empty 'title'.")
        }
        let proposedId = (args["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalId = (proposedId?.isEmpty == false)
            ? proposedId!
            : "m-\(UUID().uuidString.prefix(8).lowercased())"
        let item = MilestoneItem(
            id: finalId,
            title: title,
            phase: args["phase"] as? String,
            tag: args["tag"] as? String,
            subtitle: args["subtitle"] as? String,
            summary: args["summary"] as? String
        )
        do {
            let updated = try store.addMilestone(planId: planId, milestone: item, insertAt: args["insertAt"] as? Int)
            PlanBarIPC.notifyDataChanged(planId: planId, milestoneId: item.id, summary: "新增了任务「\(item.title)」")
            return okJSON([
                "ok": true,
                "planId": updated.id,
                "milestoneId": item.id,
                "totalMilestones": updated.milestones.count
            ])
        } catch {
            return errorJSON(error.localizedDescription)
        }
    }

    private func handleUpdateMilestone(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String, !milestoneId.isEmpty else {
            return errorJSON("Required argument: 'milestoneId'.")
        }
        do {
            let updated = try store.updateMilestone(
                planId: planId,
                milestoneId: milestoneId,
                title: args["title"] as? String,
                phase: args["phase"] as? String,
                tag: args["tag"] as? String,
                subtitle: args["subtitle"] as? String,
                summary: args["summary"] as? String
            )
            let targetTitle = updated.milestones.first(where: { $0.id == milestoneId })?.title ?? milestoneId
            PlanBarIPC.notifyDataChanged(planId: planId, milestoneId: milestoneId, summary: "更新了任务「\(targetTitle)」")
            return okJSON([
                "ok": true,
                "planId": updated.id,
                "milestoneId": milestoneId,
                "title": targetTitle
            ])
        } catch {
            return errorJSON(error.localizedDescription)
        }
    }

    private func handleDeleteMilestone(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String, !milestoneId.isEmpty else {
            return errorJSON("Required argument: 'milestoneId'.")
        }
        let targetTitle = store.loadPlan(id: planId)?.milestones.first(where: { $0.id == milestoneId })?.title ?? milestoneId
        do {
            let updated = try store.deleteMilestone(planId: planId, milestoneId: milestoneId)
            PlanBarIPC.notifyDataChanged(planId: planId, milestoneId: milestoneId, summary: "删除了任务「\(targetTitle)」")
            return okJSON([
                "ok": true,
                "planId": updated.id,
                "deletedMilestoneId": milestoneId,
                "remainingMilestones": updated.milestones.count
            ])
        } catch {
            return errorJSON(error.localizedDescription)
        }
    }

    private func handleUpdateSubtask(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String,
              let subtaskId = args["subtaskId"] as? String else {
            return errorJSON("Required arguments: 'milestoneId' and 'subtaskId'.")
        }
        do {
            let updated = try store.updateSubtask(
                planId: planId,
                milestoneId: milestoneId,
                subtaskId: subtaskId,
                title: args["title"] as? String,
                minutes: args["minutes"] as? Int
            )
            PlanBarIPC.notifyDataChanged(planId: planId, milestoneId: milestoneId, summary: "更新了子任务")
            return okJSON([
                "ok": true,
                "planId": updated.id,
                "milestoneId": milestoneId,
                "subtaskId": subtaskId
            ])
        } catch {
            return errorJSON(error.localizedDescription)
        }
    }

    private func handleDeleteSubtask(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String,
              let subtaskId = args["subtaskId"] as? String else {
            return errorJSON("Required arguments: 'milestoneId' and 'subtaskId'.")
        }
        do {
            let updated = try store.deleteSubtask(planId: planId, milestoneId: milestoneId, subtaskId: subtaskId)
            PlanBarIPC.notifyDataChanged(planId: planId, milestoneId: milestoneId, summary: "删除了 1 个子任务")
            return okJSON([
                "ok": true,
                "planId": updated.id,
                "milestoneId": milestoneId,
                "deletedSubtaskId": subtaskId
            ])
        } catch {
            return errorJSON(error.localizedDescription)
        }
    }

    private func handleUpdateNote(_ args: [String: Any]) -> ToolOutput {
        var progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String,
              let noteText = args["note"] as? String else {
            return errorJSON("Required arguments: 'milestoneId' and 'note'.")
        }
        guard let plan = store.loadPlan(id: planId),
              let milestone = plan.milestones.first(where: { $0.id == milestoneId }) else {
            return errorJSON("Milestone '\(milestoneId)' not found in plan '\(planId)'.")
        }
        let mode = (args["mode"] as? String) ?? "append"
        var notes = progress.notesByPlan[planId] ?? [:]
        if mode == "replace" {
            notes[milestoneId] = noteText
        } else {
            let existing = notes[milestoneId] ?? ""
            notes[milestoneId] = existing.isEmpty ? noteText : "\(existing)\n\(noteText)"
        }
        progress.notesByPlan[planId] = notes
        store.saveProgress(progress)
        PlanBarIPC.notifyDataChanged(planId: planId, milestoneId: milestoneId, summary: "更新了「\(milestone.title)」的笔记")
        return okJSON([
            "ok": true,
            "planId": planId,
            "milestoneId": milestoneId,
            "mode": mode,
            "note": notes[milestoneId] ?? ""
        ])
    }

    private func handleSetTodayQueue(_ args: [String: Any]) -> ToolOutput {
        var progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneIds = args["milestoneIds"] as? [String] else {
            return errorJSON("Required argument: 'milestoneIds' (array of strings).")
        }
        guard let plan = store.loadPlan(id: planId) else {
            return errorJSON("Plan '\(planId)' not found.")
        }
        let validIds = Set(plan.milestones.map(\.id))
        let invalid = milestoneIds.filter { !validIds.contains($0) }
        guard invalid.isEmpty else {
            return errorJSON("Unknown milestone IDs in plan '\(planId)': \(invalid.joined(separator: ", "))")
        }
        progress.todayQueueByPlan[planId] = milestoneIds
        store.saveProgress(progress)
        PlanBarIPC.notifyDataChanged(planId: planId, summary: "更新了今日跑道（\(milestoneIds.count) 项）")
        return okJSON([
            "ok": true,
            "planId": planId,
            "todayQueue": milestoneIds
        ])
    }

    private func handleAddSubtasks(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String,
              let rawSubs = args["subtasks"] as? [[String: Any]], !rawSubs.isEmpty else {
            return errorJSON("Required arguments: milestoneId (string) and non-empty subtasks (array).")
        }
        guard var plan = store.loadPlan(id: planId) else {
            return errorJSON("Plan '\(planId)' not found.")
        }
        guard let idx = plan.milestones.firstIndex(where: { $0.id == milestoneId }) else {
            return errorJSON("Milestone '\(milestoneId)' not found in plan '\(planId)'.")
        }

        var existingSubs = plan.milestones[idx].subtasks ?? []
        var allIds = Set(plan.milestones.flatMap { $0.resolvedSubtasks.map(\.id) })
        var addedCount = 0

        for (i, item) in rawSubs.enumerated() {
            guard let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else {
                return errorJSON("subtasks[\(i)].title must be non-empty.")
            }
            let proposedId = (item["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            var finalId = (proposedId?.isEmpty == false ? proposedId! : "\(milestoneId)-s\(existingSubs.count + 1)")
            while allIds.contains(finalId) {
                finalId += "-\(Int.random(in: 100...999))"
            }
            allIds.insert(finalId)
            let mins = item["minutes"] as? Int
            existingSubs.append(SubtaskItem(id: finalId, title: title, minutes: mins))
            addedCount += 1
        }

        plan.milestones[idx].subtasks = existingSubs
        let check = PlanValidator.validate(plan)
        guard check.valid else {
            return okCodable(check, isError: true)
        }

        do {
            try store.savePlan(plan)
            PlanBarIPC.notifyDataChanged(planId: plan.id, milestoneId: milestoneId)
            return okJSON([
                "ok": true,
                "planId": plan.id,
                "milestoneId": milestoneId,
                "addedSubtasks": addedCount,
                "totalSubtasks": existingSubs.count
            ])
        } catch {
            return errorJSON("Failed to save updated plan: \(error.localizedDescription)")
        }
    }

    private func handleAddLinks(_ args: [String: Any]) -> ToolOutput {
        let progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        guard let milestoneId = args["milestoneId"] as? String,
              let rawLinks = args["links"] as? [[String: Any]], !rawLinks.isEmpty else {
            return errorJSON("Required arguments: milestoneId (string) and non-empty links (array).")
        }
        guard var plan = store.loadPlan(id: planId) else {
            return errorJSON("Plan '\(planId)' not found.")
        }
        guard let idx = plan.milestones.firstIndex(where: { $0.id == milestoneId }) else {
            return errorJSON("Milestone '\(milestoneId)' not found in plan '\(planId)'.")
        }

        var existingLinks = plan.milestones[idx].links ?? []
        for (i, item) in rawLinks.enumerated() {
            guard let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty,
                  let url = (item["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  PlanValidator.isValidWebURL(url) else {
                return errorJSON("links[\(i)] must include non-empty title and valid http(s) url.")
            }
            let kind = item["kind"] as? String
            if !existingLinks.contains(where: { $0.url == url }) {
                existingLinks.append(ResourceLink(title: title, url: url, kind: kind))
            }
        }

        plan.milestones[idx].links = existingLinks
        do {
            try store.savePlan(plan)
            PlanBarIPC.notifyDataChanged(planId: plan.id, milestoneId: milestoneId)
            return okJSON([
                "ok": true,
                "planId": plan.id,
                "milestoneId": milestoneId,
                "totalLinks": existingLinks.count
            ])
        } catch {
            return errorJSON("Failed to save links: \(error.localizedDescription)")
        }
    }

    private func handleStudyOverview() -> ToolOutput {
        let plans = store.loadAllPlans()
        let progress = store.loadProgress()
        let activePlan = plans.first { $0.id == progress.activePlanId } ?? plans.first

        let today = DateUtil.dateKey()
        let weekStart = DateUtil.startOfWeekKey(today)
        var byDate: [String: Int] = [:]
        for s in progress.sessions {
            byDate[s.date, default: 0] += s.minutes
        }
        let todayMins = byDate[today] ?? 0
        let weekMins = (0..<7).reduce(0) { $0 + (byDate[DateUtil.addDays(weekStart, $1)] ?? 0) }
        let totalMins = progress.sessions.reduce(0) { $0 + $1.minutes }

        var activeInfo: [String: Any] = [:]
        if let activePlan {
            let doneM = Set(progress.completedByPlan[activePlan.id] ?? [])
            let doneS = Set(progress.completedSubtasksByPlan[activePlan.id] ?? [])
            let notesMap = progress.notesByPlan[activePlan.id] ?? [:]
            let curId = progress.selectedMilestoneByPlan[activePlan.id]
            let cur = activePlan.milestones.first { $0.id == curId }
                ?? activePlan.milestones.first { !doneM.contains($0.id) }

            var activeSubInfo: [String: Any]? = nil
            if let cur {
                let subs = cur.resolvedSubtasks + (progress.customSubtasksByPlan[activePlan.id]?[cur.id] ?? [])
                let selSubId = progress.selectedSubtaskByPlan[activePlan.id]
                let activeSub = subs.first { $0.id == selSubId } ?? subs.first { !doneS.contains($0.id) }
                if let activeSub {
                    activeSubInfo = [
                        "id": activeSub.id,
                        "title": activeSub.title,
                        "minutes": activeSub.minutes as Any
                    ]
                }
            }

            // Per-milestone execution signals (focused time + user notes) for closed-loop Agent coaching
            var minsByMilestone: [String: Int] = [:]
            for s in progress.sessions where s.planId == activePlan.id {
                if let mId = s.milestoneId {
                    minsByMilestone[mId, default: 0] += s.minutes
                }
            }
            let activeSignals: [[String: Any]] = activePlan.milestones.compactMap { m in
                let spent = minsByMilestone[m.id] ?? 0
                let note = (notesMap[m.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard spent > 0 || !note.isEmpty else { return nil }
                return [
                    "id": m.id,
                    "title": m.title,
                    "completed": doneM.contains(m.id),
                    "focusedMinutes": spent,
                    "note": note
                ]
            }

            activeInfo = [
                "id": activePlan.id,
                "title": activePlan.title,
                "completedMilestones": activePlan.milestones.filter { doneM.contains($0.id) }.count,
                "totalMilestones": activePlan.milestones.count,
                "todayQueue": progress.todayQueueByPlan[activePlan.id] ?? [],
                "currentMilestone": cur.map {
                    [
                        "id": $0.id,
                        "title": $0.title,
                        "phase": $0.phase ?? "",
                        "focusedMinutes": minsByMilestone[$0.id] ?? 0,
                        "note": notesMap[$0.id] ?? ""
                    ]
                } as Any,
                "activeSubtask": activeSubInfo as Any,
                "milestonesWithActivityOrNotes": activeSignals
            ]
        }

        let recentSessions: [[String: Any]] = progress.sessions.prefix(10).map {
            [
                "date": $0.date,
                "planId": $0.planId,
                "milestoneId": $0.milestoneId as Any,
                "milestoneTitle": $0.milestoneTitle,
                "subtaskId": $0.subtaskId as Any,
                "subtaskTitle": $0.subtaskTitle as Any,
                "tag": $0.tag as Any,
                "minutes": $0.minutes
            ]
        }

        return okJSON([
            "todayMinutes": todayMins,
            "thisWeekMinutes": weekMins,
            "totalMinutes": totalMins,
            "focusMinutesSetting": progress.focusMinutes,
            "totalSessions": progress.sessions.count,
            "activePlan": activeInfo,
            "recentSessions": recentSessions
        ])
    }

    private func handleControlFocus(_ args: [String: Any]) -> ToolOutput {
        guard let action = args["action"] as? String else {
            return errorJSON("Missing required argument 'action'.")
        }
        var progress = store.loadProgress()
        let planId = (args["planId"] as? String) ?? progress.activePlanId
        let milestoneId = args["milestoneId"] as? String
        let subtaskId = args["subtaskId"] as? String

        if let plan = store.loadPlan(id: planId) {
            progress.activePlanId = plan.id
            if let milestoneId {
                guard plan.milestones.contains(where: { $0.id == milestoneId }) else {
                    return errorJSON("Milestone '\(milestoneId)' not found in plan '\(plan.id)'.")
                }
                progress.selectedMilestoneByPlan[plan.id] = milestoneId
            }
            if let subtaskId {
                progress.selectedSubtaskByPlan[plan.id] = subtaskId
            } else if milestoneId != nil {
                progress.selectedSubtaskByPlan.removeValue(forKey: plan.id)
            }

            if action == "complete_milestone" {
                let targetId = milestoneId ?? progress.selectedMilestoneByPlan[plan.id]
                if let targetId {
                    var done = Set(progress.completedByPlan[plan.id] ?? [])
                    done.insert(targetId)
                    progress.completedByPlan[plan.id] = Array(done).sorted()
                    progress.selectedSubtaskByPlan.removeValue(forKey: plan.id)
                    if let next = plan.milestones.first(where: { !done.contains($0.id) }) {
                        progress.selectedMilestoneByPlan[plan.id] = next.id
                    }
                }
            }
            store.saveProgress(progress)
        }

        PlanBarIPC.sendFocusCommand(action: action, planId: planId, milestoneId: milestoneId, subtaskId: subtaskId)
        return okJSON([
            "ok": true,
            "action": action,
            "planId": planId,
            "milestoneId": milestoneId as Any,
            "subtaskId": subtaskId as Any,
            "dispatchedToApp": true
        ])
    }

    // MARK: - JSON Encoding Helpers

    private func decodeStudyPlan(from dict: [String: Any]) throws -> StudyPlan {
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(StudyPlan.self, from: data)
    }

    private func okJSON(_ obj: [String: Any], isError: Bool = false) -> ToolOutput {
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return ToolOutput(text: str, isError: isError)
        }
        return ToolOutput(text: "{}", isError: isError)
    }

    private func okCodable<T: Encodable>(_ val: T, isError: Bool = false) -> ToolOutput {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(val), let str = String(data: data, encoding: .utf8) {
            return ToolOutput(text: str, isError: isError)
        }
        return ToolOutput(text: "{}", isError: isError)
    }

    private func errorJSON(_ message: String) -> ToolOutput {
        okJSON(["ok": false, "error": message], isError: true)
    }
}
