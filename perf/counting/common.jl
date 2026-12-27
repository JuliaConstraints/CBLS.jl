using CBLS
import XCSP3
const CPE = CBLS.CPE
const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
const Constraints = CBLS.Constraints
function cardinality_direct(penalty, distinct, vals, table)
    x -> penalty(x; vals = table, bool = true) + distinct(vals)
end

function perf_setup()
    map((3, 12, 48)) do n
        x = [mod(i, 3) for i in 1:n]
        vals = [0, 1]
        target = 2
        if FAMILY == :count
            set = XCSP3CPE.XCSP3Count(n; values = XCSP3CPE.XCSP3Variables(2),
                condition = XCSP3CPE.XCSP3Condition(:eq, XCSP3CPE.XCSP3Variable()))
            assignment = [x; vals; target]
            penalty = Constraints.make_penalty(:count)
            direct = Constraints.bind_penalty(penalty; vals, op = ==, val = target)
            expected = Float64(count(v -> v in vals, x) != target)
        elseif FAMILY == :nvalues
            set = XCSP3CPE.XCSP3NValues(n; except = [0],
                condition = XCSP3CPE.XCSP3Condition(:eq, XCSP3CPE.XCSP3Variable()))
            assignment = [x; target]
            penalty = Constraints.make_penalty(:nvalues)
            direct = Constraints.bind_penalty(
                penalty; vals = set.except, op = ==, val = target)
            expected = Float64(length(Set(v for v in x if v != 0)) != target)
        else
            occurs = [1, 2]
            set = XCSP3CPE.XCSP3Cardinality(n; values = XCSP3CPE.XCSP3Variables(2),
                occurs = XCSP3CPE.XCSP3Variables(2))
            assignment = [x; vals; occurs]
            table = [vals occurs occurs]
            penalty = Constraints.make_penalty(:cardinality)
            distinct = Constraints.make_penalty(:all_different)
            direct = cardinality_direct(penalty, distinct, vals, table)
            expected = Float64(!(all(v -> v in vals, x) &&
                                 all(
                j -> count(==(vals[j]), x) == occurs[j], eachindex(vals))))
        end
        adapter = CBLS._xcsp3_evaluator(set)
        # Exact magnitude is evaluator-specific; qualification checks its zero set
        # against an independent oracle and adapter equality against the same kernel.
        reference = direct(x)
        @assert iszero(reference) == iszero(expected)
        @assert adapter(assignment) == reference
        f = MODE == :adapter ? adapter : direct
        data = MODE == :adapter ? assignment : x
        (; f, assignment = data, reference)
    end
end
perf_sample_setup(state) = state # pure evaluators, no state reset required
function perf_workload(state)
    result = 0.0
    for case in state
        result += evaluate_batch(case.f, case.assignment)
    end
    return result
end
function evaluate_batch(f::F, assignment) where {F}
    result = 0.0
    for _ in 1:64
        result += f(assignment)
    end
    return result
end
function perf_validate(state, result)
    isfinite(result) && result == 64sum(case.reference for case in state)
end
