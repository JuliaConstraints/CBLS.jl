# CBLS performance suites

Run from the CBLS checkout with Julia 1.12 or later and registries containing
the compatible JuliaConstraints releases. The performance project selects this
checkout through its `[sources]` entry. No sibling repositories are needed.

```sh
julia --startup-file=no --project=perf -e 'using Pkg; Pkg.instantiate()'
julia --startup-file=no --project=perf --threads=1 perf/run_counting.jl
julia --startup-file=no --project=perf --threads=1 perf/run_core.jl
```

PerfChecker 1.2 runs in the controller. Both runners prepare a temporary
BenchmarkTools worker project and select the local CBLS source for measurement.
Each family requires `perf_validate` as its correctness oracle. Compilation,
process creation and fixture setup happen outside the measured workload.

## XCSP3 counting adapters

Each of six cases evaluates 192 assignments (64 repetitions for each of list
sizes 3, 12 and 48). Adapter and direct-kernel pairs call the same selected
`Constraints.make_penalty` evaluator. Static direct-call parameters are prepared
outside measurement; the adapter must unpack its variable parameters on each
call. Validation checks equality with the direct evaluator and its zero set
against an independent oracle before measurement. The larger exhaustive semantic
coverage lives in `test/xcsp3_counting.jl`.

The workload is pure and fixed, with no early exit, optimization objective or
search-quality comparison. Dynamic parameter changes are checked by regression
tests, not by this repeated-assignment microbenchmark. The suite does not claim
multithread scaling or complete MOI conformance.

Reports and raw observations go to ignored `perf/results/counting/`. Every run
gets a separate bundle; the top-level summary points to the most recent run.
Do not pool samples across these bundles when comparing code revisions.

## Local checkpoint — 5 September 2026

Final isolated bundle: `run-3e05a3b0-89c2-4fe3-854c-c6e9a3e6dd33`.
30 samples per case; times below are medians for the entire 192-call batch.

| Family | Adapter, µs | Direct kernel, µs | Bytes per batch, either path | Allocations per batch, either path |
|---|---:|---:|---:|---:|
| count | 4.6 | 3.6 | 0 | 0 |
| nValues | 17.7 | 18.1 | 61,440 | 768 |
| cardinality | 35.2 | 28.8 | 224,256 | 3,840 |

No threshold-based historical regression claim is made. Earlier diagnostic runs
found the filtered-iterator path for nValues particularly costly on SubArray;
the final implementation shares a direct counting loop with the reference
penalty. Cardinality retains its existing kernel allocations and an observed
adapter-time overhead, both explicitly left for future optimization.

Correctness qualification at this checkpoint: 33,267 targeted CBLS tests,
68,911 CPE tests, 18,236 targeted Constraints nValues tests. The CPE strict
documentation build passes. The full CBLS MOI suite remains the post-core gate.

## Structural core and MOI follow-through

`julia --startup-file=no --project=perf perf/run_core.jl` measures six
representative structural paths: intension, regular, noOverlap, cumulative,
slide and knapsack. Each sample performs 192 evaluations across sizes 3, 12
and 48, half satisfying and half violating assignments. Setup asserts the
independent fixture truth values; every measured checksum is validated.
Thirty samples, one process and one thread are used. Run in isolation, not
concurrently with test compilation or another benchmark.

Results are written to ignored `perf/results/core/`, with independent bundles.
This measures evaluation cost, **not** learned-penalty quality, solve time or
parallel scaling. Boolean fallbacks remain labelled as such in the docs.

The subsequent full local CBLS suite passes 43,454 checks (including Aqua with
no allowed piracy, legacy JuMP interfaces, structural oracles and MOI
lifecycle tests). The Constraints suite passes 105,930 checks. Direct deletion
and constraint modification are deliberately unsupported; test coverage
checks the corresponding MOI exceptions instead of suppressing errors.

Final structural measurement: baseline bundle
`run-6d7577e6-0c16-47c9-bbe2-c492d2ed2636`, candidate bundle
`run-332325e8-522a-40bc-a5d1-d6f69dcf5b77`. The workload and 30-sample protocol
are unchanged. Regular's observed median decreases from 621.2 to 478.65 µs
per 192-call batch (23%); allocated bytes decrease from 1,752,752 to 256,688
(85%). This is an exploratory same-machine before/after measurement, not a
threshold-qualified statistical regression verdict. Final medians for the
other families are intension 92.1, noOverlap 18.2, cumulative 85.4, slide 128.8,
knapsack 41.9 µs per batch. All six checksums pass.

After the language-indexing and legacy-objective refinements, the targeted
four-thread suite passes 43,439 checks. The CPE full suite passes 68,931.
The documentation contains the rendered plot and CSV summary; regenerate them
with its `docs/scripts/core_perf_plot.mjs` against the two observation files.

## Repeated MathOptInterface searches

Use PerfChecker 1.2 in the performance environment. No sibling repositories
are needed for these two scenarios.

```sh
julia --project=perf -e 'using Pkg; Pkg.instantiate()'
julia --project=perf --threads=1 perf/run_reuse.jl
```

The measured operation repeats `MOI.optimize!` on an existing optimizer
with four or 32 enumerated variables. Two warm-up calls precede measurement.
Each run must perform 64 iterations, stop at the iteration limit and
return a feasible assignment whose first variable equals the objective.

## XCSP3 update cycles

The same runner also measures 64 candidate, commit and rollback cycles on
48 variables for sum, noOverlap and cumulative. Setup checks the initial and
changed assignments with the full evaluator and requires an incremental state.
Each measured block must restore the initial state and match the expected total.

For CPU and wall-time sampling, group multiple blocks into longer operations.
Their durations are not comparable to the single-block timing measurements.
Run the following from the CBLS checkout in Julia with `--project=perf`.

```julia
include("perf/run_reuse.jl")
profiles = update_profiles()
reports = joinpath(profiles.root, "reports")
PerfChecker.foreach_scenario_run(profiles; samples = 3, reports) do bundle
    @assert PerfChecker.bundle_passed(bundle)
    @show bundle.manifest["scenario_evidence"]["profile_samples"]
end
cases = catalog()
for spec in cases.scenarios
    startswith(spec.id, "cbls-updates-") || continue
    bundle = PerfChecker.run_scenario_allocations(cases, spec; reports)
    @assert PerfChecker.bundle_passed(bundle)
end
```

The line allocation trace includes preparation and verification. Use
`profile_alloc` for the allocation count and bytes of the measured operation.
