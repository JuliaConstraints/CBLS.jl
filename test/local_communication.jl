using JuMP

@testset "Local optimizer communication survives solve, copy and empty" begin
    LS = CBLS.LS
    options = LS.Options(;
        process_threads_map = Dict(1 => 1), iteration = (false, 32), time_limit = 60.0,
        print_level = :silent, log_mode = :silent, log_to_file = false, progress_mode = :none)
    backend = @inferred CBLS.Optimizer(; options, communication = Val(:local))
    concrete = typeof(backend)
    @test isconcretetype(concrete)
    model = JuMP.direct_model(backend)
    x = JuMP.@variable(model, set=CBLS.DiscreteSet([1, 2, 3]))
    JuMP.@objective(model, Min, x)
    for _ in 1:2
        JuMP.optimize!(model)
        @test JuMP.has_values(model) && JuMP.value(x) in (1, 2, 3)
        @test JuMP.objective_value(model) == JuMP.value(x)
        @test JuMP.objective_value(model) isa Float64
        @test LS.communication_mode(backend.solver) === Val(:local)
        @test backend.solver.rc_stop isa Base.Channel{Nothing}
        @test typeof(backend) == concrete && isempty(backend.solver.remote_runs)
    end
    CBLS.MOI.empty!(backend)
    @test CBLS.MOI.is_empty(backend)
    @test LS.communication_mode(backend.solver) === Val(:local)
    @test typeof(backend) == concrete
    @test LS.communication_mode(CBLS.Optimizer(; options).solver) === Val(:distributed)
end
