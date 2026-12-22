using Test, CBLS, Constraints
import MathOptInterface as MOI
import LocalSearchSolvers as LS

@testset "Shared native and MOI penalties" begin
    library = PenaltyLibrary()
    register_penalty!(library, :all_different, :learned, x -> 0.0; preferred = true)
    native = LS.model(; penalties = library)
    vars = [LS.variable!(native) for _ in 1:3]
    ci = LS.constraint!(native, :all_different, vars)
    opt = CBLS.Optimizer(; penalties = library)
    for _ in 1:2
        indices = MOI.add_variables(opt, 3)
        idx = MOI.add_constraint(opt, MOI.VectorOfVariables(indices), MOI.AllDifferent(3))
        for (m, i) in ((native, ci), (opt.backend_model, idx.value))
            f = LS.get_constraint(m, i).f
            @test f isa LS.GuardedPenalty
            @test iszero(f([1, 2, 3]))
            @test f([1, 1, 3]) > 0
        end
        MOI.empty!(opt)
    end
end

import JuMP
import MetaStrategist

@testset "One policy decision per posted constraint" begin
    library = PenaltyLibrary()
    register_penalty!(
        library, penalty_profile(:all_different, :repair); evaluation_cost = 2)
    register_penalty!(
        library, penalty_profile(:all_different, :pair_conflicts); evaluation_cost = 1)
    choices = Symbol[]
    choose = function (context, candidates)
        selected = MetaStrategist.policy(context, candidates)
        push!(choices, selected)
        return selected
    end
    native = LS.model(; penalties = library, penalty_policy = choose)
    idx = [LS.variable!(native) for _ in 1:3]
    LS.constraint!(native, :all_different, idx)
    jump = JuMP.Model()
    JuMP.@variable(jump, x[1:3])
    JuMP.@constraint(jump, x in CBLS.AllDifferent())
    opt = CBLS.Optimizer(; penalties = library, penalty_policy = choose)
    MOI.copy_to(opt, JuMP.backend(jump))
    @test choices == [:pair_conflicts, :pair_conflicts]
    for m in (native, opt.backend_model)
        @test LS.compute_costs(m, [1, 1, 1], nothing) == 3
        @test LS.compute_costs(m, [1, 2, 3], nothing) == 0
    end
    @test length(choices) == 2

    # An explicit callback owns its order and bypasses the policy.
    direct = CBLS.Penalty(v -> abs(2v[1] - v[2]))
    set = JuMP.moi_set(direct, 2)
    @test copy(set).dimension == 2
    source = MOI.Utilities.UniversalFallback(MOI.Utilities.Model{Float64}())
    vars = MOI.add_variables(source, 2)
    MOI.add_constraint(source, MOI.VectorOfVariables(reverse(vars)), set)
    MOI.empty!(opt)
    MOI.copy_to(opt, source)
    @test LS.compute_costs(opt.backend_model, [2, 1], nothing) == 0
    @test LS.compute_costs(opt.backend_model, [1, 2], nothing) == 3
    @test length(choices) == 2
end

@testset "MOIPenalty preserves compiled workspaces through JuMP copy" begin
    CN = LS.CompositionalNetworks
    function compile_fixture(layers, operations; parameters, parameter_values = (;))
        network = CN.ICN(; layers, parameters, parameter_values,
            connection = UInt32.(eachindex(layers)))
        fill!(network.weights.parent, false)
        offset = 0
        for (layer, selected) in zip(network.layers, operations)
            for operation in selected
                position = findfirst(==(operation), collect(keys(layer.fn)))
                network.weights.parent[offset + position] = true
            end
            offset += length(layer.fn)
        end
        return CN.composition(network)
    end

    function check_workspace(compiled, kind, order, parameters, assignments)
        n = length(order)
        requirement = CN.composition_workspace_requirements(compiled, n)
        @test requirement.kind === kind
        native = LS.model()
        for _ in 1:n
            LS.variable!(native, LS.domain(0:5))
        end
        LS.constraint!(native, compiled, order; parameters...)
        evaluator = LS.get_constraint(native, 1).f

        jump = JuMP.Model()
        JuMP.@variable(jump, 0<=x[1:n]<=5, Int)
        reference = JuMP.@constraint(jump, x[order] in CBLS.Penalty(evaluator))
        set = JuMP.constraint_object(reference).set
        @test set isa CBLS.MOIPenalty
        @test set.dimension == n
        opt = CBLS.Optimizer()
        MOI.copy_to(opt, JuMP.backend(jump))
        copied = LS.get_constraint(opt.backend_model, 1)
        @test copied.vars == order
        @test LS._workspace_kind(copied.f) === kind

        native_state = LS.state(native)
        cbls_state = LS.state(opt.backend_model)
        if kind === :matrix
            @test size(cbls_state.icn_computations) == (n, requirement.columns)
        elseif kind === :events
            @test size(cbls_state.icn_computations) == (0, 0)
            @test length(cbls_state.icn_events[n].events) == 2n
        else
            @test size(cbls_state.icn_computations) == (0, 0)
            @test isempty(cbls_state.icn_events)
        end
        for assignment in assignments
            local_values = assignment[order]
            X = CN.composition_workspace(compiled, n)
            expected = kind === :none ?
                       Base.invokelatest(compiled, local_values; parameters...) :
                       Base.invokelatest(compiled, local_values; X = X, parameters...)
            @test LS.compute_costs(native, assignment, LS._icn_workspace(native_state)) ==
                  expected
            @test LS.compute_costs(opt.backend_model, assignment,
                LS._icn_workspace(cbls_state)) == expected
        end
    end

    scalar_layers = [CN.Transformation, CN.Arithmetic, CN.Aggregation, CN.Comparison]
    parameter_names = [:dom_size, :numvars, :val, :vals]
    workspace_free = compile_fixture(scalar_layers,
        ((:id,), (:sum,), (:sum,), (:id,)); parameters = parameter_names)
    matrix_penalty = compile_fixture(scalar_layers,
        ((:id, :count_equal), (:product,), (:sum,), (:id,)); parameters = parameter_names)
    parameters = (; dom_size = 3, numvars = 3, val = 2, vals = (1, 3))
    event_parameters = (; pair_vars = [2 3; 1 1], op = (<=), val = 1)
    event_penalty = compile_fixture(
        [CN.EventMap, CN.SegmentMap, CN.Arithmetic, CN.Aggregation, CN.Comparison],
        ((:weighted_interval_segments,), (:loads,), (:sum,), (:maximum,),
            (:condition_residual,)); parameters = collect(keys(event_parameters)),
        parameter_values = event_parameters)

    check_workspace(workspace_free, :none, [3, 1, 2], parameters,
        ([1, 2, 3], [3, 1, 2]))
    check_workspace(matrix_penalty, :matrix, [3, 1, 2], parameters,
        ([1, 2, 3], [3, 1, 2]))
    check_workspace(event_penalty, :events, [2, 1], event_parameters,
        ([0, 2], [2, 0]))
