using PerfChecker

function catalog()
    specs = [PerfChecker.ScenarioSpec("cbls-reuse-$n";
                 source = joinpath(@__DIR__, "moi_reuse.jl"), factory = "MOIReuse.make_case",
                 requirements = ["CBLS", "MathOptInterface"], repeatable = true,
                 parameters = Dict("variables" => n),
                 collectors = [:benchmark, :chairmark, :profile_alloc]) for n in (4, 32)]
    for family in ("sum", "no_overlap", "cumulative")
        push!(specs,
            PerfChecker.ScenarioSpec("cbls-updates-$family";
                source = joinpath(@__DIR__, "xcsp3_updates.jl"), factory = "XCSP3Updates.make_case",
                requirements = ["CBLS", "MathOptInterface", "Constraints",
                    "ConstraintProgrammingExtensions", "XCSP3"],
                repeatable = true, parameters = Dict("family" => family, "variables" => 48),
                collectors = [:benchmark, :chairmark, :profile_alloc]))
    end
    return PerfChecker.ScenarioCatalog(@__DIR__, specs)
end

if abspath(PROGRAM_FILE) == @__FILE__
    PerfChecker.foreach_scenario_run(catalog();
        project = @__DIR__, reports = joinpath(@__DIR__, "reports")) do bundle
        println(bundle.manifest["qualification"])
        PerfChecker.bundle_passed(bundle) || error("Search scenario did not qualify")
    end
end

# Profile longer batches separately. A single block of 64 updates is shorter
# than a profiler tick and can otherwise yield no stacks at all.
module UpdateProfiles
include("xcsp3_updates.jl")

function batch(ctx)
    total = 0.0
    for _ in 1:(ctx.blocks)
        total += XCSP3Updates.operation(ctx.input)
    end
    return total
end

function make_case(params)
    family = String(params["family"])
    blocks = Int(params["blocks"])
    prepare = () -> (; input = XCSP3Updates.prepare(family, 48), blocks)
    verify = (ctx, result) -> XCSP3Updates.verify(ctx.input, result / ctx.blocks)
    return (; prepare, operation = batch, verify)
end
end

function update_profiles()
    specs = [PerfChecker.ScenarioSpec("cbls-updates-profile-$family";
                 source = @__FILE__, factory = "UpdateProfiles.make_case",
                 fixtures = [joinpath(@__DIR__, "xcsp3_updates.jl")],
                 requirements = ["CBLS", "MathOptInterface", "Constraints",
                     "ConstraintProgrammingExtensions", "XCSP3"],
                 repeatable = true, parameters = Dict(
                     "family" => family, "blocks" => blocks),
                 collectors = [:profile, :wall_profile])
             for (family, blocks) in (
        ("sum", 400000), ("no_overlap", 4000), ("cumulative", 1600))]
    return PerfChecker.ScenarioCatalog(@__DIR__, specs)
end
