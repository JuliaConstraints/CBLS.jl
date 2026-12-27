using PerfChecker, BenchmarkTools

families = (:intension, :regular, :no_overlap, :cumulative, :slide, :knapsack)
features = [FeatureSpec(
                family; entrypoint = joinpath(@__DIR__, "core", string(family) * ".jl"),
                options = Dict(:samples => 30, :evals => 1, :seconds => 0.5),
                oracle = OracleSpec(function_name = :perf_validate, required = true))
            for family in families]
mktempdir() do worker
    # PerfChecker develops CBLS from source in its isolated copy of this seed.
    write(joinpath(worker, "Project.toml"), """
        [deps]
        BenchmarkTools = "6e4b80f9-dd63-53aa-95a3-0cdb28fa8baf"

        [compat]
        BenchmarkTools = "1"
        """)
    suite = SoftwareSuite(:cbls_xcsp3_structural,
        [PackageSuite("CBLS"; worker_environment = worker, source = dirname(@__DIR__),
            versions = VersionNumber[], features)])
    result = run_suite(suite; strict = false, overrides = Dict(:threads => 1))
    write_suite_reports(result, joinpath(@__DIR__, "results", "core"))
    show(stdout, MIME("text/plain"), suite_summary(result))
    println()
    suite_passed(result) || error("core performance qualification failed")
end
