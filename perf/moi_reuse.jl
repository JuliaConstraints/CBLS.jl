module MOIReuse

import CBLS
import MathOptInterface as MOI
using Random

function prepare(n)
    Random.seed!(42)
    options = CBLS.LS.Options(; progress_mode = :none, use_progress_meter = false,
        log_to_file = false, iteration = 64, time_limit = Inf, process_threads_map = Dict(1 => 1))
    optimizer = CBLS.Optimizer(; options)
    MOI.set(optimizer, MOI.Silent(), true)
    variables = MOI.add_variables(optimizer, n)
    for variable in variables
        MOI.add_constraint(optimizer, variable, CBLS.DiscreteSet([1, 2, 3]))
    end
    MOI.set(optimizer, MOI.ObjectiveSense(), MOI.MIN_SENSE)
    MOI.set(optimizer, MOI.ObjectiveFunction{MOI.VariableIndex}(), first(variables))
    ctx = (; optimizer, variables)
    for _ in 1:2
        verify(ctx, optimize!(ctx)) || error("Incomplete warm-up search")
    end
    return ctx
end

function optimize!(ctx)
    MOI.optimize!(ctx.optimizer)
    return CBLS.LS.iterations(ctx.optimizer.solver)
end

function verify(ctx, steps)
    opt = ctx.optimizer
    steps == 64 && MOI.get(opt, MOI.TerminationStatus()) == MOI.ITERATION_LIMIT &&
        MOI.get(opt, MOI.ResultCount()) == 1 || return false
    value(v) = MOI.get(opt, MOI.VariablePrimal(), v)
    return all(v -> value(v) in 1:3, ctx.variables) &&
           MOI.get(opt, MOI.ObjectiveValue()) == value(first(ctx.variables))
end

function make_case(params)
    n = Int(params["variables"])
    return (; prepare = () -> prepare(n), operation = optimize!, verify)
end

end
