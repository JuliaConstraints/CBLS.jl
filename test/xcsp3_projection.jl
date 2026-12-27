module XCSP3ProjectionTests
using Test, XCSP3, Constraints, CBLS, ConstraintProgrammingExtensions
const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
import LocalSearchSolvers as LS
import MathOptInterface as MOI
include(pkgdir(XCSP3, "perf", "variant_cases.jl"))

@testset "XCSP3 via CPE and MOI.copy_to" begin
    checked = 0
    cases = variant_cases()
    @test length(cases) == 90
    for case in cases
        @testset "$(case.family) / $(case.variant)" begin
            instance = parse_instance(case.xml)
            plan = XCSP3.prepare_finite_integer_verifier(
                instance; max_assignments = 100_000)
            source = XCSP3.cpe_model(instance)
            opt = CBLS.Optimizer()
            mapping = MOI.copy_to(opt, source.model)
            m = opt.backend_model
            CBLS._prepare_search_domains!(opt, m)
            @test LS.length_vars(m) == length(plan.variables)
            x = zeros(Int, length(plan.variables))
            order = [mapping[source.variables[n]].value for n in plan.variables]
            for row in Iterators.product(plan.values...)
                x[order] .= row
                expected = plan.feasible(Dict(zip(plan.variables, row)))
                @test iszero(LS.compute_costs(m, x, nothing)) == expected
                checked += 1
            end
        end
    end
    @test checked == 2766
end
end
