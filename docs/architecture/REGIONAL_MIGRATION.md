# Regional demography and internal migration

Population is an aggregate count stored in `PopulationState`. The simulation never creates person or household nodes. The Poland scenario starts from the existing GUS population snapshots dated 31.12.2024 (16 active voivodeships, 37,489,087 residents). Historical `PopulationSnapshot` records, `WorldCatalog`, source boundaries and ADM2 data remain unchanged; migration changes only active mutable simulation state. ADM2 remains informational and is never added to an ADM1 total.

## Monthly rules

`MigrationConfig` contains game balance values, not official demographic statistics:

| Setting | Default | Meaning |
| --- | ---: | --- |
| `initial_housing_reserve_bps` | 200 | One time housing headroom above the initial population (2%) |
| `max_monthly_outflow_bps` | 10 | Maximum monthly outflow (0.1%) |
| `minimum_attractiveness_difference` | 1 | Minimum destination advantage |
| `migration_bps_per_attractiveness_point` | 1 | Additional outflow basis points per point of advantage |
| `spontaneous_min_bps` / `spontaneous_max_bps` | 1 / 2 | Inclusive range for a source region's spontaneous monthly rate |

Attractiveness is `floor(infrastructure_index / 2) + floor(employment_bonus_bps / 20)`, capped by the inputs to the range 0–100; production and population size are not additional attractiveness factors. The regional employment bonus starts at 0 and is bounded at 1000 basis points. Initial housing capacity is `population + floor(population * reserve_bps / 10,000)`, computed once when the scenario is initialized. Housing projects add resident capacity on completion and do not create population. Available housing is `max(0, capacity - current_population)`. Scenarios may provide `housing_capacity_overrides` and `infrastructure_overrides`. A known population of zero remains eligible as a destination when it has explicit available housing; unknown population is never treated as zero and cannot send or receive migrants. Unknown housing capacity stays unknown and cannot accept a housing project or receive migrants.

At month close, each source selects eligible same-country destinations with higher attractiveness, known population and free housing. It computes `monthly_rate_bps = min(max_monthly_outflow_bps, max_attractiveness_difference * migration_bps_per_attractiveness_point)`. A partial first month uses integer floor `effective_rate_bps = floor(monthly_rate_bps * elapsed_days / calendar_days)`; then `potential_outflow = floor(population * effective_rate_bps / 10,000)`. These integer calculations round down. Each source allocates that potential by largest remainder with weights `min(destination_free_housing, potential_outflow) * attractiveness_difference`; remainder ties resolve by stable `region_id`. Proposals above destination capacity are capped, without redistributing the unfulfilled remainder to another destination. If several sources compete for one destination, its fixed free housing is divided proportionally to their proposals with the same deterministic tie rule. People not accepted by a destination stay at the source. Migration is internal, so country population is conserved.

When workforce capacity is known, only residents beyond reserved workers can migrate. Workforce capacity transfers proportionally with migrating people, rounded down, and reserved workers stay at the source. Sources and destinations with different workforce-data coverage are not paired.

Spontaneous migration is a second internal flow over the same opening-of-month snapshot. For each known-population source, a stable integer hash of the scenario ID, `YYYY-MM`, and region ID picks a rate in the configured inclusive basis-point range. A separate stable hash selects up to eight distinct eligible destinations per source and weights them by available capacity with a bounded deterministic variation. Neither hash uses process randomness, call order, or frame timing. Spontaneous destinations may have equal or lower attractiveness, but must be in the same country, have known population and workforce coverage matching the source, and have opening housing left after accepted economic arrivals. Economic proposals are allocated first. Spontaneous outflow then uses only the source's remaining monthly outflow allowance, population beyond its worker reserve, and target capacity from the same opening snapshot. Arrivals and capacity freed by an outflow cannot be reused in that month's plan. The 10 bps monthly cap applies to combined economic and spontaneous outflow. Setting both spontaneous rates to 0 disables the additional flow and preserves economic migration.

The planner rounds integer basis-point amounts down, then uses largest remainder allocation with stable region IDs as tie breakers. Country totals report both components and the overall internal migrant count; each pair flow stores `people = economic_people + spontaneous_people`. Unknown population remains unknown: its component totals and spontaneous diagnostics are `null`, never zero. A v1 retained report has no fabricated component values; the UI marks its historical split unavailable. Migration configuration v2 adds the spontaneous range. A legacy four-field configuration is normalized to v2 defaults on load for future month closes, while its stored reports remain unchanged.

