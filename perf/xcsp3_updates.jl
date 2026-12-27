module XCSP3Updates

import CBLS
import XCSP3
import ConstraintProgrammingExtensions

const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
import Constraints as C
import MathOptInterface as MOI

function prepare(family, n)
    opt = CBLS.Optimizer()
    vars = MOI.add_variables(opt, n)
    for v in vars
        MOI.add_constraint(opt, v, CBLS.DiscreteSet(collect(1:n)))
    end
    x = collect(1:n)
    set = if family == "sum"
        XCSP3CPE.XCSP3Sum(n; condition = XCSP3CPE.XCSP3Condition(:eq, sum(x)))
    elseif family == "no_overlap"
        XCSP3CPE.XCSP3NoOverlap(
            n; origins = XCSP3CPE.XCSP3Positions(1:n), lengths = ones(Int, n))
    elseif family == "cumulative"
        XCSP3CPE.XCSP3Cumulative(
            n; origins = XCSP3CPE.XCSP3Positions(1:n), lengths = ones(Int, n),
            heights = ones(Int, n), condition = XCSP3CPE.XCSP3Condition(:le, 1))
    else
        error("Unknown update scenario")
    end
    idx = MOI.add_constraint(opt, MOI.VectorOfVariables(vars), set)
    model = CBLS._prepare_xcsp3_domains!(opt, deepcopy(opt.backend_model))
    f = CBLS.LS.get_constraint(model, idx.value).f
    state = C.initialize_invariant(f, x)
    @assert C.supports_incremental(state)
    @assert f(x) == 0 && f([2; x[2:end]]) == 1
    return (; state, change = C.InvariantChange(1, 1, 2))
end

function operation(ctx)
    total = 0.0
    for _ in 1:64
        total += C.candidate_value(ctx.state, ctx.change)
        total += C.commit_changes!(ctx.state, ctx.change)
        total += C.rollback_changes!(ctx.state, ctx.change)
    end
    return total
end

verify(ctx, result) = result == 128 && C.invariant_value(ctx.state) == 0

function make_case(params)
    family = String(params["family"])
    n = Int(params["variables"])
    return (; prepare = () -> prepare(family, n), operation, verify)
end

end
