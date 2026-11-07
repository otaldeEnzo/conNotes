---
trigger: always_on
description: Consult the graphify knowledge graph at graphify-out/ for codebase and architecture questions.
---

## graphify

This project has a graphify knowledge graph at graphify-out/.

Rules:
- For codebase or architecture questions, when `graphify-out/graph.json` exists, first run `graphify query "<question>"` (CLI) or `query_graph` (MCP). Use `graphify path "<A>" "<B>"` / `shortest_path` for relationships and `graphify explain "<concept>"` / `get_node` for focused concepts. These return a scoped subgraph, usually much smaller than `GRAPH_REPORT.md` or raw grep output.
- If graphify-out/wiki/index.md exists, navigate it instead of reading raw files
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context
- After modifying code files in this session, run `graphify update .` to keep the graph current (AST-only, no API cost)

## graphify (Mandatory Primary Tool)

This project has a graphify knowledge graph at graphify-out/. 

**MANDATORY DIRECTIVE:** 
You must use Graphify as the EXCLUSIVE and PRIMARY tool for ALL codebase navigation, bug hunting, function/class searching, and structural analysis. 

Rules:
- **Zero Raw Searches:** Never use raw `grep`, `glob`, or direct file reading for code discovery, bug hunting, or locating functions. Always use `graphify query "<question>"` (CLI) or `query_graph` first.
- **Bug Hunting & Tracing:** When investigating bugs or tracking down where a function is defined or used, run `graphify path` or `graphify explain` to trace the AST nodes instead of scanning files manually.
- **Fallback Hierarchy:** 
  1. `graphify query` / `graphify explain` / `graphify path` (Primary for specific lookups).
  2. `graphify-out/wiki/index.md` (Secondary if available).
  3. `graphify-out/GRAPH_REPORT.md` (Broad architecture only).
- **Continuous Sync:** After modifying code files in this session, immediately run `graphify update .` to keep the graph current (AST-only, no API cost).