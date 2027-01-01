# Europe population statistics, first M3 tranche

This tranche adds reproducible, source-backed population snapshots for Germany, Czechia, and Slovakia. It supplies country totals and all 38 ADM1 regions. The checked-in coverage ledger lists every country in the Europe identity catalog and keeps ADM0 population, ADM1 population, model-data readiness, and campaign readiness in separate columns.

## Source and territorial matching

Regional and national values come from Eurostat `DEMO_R_PJANAGGR3`, “Population on 1 January by broad age group, sex and NUTS 3 region.” The pinned response is `EUROSTAT_POPULATION_2025.json`. It contains the total population (`age=TOTAL`, `sex=T`, `unit=NR`) for 2025-01-01, Germany's 16 NUTS 1 Länder, Czechia's 14 NUTS 3 regions, Slovakia's 8 NUTS 3 regions, and the three national totals.

ADM1 identifiers are matched by the existing NUTS 2024 identity codes in `NEIGHBOR_ADM1_REGISTRY.csv`. The mapping uses the same codes as the region catalog. It does not substitute NUTS 2 for an administrative level. The importer requires each regional sum to equal the national total in the same source response.

| Country | ADM0 population | ADM1 units | ADM1 sum | Reference date |
|---|---:|---:|---:|---|
| Germany | 83,577,140 | 16 | 83,577,140 | 2025-01-01 |
| Czechia | 10,909,500 | 14 | 10,909,500 | 2025-01-01 |
| Slovakia | 5,419,451 | 8 | 5,419,451 | 2025-01-01 |

These are source-reported values. No additional regional estimates or population scaling are applied. A valid zero remains distinct from missing data. At present, the population packs do not contain regional GDP, employment, housing, age groups, or model configuration.

## Reproduction and integrity

The downloader reads the current NUTS identity registry and requests only the three national geographies and 38 matching ADM1 codes. Its normal output is the pinned JSON response. The importer is offline and reads that file together with the existing identity registries.

```powershell
.\.venv\Scripts\python.exe tools\data\download_eurostat_population.py
.\.venv\Scripts\python.exe tools\data\import_eurostat_population.py
.\.venv\Scripts\python.exe tools\data\import_eurostat_population.py --check
```

Each runtime pack records the source table, publisher, release and reference dates, administrative level, scope, source URL, reuse terms, attribution, and SHA-256 hashes. The shared index is validated in full before any snapshots are registered in `WorldCatalog`. Invalid later entries leave the catalog unchanged.

The API source and generated outputs are small. The source JSON is 4,621 bytes. The 12 generated metadata and runtime files total less than 20 KB. All values are bundled locally, so the game makes no runtime API requests.

## Reuse and remaining coverage

Eurostat permits reuse of its statistical data for commercial or non-commercial purposes when the source is acknowledged. This project records the required attribution and links to Eurostat's [copyright and reuse notice](https://ec.europa.eu/eurostat/web/main/help/copyright-notice). The dataset can be reviewed at the [Eurostat data table](https://ec.europa.eu/eurostat/databrowser/view/demo_r_pjanaggr3/default/table?lang=en).

`EUROPE_STATISTICS_COVERAGE.csv` currently marks population coverage independently of ADM1 geography, simulation-model configuration, and campaign availability. Countries without population packs remain `no_data`, not zero. The remaining M3 work includes source-backed population for the five uncovered ADM0 entries, comparable economy indicators, further ADM1 population batches, and documentation of exceptions and territorial differences.

## ADM0 annual estimates

The country-level population index also includes the World Bank World Development Indicators series `SP.POP.TOTL` for 2024 where a country record is available. These annual estimates are dated `2024-12-31` as a year-end reference and marked `estimate` in metadata and as “Szacunek roczny” in the preview. The date does not claim an exact observation on that day. Germany, Czechia, and Slovakia use Eurostat's exact 2025-01-01 country totals instead. The importer skips these three World Bank rows to avoid mixing two sources within their ADM0/ADM1 aggregates.

The pinned World Bank response is WORLD_BANK_POPULATION_2024.json. The importer maps the Kosovo catalog ID XK explicitly to World Bank code XKX. The coverage ledger reports 43 World Bank annual estimates, three Eurostat ADM0 observations, and five catalog entries without an ADM0 runtime snapshot: AX, GG, JE, PL, and VA. The Polish GUS ADM1 snapshots remain available and sum to 37,489,087. The World Bank Channel Islands aggregate CHI is not redistributed to Guernsey or Jersey. No missing value is replaced by zero. The source and runtime files total about 100 KB.

The World Bank series is available under [CC BY 4.0](https://datacatalog.worldbank.org/public-licenses#cc-by). Metadata records the series identifier, annual period, source update date, access date, attribution, source checksum, and runtime checksum. Recreate it offline with `tools/data/import_world_bank_population.py`; refresh the source separately with `tools/data/download_world_bank_population.py`.
