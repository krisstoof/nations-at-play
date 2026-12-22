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

Attractiveness is `infrastructure_index` on the range 0–100; production and population size are not additional attractiveness factors. Initial housing capacity is `population + floor(population * reserve_bps / 10,000)`, computed once when the scenario is initialized. Available housing is `max(0, capacity - current_population)`. Scenarios may provide `housing_capacity_overrides` and `infrastructure_overrides`. A known population of zero remains eligible as a destination when it has explicit available housing; unknown population is never treated as zero and cannot send or receive migrants.

At month close, each source selects eligible same-country destinations with higher attractiveness, known population and free housing. It computes `monthly_rate_bps = min(max_monthly_outflow_bps, max_attractiveness_difference * migration_bps_per_attractiveness_point)`. A partial first month uses integer floor `effective_rate_bps = floor(monthly_rate_bps * elapsed_days / calendar_days)`; then `potential_outflow = floor(population * effective_rate_bps / 10,000)`. These integer calculations round down. Each source allocates that potential by largest remainder with weights `min(destination_free_housing, potential_outflow) * attractiveness_difference`; remainder ties resolve by stable `region_id`. Proposals above destination capacity are capped, without redistributing the unfulfilled remainder to another destination. If several sources compete for one destination, its fixed free housing is divided proportionally to their proposals with the same deterministic tie rule. People not accepted by a destination stay at the source. Migration is internal, so country population is conserved.

When workforce capacity is known, only residents beyond reserved workers can migrate. Workforce capacity transfers proportionally with migrating people, rounded down, and reserved workers stay at the source. Sources and destinations with different workforce-data coverage are not paired.

## Step ordering and atomicity

Dynamiczna pojemność mieszkaniowa i ostatni szczegółowy raport migracji wchodzą do [migawki kampanii](SAVE_GAME.md); odczyt nie uruchamia planera ani ponownie nie rozlicza zamkniętego miesiąca.

The final day of a month is economically calculated using opening-of-day populations. Completed infrastructure investments are applied to a candidate state, then migration uses the resulting infrastructure attractiveness. The engine validates all population, workforce, capacity, financial and replacement states before replacing any `RegionState`. A migration or arithmetic error rejects the complete day: date, budget, orders, population, infrastructure and summaries remain unchanged.

The last closed month summary retains its existing financial fields and adds `migration.country`, `migration.regions`, and deterministic `migration.flows`. Regional rows include the net `workforce_capacity_delta`; the country summary's `flows` mirrors the top-level flows, including transferred workforce capacity. Unknown regions have null opening, closing and net population values and make `data_complete` false. Reader methods return copies. Only the current and last month summaries are retained.

The region panel shows available housing and the previous month's net migration with a sign and direction color. Missing population remains “Brak danych”; a known zero is shown as zero.

## Wyjaśnianie zamkniętego miesiąca

Wiersz rankingu województw korzysta z istniejącego podsumowania ostatniego zamkniętego miesiąca. Planner zachowuje dla znanej ludności atrakcyjność używaną przy rozliczeniu, wolną pojemność na początku miesiąca, napływ, odpływ i saldo. Dodatkowe pola podsumowania zapisują liczbę dopuszczonych celów i źródeł oraz potencjalny odpływ przed i po rezerwie pracujących. Są częścią już przechowywanego raportu migracji, nie osobnej historii.

Wyjaśnienie podaje daty zamkniętego okresu i rozróżnia brak danych, brak przepływów oraz saldo 0 przy dodatnim napływie i odpływie. Przy kompletnym miesiącu może wskazać brak miejsca w atrakcyjniejszych regionach albo brak atrakcyjniejszego celu, gdy zapis planera to potwierdza. Starszy zapis bez pól diagnostycznych zachowuje wynik miesiąca, ale nie otrzymuje odtworzonej przyczyny. Aktywna inwestycja jest opisywana osobno jako stan bieżący, a jej infrastruktura zmienia atrakcyjność dopiero po ukończeniu.

## Validation and benchmark

Run the dedicated migration suite and benchmark with Godot 4.8:

```sh
godot --headless --path . --script res://tests/simulation/run_migration_tests.gd
godot --headless --path . --script res://tests/simulation/benchmark_migration.gd
```

The benchmark covers 16, 380 and 1,000 active regions, comparing ordinary days, month closes with no migration, unconstrained monthly migration and housing-constrained migration. Planner time is O(N² + P) for the pairwise destination scan and proposal grouping, where P is the number of eligible source-destination proposals. Memory is O(N + P); in the worst case P can be quadratic, but the planner does not allocate a dense matrix or retain a persistent object for every possible pair. A world-scale implementation will need spatial or attractiveness indexing before raising this scan's region count substantially.

Panel województwa: sekcja demografii pokazuje atrakcyjność, pojemność mieszkaniową, wolne miejsca i wykorzystanie; sekcja migracji pokazuje napływ, odpływ i saldo ostatniego miesiąca. Przed pierwszym zamknięciem miesiąca panel informuje o braku zakończonego miesiąca. Tooltipy opisują modelowe znaczenie wartości.