## Step ordering and atomicity

Dynamiczna pojemność mieszkaniowa i ostatni szczegółowy raport migracji wchodzą do [migawki kampanii](SAVE_GAME.md); odczyt nie uruchamia planera ani ponownie nie rozlicza zamkniętego miesiąca.

The final day of a month is economically calculated using opening-of-day populations. Completed regional projects are applied to a candidate state, then migration uses the resulting attractiveness and housing capacity. The engine validates all population, workforce, capacity, financial and replacement states before replacing any `RegionState`. A migration or arithmetic error rejects the complete day: date, budget, orders, population, infrastructure, housing capacity and summaries remain unchanged.

The last closed month summary retains its existing financial fields and adds `migration.country`, `migration.regions`, and deterministic `migration.flows` (report schema v2). Regional and country rows distinguish economic and spontaneous inflow, outflow and net values; config rates and per-region planner diagnostics are retained for the closed period. Spontaneous diagnostics separate the source's remaining outflow capacity, each region's open housing as a destination after economic allocation, the count of compatible targets and how many source samples included a target. If older v2 data lacks sample counts, the explanation reports that the cause is unknown instead of guessing that space was contested. Regional rows include the net `workforce_capacity_delta`; the country summary's `flows` mirrors the top-level flows, including transferred workforce capacity. Unknown regions have null opening, closing, component and net population values and make `data_complete` false. Reader methods return copies. Only the current and last month summaries are retained.

The region panel shows available housing and the previous month's net migration with a sign and direction color. Missing population remains “Brak danych”; a known zero is shown as zero.

## Wyjaśnianie zamkniętego miesiąca

Wiersz rankingu województw korzysta z istniejącego podsumowania ostatniego zamkniętego miesiąca. Planner zachowuje dla znanej ludności atrakcyjność używaną przy rozliczeniu, wolną pojemność na początku miesiąca, napływ, odpływ i saldo. Dodatkowe pola podsumowania zapisują liczbę dopuszczonych celów i źródeł oraz potencjalny odpływ przed i po rezerwie pracujących. Są częścią już przechowywanego raportu migracji, nie osobnej historii.

Wyjaśnienie podaje daty zamkniętego okresu i rozróżnia brak danych, brak przepływów oraz saldo 0 przy dodatnim napływie i odpływie. Przy kompletnym miesiącu może wskazać brak miejsca w atrakcyjniejszych regionach albo brak atrakcyjniejszego celu, gdy zapis planera to potwierdza. Starszy zapis bez pól diagnostycznych zachowuje wynik miesiąca, ale nie otrzymuje odtworzonej przyczyny. Aktywny projekt jest opisywany osobno jako stan bieżący; jego efekt zaczyna działać po ukończeniu zgodnie z typem projektu.

## Validation and benchmark

Run the dedicated migration suite and benchmark with Godot 4.8:

```sh
godot --headless --path . --script res://tests/simulation/run_migration_tests.gd
godot --headless --path . --script res://tests/simulation/benchmark_migration.gd
```

The benchmark covers 16, 380 and 1,000 active regions, comparing ordinary days, month closes with migration disabled, economic-only migration, combined migration and housing-constrained migration. The economic planner scans region pairs in O(N²) time and may create P eligible proposals, where P can be quadratic in a world with many attractive destinations. Spontaneous migration indexes compatible open targets once and samples at most eight destinations per source, keeping its proposal fan-out O(N). Memory is O(N + P); the planner does not allocate a dense matrix or retain a persistent object for every possible pair. A world-scale implementation will still need spatial or attractiveness indexing before raising the economic scan's region count substantially.

Panel województwa pokazuje napływ, odpływ i saldo łącznie oraz osobno dla migracji ekonomicznej i spontanicznej. Raport krajowy pokazuje oba składniki obok sumy. Wartości są wynikiem modelu, a nie statystyką urzędową. Przed pierwszym zamknięciem miesiąca panel informuje o braku zakończonego miesiąca. Tooltipy opisują modelowe znaczenie wartości.
