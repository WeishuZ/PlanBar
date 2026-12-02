# PlanBar

Pure-local native macOS Study Plan & Focus Timer built with Swift 6 & SwiftUI (`macOS 14.0+`, Apple Silicon).

- **Calm Single-Focus Stage (`此刻` · `⌘1`)**: Inspired by Tide & Things 3 Today — centers on **one minimal executable step (Active Subtask)** over full-bleed seamless looping nature cinema backdrops (drop any local `.mp4` / `.mov` onto the window, or place `autumn.mp4` / `forest.mp4` / `rain.mp4` / `ocean.mp4` in `~/Library/Application Support/PlanBar/scenes/`), with slow-motion playback, instant poster-cached GPU crossfades, optional procedural ambient soundscape, synthesized singing-bowl completion chime, `+10m` flowtime extension, and a calm **Up Next** runway capped at 3 steps.
- **Unified Seamless Window Chrome**: Full-size transparent window with floating hollowed macOS 26 Liquid Glass navigation controls (`此刻` · `路线图` · `回顾`), pixel-locked across all 3 views. `路线图` and `回顾` softly veil the live scene behind an optical frosted blur so switching feels seamless and text stays razor-sharp.
- **Collapsible Roadmap & Micro-CRUD (`路线图` · `⌘2`)**: Centered single-column layout with folded phases by default, Today runway pinning, inline milestone drill-down, and full right-click/hover create, rename, and delete for plans, milestones, and subtasks.
- **Progressive Disclosure Notes & Links (`⌘I`)**: Floating right-hand glass drawer on the focus stage for summaries, clickable links, checklist steps, and auto-saved local notes.
- **macOS 26 Control Center-Style Menu Bar Panel**: Native AppKit `NSGlassEffectView` borderless floating `NSPanel` anchored to `NSStatusItem` — ultra-light, zero-clipping task picker, duration presets (`15 / 25 / 45 / 60m` + `±5m`), and one-click focus toggle.
- **Agent-Native MCP Server (`planbar-mcp`)**: Embedded JSON-RPC 2.0 stdio MCP server & CLI with 17 atomic tools (`upsert/delete` plans, `add/update/delete` milestones & subtasks, `update_note`, `set_today_queue`, closed-loop time/note readouts, and live focus control) with `<50ms` UI hot-reload.
- **100% Local**: Zero servers, zero accounts, zero telemetry. Plans and progress live in `~/Library/Application Support/PlanBar/`.

## Importing a Study Plan

Import any `.json` or `.md` file from the **计划** menu in the toolbar, or drop files directly into `~/Library/Application Support/PlanBar/plans/`.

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

Click **计划 → 复制 Agent MCP 配置** in `PlanBar.app`, or add the embedded binary to your MCP client config:

```json
{
  "mcpServers": {
    "planbar": {
      "command": "/Applications/PlanBar.app/Contents/MacOS/planbar-mcp"
    }
  }
}
```

Available MCP tools (17):
- **Read & Closed-Loop Context**: `get_plan_schema`, `list_plans`, `get_plan`, `get_study_overview`
- **Plan Lifecycle**: `validate_study_plan`, `upsert_study_plan`, `delete_plan`
- **Fine-Grained Atomic Mutations**: `add_milestone`, `update_milestone`, `delete_milestone`, `add_subtasks`, `update_subtask`, `delete_subtask`, `add_links`, `update_note`, `set_today_queue`
- **Live Focus Control**: `control_focus`

## Build from Source

Requires macOS 14+ and Apple Swift 6 (Xcode or Command Line Tools):

```bash
./build-app.sh
open ~/Applications/PlanBar.app
```

`build-app.sh` builds both `PlanBar` and `planbar-mcp`, packages `~/Applications/PlanBar.app`, and creates a distributable `dist/PlanBar.dmg`.

> Note: Ad-hoc signed builds without Apple Developer notarization may trigger Gatekeeper on first launch on another Mac. Run `xattr -cr /Applications/PlanBar.app` once to clear the quarantine attribute.
