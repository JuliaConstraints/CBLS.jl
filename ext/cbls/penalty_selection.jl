# Specialized penalty selection for the XCSP3 carriers carried by XCSP3CPEExt.
# These methods extend the CBLS dispatch hooks; sessions without this
# extension keep the generic fallbacks.

function _semantic_penalty(s::XCSP3CPE.XCSP3AllDifferent)
    (:all_different, _exception_parameters(s.except))
end

function _semantic_penalty(s::XCSP3CPE.XCSP3Sum)
    s.coefficients isa XCSP3CPE.XCSP3Variables && return nothing
    s.condition.operand isa XCSP3CPE.XCSP3Constant || return nothing
    op = _xcsp3_operator(s.condition.operator)
    return (
        :sum, (; op, val = s.condition.operand.value, pair_vars = s.coefficients.values))
end

function _semantic_penalty(s::XCSP3CPE.XCSP3Core{K}) where {K}
    K in (:sum, :all_different, :all_equal) || return nothing
    args = s.arguments
    list = get(args, :list, nothing)
    list isa XCSP3CPE.XCSP3Positions && list.indices isa AbstractVector || return nothing
    if K === :sum
        condition = args.condition
        condition.operand isa XCSP3CPE.XCSP3Constant || return nothing
        condition.operator in (:eq, :ne, :lt, :le, :gt, :ge) || return nothing
        params = (; op = _xcsp3_operator(condition.operator), val = condition.operand.value)
        coefficients = get(args, :coefficients, nothing)
        if !isnothing(coefficients)
            coefficients isa AbstractVector || return nothing
            for coefficient in coefficients
                coefficient isa Integer || return nothing
            end
            params = (; params..., pair_vars = collect(coefficients))
        end
        return (K, params)
    end
    exceptions = get(args, :except, nothing)
    isnothing(exceptions) || isempty(exceptions) ||
        begin
            K === :all_different && all(x -> x isa Integer, exceptions) || return nothing
            return (K, (; vals = collect(exceptions)))
        end
    return (K, (;))
end

function _selected_constraint_vars(set::XCSP3CPE.XCSP3Core, vars)
    return vars[set.arguments.list.indices]
end
