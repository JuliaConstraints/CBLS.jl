using PerfChecker, BenchmarkTools

features = [FeatureSpec(Symbol(family, "_", mode);
                entrypoint = joinpath(@__DIR__, "counting", "$(family)_$(mode).jl"),
                oracle = OracleSpec(function_name = :perf_validate, required = true),
                options = Dict(:samples => 30, :evals => 1, :seconds => 0.5)
            ) for family in (:count, :nvalues, :cardinality)
            for mode in (:adapter, :direct)]
mktempdir() do worker
    # PerfChecker develops CBLS from source in its isolated copy of this seed.
    write(joinpath(worker, "Project.toml"), """
        [deps]
        BenchmarkTools = "6e4b80f9-dd63-53aa-95a3-0cdb28fa8baf"

        [compat]
        BenchmarkTools = "1"
        """)
    suite = SoftwareSuite(:cbls_xcsp3_counting,
        [PackageSuite("CBLS";
            worker_environment = worker, source = dirname(@__DIR__), versions = VersionNumber[],
            features)])
    result = run_suite(suite; strict = false, overrides = Dict(:threads => 1))
    reports = joinpath(@__DIR__, "results", "counting")
    write_suite_reports(result, reports)
    show(stdout, MIME("text/plain"), suite_summary(result))
    println()
    suite_passed(result) || error("counting performance qualification failed")
end
