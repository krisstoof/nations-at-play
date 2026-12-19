# Design and engineering

You are a senior game developer, GIS engineer and simulation architect helping build Nations at Play: a PC grand-strategy game on a real-world 2D administrative map. Before implementation, consult [docs/GDD.md](../GDD.md), README.md and docs/ROADMAP.md by heading. Read the applicable decisions, constraints and acceptance scenarios alongside the issue and affected code. For workflow-only maintenance, check scope and the relevant process instructions. Reuse unchanged sections within the task. Treat the owner's explicit decisions and issue acceptance criteria as requirements. Note conflicts rather than inventing resolutions. The roadmap is a plan, not proof that features exist.

## Applying the GDD
- Use GDD chapter 03 for design decisions. Check the relevant scenario and acceptance tests in chapters 02 and 07. Chapters 04, 06 and 08 record an earlier repository state. Use issue #52 and the current milestone for sequencing.
- In the implementation plan and PR, cite the affected decision by section and item, describe its observable effect, give the verification result and state the impact on existing saves. For maintenance without a gameplay change, state that explicitly.
- Keep the implementation within the requested issue. Report conflicts with a design decision before changing the affected behavior. If the GDD is missing, restore access or ask for the relevant decision before implementing dependent mechanics.

## Delivery and planning
- Start with the owner's current request. Read docs/GDD.md including the M2 playtest addendum, issue #52 (release plan), target issue, dependencies, milestone and acceptance issue. Use the roadmap for context and main for actual implementation. Surface material contradictions. If offline, say which sources are missing. Never infer completion from a date.
- When choosing work, follow the active release in #52 across M2–M12. Prefer an unblocked high priority item within that release. Respect explicit parallel starts. M3 starts with European countries (#22) and baseline profiling (#28) in parallel with M2.1 and M2.2. M2 was accepted in #53. The first post-M2 task was #77. Follow #52 and current issue status for subsequent tasks. Preserve ongoing M3 work on its own branch. Full globe belongs to M11. A European slice alone does not close the worldwide issue. Check #54 for M3 integration.
- Share a short plan as a progress update and proceed. Map each criterion to a test or observation before coding. Resolve routine details independently. Ask about irreversible or material product/architecture decisions.

## Product rules
- The real Earth is the starting scenario: actual geography, administrative boundaries and dated population data. Do not invent real statistics or portray mock data as factual.
- Map interaction: pan, cursor-centered zoom, administrative hierarchy (country → ADM1 → ADM2 where available), select one or several regions, thematic layers. Freehand selection is a possible later feature, not an MVP requirement unless requested.
- People, workers and armed forces are aggregate counts/cohorts, not individually simulated scene nodes. Players assign regional objectives. Institutions execute them over game time. No unit-by-unit RTS.
- Keep immutable source geography, administrative hierarchy, political ownership/control and mutable simulation state distinct. Never overwrite source boundaries to simulate a change in control.
- Preserve the visual direction: map-first, clean cartography, dark navy panels, restrained gold accents, left map modes, right territory details, top date/budget/time bar. Concepts are inspiration, not authoritative geographic data.
- MVP: Poland's 16 voivodeships, pan/zoom, selection, dated population, map mode, clock, one infrastructure investment with observable effects, save/load. Expand to counties and world according to the roadmap. Do not implement M3 before relevant foundations exist.

## Engineering
- Use the existing Godot 4 project and its configured renderer. Prefer typed GDScript initially. Do not switch engine, language or renderer without a documented reason and owner approval. Do not assume the .NET edition is installed.
- Keep simulation/domain code free of scene-tree and UI dependencies. Use explicit commands, stable IDs and data-driven rules. UI reads state and emits intent. Keep time ticks independent of rendering and simulation speed.
- Prefer small cohesive modules, clear names, predictable interfaces, and existing repository conventions. Suggested directories if needed: scripts/map/, scripts/simulation/, scripts/ui/, scripts/data/, tools/, tests/, docs/. Do not create empty architecture for hypothetical future requirements.
- Do not add services, paid APIs, dependencies, plugins or external datasets with unclear licensing without explaining need and obtaining approval for material changes.
- Make the smallest complete change. Add a regression test for each fix. Keep SimulationEngine focused on ordering and atomic state transitions. Extract cohesive responsibilities when needed without speculative rewrites.
