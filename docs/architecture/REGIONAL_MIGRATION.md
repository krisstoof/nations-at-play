# Regional demography and internal migration

Population is an aggregate count stored in `PopulationState`. The simulation never creates person or household nodes. Historical `PopulationSnapshot` records remain immutable inputs; migration changes only the mutable simulation state.

## Monthly rules

`MigrationConfig` contains game balance values, not official demographic statistics:

| Setting | Default | Meaning |
| --- | ---: | --- |
| `initial_housing_reserve_bps` | 200 | One time housing headroom above the initial population (2%) |
| `max_monthly_outflow_bps` | 10 | Maximum monthly outflow (0.1%) |
| `minimum_attractiveness_difference` | 1 | Minimum destination advantage |
| `migration_bps_per_attractiveness_point` | 1 | Additional outflow basis points per point of advantage |

Attractiveness equals the region's infrastructure index, currently 0–100. Housing capacity is initialized once from the opening population and reserve. Scenarios may provide `housing_capacity_overrides` and `infrastructure_overrides`. A known population of zero remains eligible as a destination when it has explicit available housing; unknown population is never treated as zero and cannot send or receive migrants.

At the end of a month, each source calculates a potential outflow from its maximum eligible destination advantage, capped by the monthly rate and prorated by the number of simulated days in a partial first month. Each source allocates its potential across higher-attractiveness regions in the same country, weighted by advantage and free housing. Largest-remainder ties resolve by stable region ID. If multiple sources compete for a destination, its fixed housing capacity is allocated proportionally with the same deterministic tie rule. People not accepted by a destination stay at the source. Migration is internal, so country population is conserved.

When workforce capacity is known, only residents beyond reserved workers can migrate. Workforce capacity transfers proportionally with migrating people, rounded down, and reserved workers stay at the source. Sources and destinations with different workforce-data coverage are not paired.

## Step ordering and atomicity

The final day of a month is economically calculated using opening-of-day populations. Completed infrastructure investments are applied to a candidate state, then migration uses the resulting infrastructure attractiveness. The engine validates all population, workforce, capacity, financial and replacement states before replacing any `RegionState`. A migration or arithmetic error rejects the complete day: date, budget, orders, population, infrastructure and summaries remain unchanged.

The last closed month summary retains its existing financial fields and adds `migration.country`, `migration.regions`, and deterministic `migration.flows`. Unknown regions have null opening, closing and net population values and make `data_complete` false. Reader methods return copies. Only the current and last month summaries are retained.

The region panel shows available housing and the previous month's net migration with a sign and direction color. Missing population remains “Brak danych”; a known zero is shown as zero.

## Validation and benchmark

Run the dedicated migration suite and benchmark with Godot 4.8:

```sh
godot --headless --path . --script res://tests/simulation/run_migration_tests.gd
godot --headless --path . --script res://tests/simulation/benchmark_migration.gd
```

The benchmark covers 16, 380 and 1,000 active regions, comparing ordinary days, month closes with no migration, unconstrained monthly migration and housing-constrained migration. Planner work is pairwise over active regions but stores only actual flows; it does not allocate a dense region-by-region matrix.
