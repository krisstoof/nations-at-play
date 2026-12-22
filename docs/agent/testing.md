# Verification

- For baseline and iteration, pass one or more exact test paths to a single import, e.g. `python tools/run_tests.py --suite tests/simulation/run_migration_tests.gd --suite tests/ui/run_region_comparison_tests.gd`. Use the project venv on Windows. Do not repeat unrelated suites.
- The runner already configures the bundled Windows CA. For an import failure inspect the first failing diagnostic and exit code. Reproduce with a focused run after addressing the cause. Never suppress a FAIL or treat a warning as a reason to repeat a successful run. Continue independent work while tests run.
- Run `python tools/run_tests.py` once after the final code changes. A focused result cannot replace this check. Add --real for generated data. See docs/testing/TESTING.md. Check individual diagnostics and skips even on exit 0. PR validation covers offline suites only. It cannot certify real datasets, graphical behavior or release readiness.
- For performance-sensitive changes run `python tools/run_tests.py --benchmarks`. Compare medians of at least three comparable runs per revision on the same setup. Report workload, units and variance, investigate slowdowns over 10%. Separate simulation tick, month close, FPS and RAM. Use available 16/380/1000 fixtures and scale further only when relevant and supported.

For mixed changes apply all relevant checks in [GIS](gis.md), [simulation](simulation.md) and [player feedback](player.md). Follow [delivery](delivery.md) for diff review and evidence.
