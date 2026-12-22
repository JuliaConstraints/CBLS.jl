_semantic_penalty(set) = nothing
_semantic_penalty(::MOI.AllDifferent) = (:all_different, (;))
_semantic_penalty(::CPE.AllEqual) = (:all_equal, (;))
_exception_parameters(vals) = isempty(vals) ? (;) : (; vals)
_semantic_penalty(s::MOIAllDifferent) = (:all_different, _exception_parameters(s.vals))
function _semantic_penalty(s::CPE.XCSP3AllDifferent)
    (:all_different, _exception_parameters(s.except))
end
function _semantic_penalty(s::MOISum)
    params = (; op = s.op, val = s.val)
    return (:sum, isempty(s.pair_vars) ? params : (; params..., pair_vars = s.pair_vars))
end
function _semantic_penalty(s::CPE.XCSP3Sum)
    s.coefficients isa CPE.XCSP3Variables && return nothing
    s.condition.operand isa CPE.XCSP3Constant || return nothing
    op = _xcsp3_operator(s.condition.operator)
    return (
        :sum, (; op, val = s.condition.operand.value, pair_vars = s.coefficients.values))
end

function _post_constraint!(opt, f, set)
    if f isa VOV && !isnothing(opt.backend_model.penalties)
        semantic = _semantic_penalty(set)
        if !isnothing(semantic)
            id, params = semantic
            vars = map(v -> v.value, f.variables)
            if set isa CPE.XCSP3Core
                vars = vars[set.arguments.list.indices]
            end
            selected = LS._selected_constraint(opt.backend_model, id, vars, params)
            if !isnothing(selected)
                LS._post_selected!(opt.backend_model, selected)
                return CI{VOV, typeof(set)}(LS._max_cons(opt.backend_model))
            end
        end
    end
    return _add_constraint_backend!(opt, f, set)
end

function _semantic_penalty(s::CPE.XCSP3Core{K}) where {K}
    K in (:sum, :all_different, :all_equal) || return nothing
    args = s.arguments
    list = get(args, :list, nothing)
    list isa CPE.XCSP3Positions && list.indices isa AbstractVector || return nothing
    if K === :sum
        condition = args.condition
        condition.operand isa CPE.XCSP3Constant || return nothing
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
