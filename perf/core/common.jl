using CBLS
const CPE = CBLS.CPE

function perf_setup()
    result = []
    P, V, E, C = CPE.XCSP3Position, CPE.XCSP3Positions, CPE.XCSP3Expression,
    CPE.XCSP3Condition
    for n in (3, 12, 48)
        if FAMILY == :intension
            set = CPE.XCSP3Intension(
                n; expression = E(:eq, E(:add, (P(i) for i in 1:n)...), n))
            good = ones(Int, n)
            bad = copy(good)
            bad[1] = 2
        elseif FAMILY == :regular
            set = CPE.XCSP3Regular(
                n; list = V(1:n), transitions = [(i, 1, i + 1) for i in 0:(n - 1)],
                start = 0, final = [n])
            good = ones(Int, n)
            bad = copy(good)
            bad[end] = 2
        elseif FAMILY == :no_overlap
            set = CPE.XCSP3NoOverlap(2n; origins = V(1:n), lengths = V((n + 1):(2n)))
            good = [collect(0:2:(2(n - 1))); fill(2, n)]
            bad = copy(good)
            bad[2] = 0
        elseif FAMILY == :cumulative
            set = CPE.XCSP3Cumulative(3n + 1; origins = V(1:n), lengths = V((n + 1):(2n)),
                heights = V((2n + 1):(3n)), condition = C(:le, P(3n + 1)))
            good = [collect(0:2:(2(n - 1))); fill(2, n); ones(Int, n); 1]
            bad = copy(good)
            bad[2] = 0
        elseif FAMILY == :slide
            set = CPE.XCSP3Slide(n; lists = (V(1:n),), offsets = [1], collects = [2],
                template = CPE.XCSP3AllDifferent(2))
            good = mod.(collect(1:n), 2)
            bad = copy(good)
            bad[2] = bad[1]
        elseif FAMILY == :knapsack
            set = CPE.XCSP3Knapsack(
                n; list = V(1:n), weights = ones(Int, n), profits = fill(2, n),
                weight_condition = C(:le, n), profit_condition = C(:ge, 2n))
            good = ones(Int, n)
            bad = copy(good)
            bad[1] = 2
        else
            error("unknown performance fixture")
        end
        f = CBLS._xcsp3_evaluator(set)
        @assert f(good) == 0
        @assert f(bad) > 0
        push!(result, (; f, assignment = good, reference = f(good)))
        push!(result, (; f, assignment = bad, reference = f(bad)))
    end
    return result
end
perf_sample_setup(state) = state
function evaluate_batch(f::F, x) where {F}
    total = 0.0
    for _ in 1:32
        total += f(x)
    end
    return total
end
perf_workload(state) = sum(case -> evaluate_batch(case.f, case.assignment), state)
function perf_validate(state, result)
    isfinite(result) && result == 32sum(case.reference for case in state)
end
