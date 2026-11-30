# PlanBar

Pure-local native macOS Study Plan & Focus Timer built with Swift 6 & SwiftUI (`macOS 14.0+`, Apple Silicon).

- **Menu Bar Focus Companion**: Pick a milestone, click the center clock to set focus duration (`5–120m`, default `25m`), and start focusing with gentle macOS completion notifications (`Break 5m` / `Continue` / `Switch`).
- **Native Desktop Workspace**: Clean macOS `NavigationSplitView` with phase-grouped milestones, search & status filters, resource links, checklist subtasks, local notes, and a 12-week activity heatmap.
- **Agent-Native MCP Server (`planbar-mcp`)**: Embedded JSON-RPC 2.0 stdio MCP server & CLI so Claude Code, Cursor, Codex, or any MCP-compatible agent can validate, upsert, and live-reload study plans directly into a running `PlanBar.app`.
- **100% Local**: Zero servers, zero accounts, zero telemetry. Plans and progress live in `~/Library/Application Support/PlanBar/`.

## Importing a Study Plan

Import any `.json` or `.md` file from the **Plans** menu in the toolbar, or drop files directly into `~/Library/Application Support/PlanBar/plans/`.

### JSON Format

```json
{
  "id": "rust-systems",
  "title": "Rust Systems",
  "milestones": [
    {
      "id": "m1",
      "phase": "Week 1",
      "tag": "Ownership",
      "title": "The Book Ch.4 Ownership & Borrowing",
      "summary": "Core ownership rules, moves, borrowing, and slices.",
      "links": [
        { "title": "The Rust Book Ch.4", "url": "https://doc.rust-lang.org/book/ch04-00-understanding-ownership.html", "kind": "docs" }
      ],
      "subtasks": [
        { "id": "m1-s1", "title": "Read sections 4.1–4.3", "minutes": 25 },
        { "id": "m1-s2", "title": "Complete ownership exercises", "minutes": 25 }
      ]
    }
  ]
}
```

### Markdown Format

```markdown
# Rust Systems
## Week 1
- [ ] The Book Ch.4 Ownership & Borrowing
  - [The Rust Book Ch.4](https://doc.rust-lang.org/book/ch04-00-understanding-ownership.html)
  - [ ] Read sections 4.1–4.3 (25m)
  - [ ] Complete ownership exercises (25m)
- [ ] Generics, Traits & Lifetimes
```

## Connecting an AI Agent (MCP)

Click **Plans → 复制 Agent MCP 配置** in `PlanBar.app`, or add the embedded binary to your MCP client config:

```json
{
  "mcpServers": {
    "planbar": {
      "command": "/Applications/PlanBar.app/Contents/MacOS/planbar-mcp"
    }
  }
}
```

Available MCP tools: `get_plan_schema`, `list_plans`, `get_plan`, `validate_study_plan`, `upsert_study_plan`, `add_subtasks`, `add_links`, `get_study_overview`, `control_focus`.

## Build from Source

Requires macOS 14+ and Apple Swift 6 (Xcode or Command Line Tools):

```bash
./build-app.sh
open ~/Applications/PlanBar.app
```

`build-app.sh` builds both `PlanBar` and `planbar-mcp`, packages `~/Applications/PlanBar.app`, and creates a distributable `dist/PlanBar.dmg`.

> Note: Ad-hoc signed builds without Apple Developer notarization may trigger Gatekeeper on first launch on another Mac. Run `xattr -cr /Applications/PlanBar.app` once to clear the quarantine attribute.
