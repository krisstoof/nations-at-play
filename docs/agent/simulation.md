# Simulation and saves

- Keep simulation/domain code free of scene-tree and UI dependencies. Use explicit commands, stable IDs and data-driven rules. UI reads state and emits intent. Keep time ticks independent of rendering and simulation speed.
- Use integer counts for people. Prevent negative population/resources, account for transfers, document units, rounding and date of data. Reproducible tests use controlled seeds and deterministic tick ordering.
- Make the smallest complete change. Add a regression test for each fix. Keep SimulationEngine focused on ordering and atomic state transitions. Extract cohesive responsibilities when needed without speculative rewrites.
- Compare continuous and save/reload runs, conservation, unknown vs zero, boundary dates, overflow and atomic failure. Check schema compatibility and corrupted saves. Seed test tie-breaks. Gameplay randomness is limited to equivalent AI choices. Check long runs at appropriate milestones (20 years for AI balance, longer for stress). Report anomalies with replay inputs.
