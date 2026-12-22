using JuMP

@testset "JuMP extension preserves vector sets and objective variable order" begin
    @test Base.get_extension(CBLS, :CBLSJuMPExt) !== nothing
    model = Model()
    @variable(model, x[1:2] in CBLS.AllDifferent())
    constraint = @constraint(model, x in CBLS.AllDifferent())
    @test constraint_object(constraint).set isa CBLS.MOIAllDifferent
    @test JuMP.MOI.dimension(constraint_object(constraint).set) == 2
    for sign in (JuMP.Nonnegatives(), JuMP.Nonpositives())
        signed = JuMP.build_constraint(error, x, sign, CBLS.AllDifferent())
        @test signed.set isa CBLS.MOIAllDifferent
    end
    objective = ScalarFunction(sum, reverse(x))
    @test objective.X.variables == JuMP.index.(reverse(x))
    @test ScalarFunction(sum, x[1]).X.variables == [JuMP.index(x[1])]
    @objective(model, Min, objective)
    @test objective_function(model).X.variables == objective.X.variables
end

@testset "JuMP: constraints" begin
    m = Model(CBLS.Optimizer)
    set_optimizer_attribute(m, "iteration", 20)
    set_time_limit_sec(m, 2.0)
    set_silent(m)

    err = _ -> 1.0
    concept = _ -> true

    @variable(m, 1≤X[1:10]≤4, Int)

    @constraint(m, X in CBLS.Penalty(err))
    @constraint(m, X in Intention(concept))

    optimize!(m)
    @test result_count(m) == 0
end

@testset "JuMP: basic opt" begin
    model = Model(CBLS.Optimizer)

    set_optimizer_attribute(model, "iteration", 100)
    @test get_optimizer_attribute(model, "iteration") == 100
    set_time_limit_sec(model, 5.0)
    @test time_limit_sec(model) == 5.0
    set_optimizer_attribute(model, "threads", 2)
    @test get_optimizer_attribute(model, "threads") == 2
    T = Dict(2 => 3, 3 => 1)
    set_optimizer_attribute(model, "process_threads_map", T)
    @test get_optimizer_attribute(model, "process_threads_map") == T
    # Attribute round-trip above must not launch unallocated remote workers.
    set_optimizer_attribute(model, "process_threads_map", Dict{Int, Int}())

    @variable(model, 0≤x≤20, Int)
    @variable(model, y in DiscreteSet(0:20))

    @constraint(model, [x, y] in Intention(v -> 6v[1] + 8v[2] >= 100))
    @constraint(model, [x, y] in Intention(v -> 7v[1] + 12v[2] >= 120))

    objFunc = v -> 12v[1] + 20v[2]
    @objective(model, Min, ScalarFunction(objFunc))

    optimize!(model)

    @info "JuMP: basic opt" value(x) value(y) (12 * value(x)+20 * value(y)) solve_time(model) termination_status(model)
    @info solution_summary(model)

    @info "testing objective printing" model
end