end

@testset "MOI penalty parameters and incremental restoration match native" begin
    library = PenaltyLibrary()
    parameters = (; op = (==), pair_vars = [2, 3, 4], val = 10)
    register_penalty!(library, penalty_profile(:sum, :value);
        signature = keys(parameters), preferred = true)
    order = [3, 1, 2]
    native = LS.model(; penalties = library)
    for _ in 1:3
        LS.variable!(native, LS.domain(0:5))
    end
    LS.constraint!(native, :sum, order; parameters...)

    jump = JuMP.Model()
    JuMP.@variable(jump, 0<=x[1:3]<=5, Int)
    reference = JuMP.@constraint(jump, x[order] in CBLS.Sum(; parameters...))
    @test JuMP.constraint_object(reference).set isa CBLS.MOISum
    opt = CBLS.Optimizer(; penalties = library)
    MOI.copy_to(opt, JuMP.backend(jump))

    assignment = [1, 2, 3]
    observed = []
    for model in (native, opt.backend_model)
        constraint = LS.get_constraint(model, 1)
        @test constraint.vars == order
        local_values = assignment[constraint.vars]
        expected_original = Constraints.penalty_f(:sum, :value)(local_values; parameters...)
        @test LS.compute_costs(model, assignment, nothing) == expected_original
        invariant = Constraints.initialize_invariant(constraint.f, local_values)
        original = Constraints.invariant_value(invariant)
        @test original == expected_original
        change = Constraints.InvariantChange(1, local_values[1], local_values[1] + 1)
        candidate_values = copy(local_values)
        candidate_values[change.position] = change.new_value
        expected_candidate = Constraints.penalty_f(:sum, :value)(
            candidate_values; parameters...)
        @test Constraints.candidate_value(invariant, (change,)) == expected_candidate
        @test Constraints.invariant_value(invariant) == original
        @test Constraints.commit_changes!(invariant, (change,)) == expected_candidate
        @test Constraints.rollback_changes!(invariant, (change,)) == original
        push!(observed, (original, expected_candidate))
    end
    @test observed[1] == observed[2]
end

@testset "Representation costs and replay across MOI copies" begin
    library = PenaltyLibrary()
    register_penalty!(library, penalty_profile(:all_different, :repair);
        preparation_cost = 0, evaluation_cost = 4)
    register_penalty!(library, penalty_profile(:all_different, :pair_conflicts);
        preparation_cost = 10, evaluation_cost = 1)
    choose = MetaStrategist.select_representation
    native = LS.model(;
        penalties = library, penalty_policy = choose, penalty_evaluations = 100)
    idx = [LS.variable!(native) for _ in 1:3]
    ci = LS.constraint!(native, :all_different, idx)
    selection = LS.penalty_selection(native, ci)
    @test selection.reason === :policy
    @test selection.candidate.name === :pair_conflicts
    @test selection.decision.trace.estimated_cost == 110
    @test LS.penalty_selection(deepcopy(native), ci).decision.trace ==
          selection.decision.trace
    source = JuMP.Model()
    JuMP.@variable(source, x[1:3])
    JuMP.@constraint(source, x in CBLS.AllDifferent())
    opt = CBLS.Optimizer(;
        penalties = library, penalty_policy = choose, penalty_evaluations = 100)
    for _ in 1:2
        MOI.copy_to(opt, JuMP.backend(source))
        @test LS.penalty_selection(opt.backend_model, 1).decision.trace ==
              selection.decision.trace
        MOI.empty!(opt)
        @test isnothing(LS.penalty_selection(opt.backend_model, 1))
    end
    short = CBLS.Optimizer(; penalties = library, penalty_policy = choose)
    MOI.copy_to(short, JuMP.backend(source))
    @test LS.penalty_selection(short.backend_model, 1).candidate.name === :repair
    @test_throws ArgumentError LS.model(; penalty_evaluations = -1)
end
