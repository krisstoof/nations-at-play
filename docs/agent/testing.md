# Verification

- Run `python tools/run_tests.py` after code changes. Add --real for generated data. See docs/testing/TESTING.md. Check individual diagnostics and skips even on exit 0. PR validation covers offline suites only. It cannot certify real datasets, graphical behavior or release readiness.
- For performance-sensitive changes run `python tools/run_tests.py --benchmarks`. Compare medians of at least three comparable runs per revision on the same setup. Report workload, units and variance, investigate slowdowns over 10%. Separate simulation tick, month close, FPS and RAM. Use available 16/380/1000 fixtures and scale further only when relevant and supported.

For mixed changes apply all relevant checks in [GIS](gis.md), [simulation](simulation.md) and [player feedback](player.md). Follow [delivery](delivery.md) for diff review and evidence.
