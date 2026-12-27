using Test

# These smoke models use bounded integer variables and a heuristic search.
# A time/iteration limit can legitimately leave the search without a witness.
function check_integer_result(model)
    status = JuMP.termination_status(model)
    if JuMP.has_values(model)
        @test JuMP.result_count(model) == 1
        @test JuMP.primal_status(model) == JuMP.MOI.FEASIBLE_POINT
        @test status in (JuMP.MOI.LOCALLY_SOLVED, JuMP.MOI.SOLUTION_LIMIT,
            JuMP.MOI.ITERATION_LIMIT, JuMP.MOI.TIME_LIMIT)
        solver = JuMP.unsafe_backend(model).solver
        incumbent = CBLS.LS.best_values(solver)
        for variable in JuMP.all_variables(model)
            x = JuMP.value(variable)
            @test isinteger(x) &&
                  JuMP.lower_bound(variable) <= x <= JuMP.upper_bound(variable)
            @test x == incumbent[JuMP.optimizer_index(variable).value]
        end
        # Re-evaluate the published assignment, independently of cached scores.
        @test iszero(CBLS.LS.compute_costs(
            solver.model, incumbent, CBLS.LS._icn_workspace(solver.state)))
    else
        @test status in (JuMP.MOI.TIME_LIMIT, JuMP.MOI.ITERATION_LIMIT)
        @test JuMP.primal_status(model) == JuMP.MOI.NO_SOLUTION
        @test JuMP.result_count(model) == 0
    end
end
