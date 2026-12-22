# Compilation of positional arguments happens once, outside the search loop.
"""
    CoreConstant(value)

Compiled XCSP3 argument independent of the candidate assignment. The payload is
retained by reference and returned directly by `_resolve_core`.
"""
struct CoreConstant{T}
    value::T
end
"""
    CoreArray(arguments)

Array of compiled descriptors containing assignment-dependent entries. Resolve
each entry when evaluating a candidate; unlike a constant array, this produces
a mapped array for the current assignment.
"""
struct CoreArray{A}
    arguments::A
end
"""
    CoreExpression(operator::Symbol, arguments)

Compiled XCSP3 expression with recursively bound operands. Logical operators
short-circuit in `_resolve_core`; other operators use `Constraints.core_expression`.
"""
struct CoreExpression{A}
    operator::Symbol
    arguments::A
end

"""
    _bind_core(value)

Compile CPE positional/expression descriptors without reading any assignment.
Keep positions as descriptors, wrap literals as `CoreConstant`, recursively
bind tuples/arrays/named tuples, and collapse all-constant tuples/arrays. Stars
become `nothing`; nested MOI sets become evaluators built from copied sets.
Constant payloads may share storage with the supplied arguments.
"""
_bind_core(value) = CoreConstant(value)
_bind_core(value::XCSP3CPE.XCSP3Position) = value
_bind_core(value::XCSP3CPE.XCSP3Positions) = value
_bind_core(::XCSP3CPE.XCSP3Star) = CoreConstant(nothing)
_bind_core(value::XCSP3CPE.XCSP3Constant) = _bind_core(value.value)
_bind_core(value::XCSP3CPE.XCSP3Constants) = _bind_core(value.values)
_bind_core(value::XCSP3CPE.XCSP3ValueSet) = CoreConstant(value.values)
_bind_core(value::XCSP3CPE.XCSP3Interval) = CoreConstant((value.lower):(value.upper))
function _bind_core(value::XCSP3CPE.XCSP3Condition)
    (CoreConstant(value.operator), _bind_core(value.operand))
end
function _bind_core(value::XCSP3CPE.XCSP3Expression)
    CoreExpression(value.operator, map(_bind_core, value.arguments))
end
function _bind_core(value::Tuple)
    entries = map(_bind_core, value)
    return all(x -> x isa CoreConstant, entries) ?
           CoreConstant(map(x -> x.value, entries)) : entries
end
_bind_core(value::NamedTuple) = map(_bind_core, value)
function _bind_core(value::AbstractArray)
    entries = map(_bind_core, value)
    return all(x -> x isa CoreConstant, entries) ?
           CoreConstant(map(x -> x.value, entries)) : CoreArray(entries)
end
_bind_core(value::MOI.AbstractVectorSet) = CoreConstant(_xcsp3_evaluator(copy(value)))

"""
    _resolve_core(value, assignment)

Resolve compiled descriptors against a current candidate. Constants pass
through, individual positions index the assignment, position collections return
views, and compound arguments are mapped recursively. `if`, `and`, `or`, and
implication short-circuit; other expressions dispatch to Constraints.jl.
Indexing, arithmetic, and unsupported-expression errors propagate to the caller.
"""
@inline _resolve_core(value::CoreConstant, assignment) = value.value
@inline _resolve_core(value::CoreConstant{<:Integer}, ::AbstractVector{BigInt}) = value.value isa
                                                                                  Bool ?
                                                                                  value.value :
                                                                                  big(value.value)
@inline _resolve_core(value::XCSP3CPE.XCSP3Position, assignment) = assignment[value.index]
@inline _resolve_core(value::XCSP3CPE.XCSP3Positions, assignment) = view(
    assignment, value.indices)
@inline _resolve_core(values::Tuple, assignment) = map(
    x -> _resolve_core(x, assignment), values)
@inline _resolve_core(values::NamedTuple, assignment) = map(
    x -> _resolve_core(x, assignment), values)
function _resolve_core(value::CoreArray, assignment)
    map(x -> _resolve_core(x, assignment), value.arguments)
end
function _resolve_core(value::CoreExpression, assignment)
    args = value.arguments
    if value.operator == :if
        branch = Bool(_resolve_core(args[1], assignment)) ? 2 : 3
        return _resolve_core(args[branch], assignment)
    elseif value.operator == :and
        return all(x -> Bool(_resolve_core(x, assignment)), args)
    elseif value.operator == :or
        return any(x -> Bool(_resolve_core(x, assignment)), args)
    elseif value.operator == :imp
        return !Bool(_resolve_core(args[1], assignment)) ||
               Bool(_resolve_core(args[2], assignment))
    end
    return Constraints.core_expression(value.operator, _resolve_core(args, assignment))
end

"""
    XCSP3StructuralEvaluator(dimension, arguments, evaluator) <: Function

Callable structural penalty adapter with precompiled arguments. Require the
exact assignment dimension, resolve descriptors, then call the core evaluator.
Undefined arithmetic (`DivideError`, `DomainError`, `InexactError`) yields a
penalty of `1.0`; shape, type, and programming errors propagate. The accepted
`X` keyword is unused.
"""
struct XCSP3StructuralEvaluator{A, E} <: Function
    dimension::Int
    arguments::A
    evaluator::E
end
function (e::XCSP3StructuralEvaluator)(assignment; X = nothing)
    length(assignment) == e.dimension ||
        throw(DimensionMismatch("core assignment dimension"))
    try
        return e.evaluator(_resolve_core(
            e.arguments, _core_structural_assignment(e.evaluator, assignment)))
    catch error
        # Undefined arithmetic in an otherwise valid intension expression is not
        # a satisfying assignment. Shape/type/programming errors are not masked.
        error isa Union{DivideError, DomainError, InexactError} && return 1.0
        rethrow()
    end
end

_core_structural_assignment(evaluator, assignment) = assignment
function _core_structural_assignment(::Constraints.CoreEvaluator{K}, assignment) where {K}
    return K in (:minimum_arg, :maximum_arg) ? BigInt.(assignment) : assignment
end
function _xcsp3_evaluator(set::XCSP3CPE.XCSP3Core{K}) where {K}
    if K == :slide
        fixed_width = haskey(set.arguments, :fixed) ? length(set.arguments.fixed.indices) :
                      0
        sum(widen, set.arguments.collects) + fixed_width ==
        MOI.dimension(set.arguments.template) ||
            throw(DimensionMismatch("slide window and template dimensions"))
    end
    args = set.arguments
    if K === :instantiation && args.list isa XCSP3CPE.XCSP3Positions &&
       args.values isa Union{Tuple, AbstractVector} &&
       any(v -> v isa XCSP3CPE.XCSP3Star, args.values)
        # A posted partial solution constrains only concrete roles. Filter
        # positions once, retaining the original MOI dimension and aliases.
        positions = args.list.indices
        length(positions) == length(args.values) ||
            throw(DimensionMismatch("instantiation arity"))
        fixed = [i
                 for i in eachindex(positions) if !(args.values[i] isa XCSP3CPE.XCSP3Star)]
        args = (list = XCSP3CPE.XCSP3Positions(positions[fixed]),
            values = [args.values[i] for i in fixed])
    end
    arguments = _bind_core(args)
    if K in (:regular, :mdd) && arguments.transitions isa CoreConstant &&
       get(arguments, :start, CoreConstant(nothing)) isa CoreConstant &&
       get(arguments, :final, CoreConstant(nothing)) isa CoreConstant
        language = Constraints.CoreLanguage(arguments.transitions.value;
            start = get(arguments, :start, CoreConstant(nothing)).value,
            final = get(arguments, :final, CoreConstant(nothing)).value)
        arguments = merge(arguments, (; transitions = CoreConstant(language)))
    end
    return XCSP3StructuralEvaluator(MOI.dimension(set), arguments,
        Constraints.CoreEvaluator(Val(K)))
end
function _xcsp3_evaluator(set::XCSP3CPE.XCSP3AllDifferent)
    return Constraints.bind_penalty(Constraints.make_penalty(:all_different);
        vals = isempty(set.except) ? nothing : copy(set.except))
end
function _xcsp3_evaluator(set::XCSP3CPE.XCSP3Sum)
    penalty = Constraints.make_penalty(:sum)
    op = _xcsp3_operator(set.condition.operator)
    full = XCSP3SumEvaluator(set, penalty, op)
    operand = set.condition.operand
    set.coefficients isa XCSP3CPE.XCSP3Constants &&
        eltype(set.coefficients.values) === Int &&
        operand isa
        Union{XCSP3CPE.XCSP3Constant, XCSP3CPE.XCSP3Interval, XCSP3CPE.XCSP3ValueSet} ||
        return full
    target = _xcsp3_target(operand, nothing, nothing)
    bound = Constraints.bind_penalty(
        penalty; op, pair_vars = set.coefficients.values, val = target)
    return _IntegerEvaluator(full, bound)
end
MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{<:XCSP3CPE.XCSP3Core}) = true
function _add_constraint_backend!(
        optimizer::Optimizer, variables::VOV, set::XCSP3CPE.XCSP3Core)
    length(variables.variables) == MOI.dimension(set) ||
        throw(DimensionMismatch("core function/set dimension"))
    evaluator = _xcsp3_evaluator(copy(set))
    index = constraint!(
        optimizer, evaluator, map(variable -> variable.value, variables.variables))
    return CI{VOV, typeof(set)}(index)
end

# Domain-dependent parameters are prepared after model construction, but before
# solver specialization/search. They must never be inferred from an assignment.
"""
    _precedence_scope_domains(value, variables, model)

Collect a domain for each precedence-list term from positional descriptors,
constant collections, arrays, or tuples. Position arrays are flattened in Julia
column-major order. Delegate finite-domain checks to `_precedence_term_domain`
or `_precedence_position_domain`; no candidate assignment is consulted.
"""
function _precedence_scope_domains(value::XCSP3CPE.XCSP3Positions, variables, model)
    return [_precedence_position_domain(index, variables, model)
            for index in vec(value.indices)]
end
"""
    _precedence_position_domain(index, variables, model)

Return the backend domain of the MOI variable at a local scope position. Reject
continuous domains and non-real/non-finite values with `ArgumentError`, since
implicit precedence requires a finite discrete universe. The domain is not copied.
"""
function _precedence_position_domain(index, variables, model)
    variable = LS.get_variable(model, variables[index].value)
    variable.domain isa ConstraintDomains.ContinuousDomain &&
        throw(ArgumentError("implicit precedence needs finite discrete domains; supply explicit values otherwise"))
    d = LS.get_domain(variable)
    # A continuous interval is not a finite collection of precedence values.
    all(v -> v isa Real && isfinite(v), d) || throw(ArgumentError(
        "implicit precedence needs finite discrete domains; supply explicit values otherwise"))
    return d
end
"""
    _precedence_term_domain(value, variables, model)

Resolve a positional precedence term to its finite backend domain, or a real
constant to a singleton tuple. Unwrap `XCSP3Constant`; reject expressions and
other unsupported descriptors with `ArgumentError` requiring explicit values.
"""
function _precedence_term_domain(value::XCSP3CPE.XCSP3Position, variables, model)
    return _precedence_position_domain(value.index, variables, model)
end
_precedence_term_domain(value::Real, variables, model) = (value,)
function _precedence_term_domain(value::XCSP3CPE.XCSP3Constant, variables, model)
    return _precedence_term_domain(value.value, variables, model)
end
function _precedence_term_domain(value, variables, model)
    return throw(ArgumentError(
        "implicit precedence over expressions needs explicit counted values"))
end
function _precedence_scope_domains(value::Union{AbstractArray, Tuple}, variables, model)
    return [_precedence_term_domain(term, variables, model) for term in value]
end
function _precedence_scope_domains(value::XCSP3CPE.XCSP3Constants, variables, model)
    return _precedence_scope_domains(value.values, variables, model)
end

"""
    _prepare_constraint_domains!(optimizer, model, index, function_, set)

Prepare domain-sensitive XCSP3 evaluators before search. Fixed schedules
(no_overlap, cumulative) specialize only on safe integer domains; implicit
precedence rebuilds its evaluator from the scope's finite domains. Sessions
without this extension keep the CBLS no-op fallback.
"""
function _prepare_constraint_domains!(optimizer::Optimizer, model, index, function_,
        set::XCSP3CPE.XCSP3Core{K}) where {K}
    K in (:no_overlap, :cumulative) || return nothing
    prepared = _fixed_schedule(set, function_.variables, model)
    prepared === nothing && return nothing
    previous = LS.get_constraint(model, index.value)
    LS.get_constraints(model)[index.value] = LS.constraint(prepared, previous.vars)
    return nothing
end

function _prepare_constraint_domains!(optimizer::Optimizer, model, index, function_,
        set::XCSP3CPE.XCSP3Core{:precedence})
    haskey(set.arguments, :values) && return nothing
    domains = _precedence_scope_domains(set.arguments.list, function_.variables, model)
    counted_values = Constraints.core_precedence_values(domains)
    prepared = XCSP3CPE.XCSP3Precedence(MOI.dimension(set);
        merge(set.arguments, (; values = counted_values))...)
    previous = LS.get_constraint(model, index.value)
    LS.get_constraints(model)[index.value] = LS.constraint(
        _xcsp3_evaluator(prepared), previous.vars)
    return nothing
end

# XCSP3 uses exact endpoints and clips cumulative events at time zero. Only
# specialize once final domains prove that the ordinary kernels agree.
function _fixed_schedule(set::XCSP3CPE.XCSP3Core{K}, variables, model) where {K}
    full = _xcsp3_evaluator(set)
    a = full.arguments
    n = length(variables)
    n > 0 && haskey(a, :origins) && haskey(a, :lengths) || return nothing
    a.origins isa XCSP3CPE.XCSP3Positions && a.lengths isa CoreConstant ||
        return nothing
    indices = a.origins.indices
    lengths = a.lengths.value
    lengths isa AbstractArray{Int} && size(indices) == size(lengths) &&
        vec(indices) == 1:n && all(>=(0), lengths) || return nothing
    for (i, variable) in enumerate(variables)
        domain = LS.get_domain(model, variable.value)
        eltype(domain) === Int && !isempty(domain) || return nothing
        lo, hi = extrema(domain)
        K === :cumulative && lo < 0 && return nothing
        hi <= typemax(Int) - lengths[i] || return nothing
    end
    if K === :no_overlap
        dim = get(a, :dim, CoreConstant(indices isa AbstractMatrix ? size(indices, 1) : 1))
        ignore = get(a, :zero_ignored, CoreConstant(true))
        dim isa CoreConstant{Int} && dim.value > 0 && n % dim.value == 0 &&
            ignore isa CoreConstant{Bool} || return nothing
        bound = Constraints.bind_penalty(
            Constraints.make_penalty(K); pair_vars = vec(lengths),
            dim = dim.value, bool = ignore.value)
    else
        (haskey(a, :ends) || haskey(a, :machines)) && return nothing
        haskey(a, :heights) && haskey(a, :condition) && a.heights isa CoreConstant &&
            a.condition isa Tuple{CoreConstant{Symbol}, CoreConstant{Int}} ||
            return nothing
        heights = a.heights.value
        heights isa AbstractVector{Int} && lengths isa AbstractVector &&
            length(heights) == n && all(>=(0), heights) &&
            sum(widen, heights) <= typemax(Int) || return nothing
        a.condition[1].value in (:eq, :ne, :lt, :le, :gt, :ge) || return nothing
        op = _xcsp3_operator(a.condition[1].value)
        val = a.condition[2].value
        op(0, val) || return nothing
        bound = Constraints.bind_penalty(Constraints.make_penalty(K);
            pair_vars = permutedims(hcat(lengths, heights)), op, val)
    end
    return _IntegerEvaluator(full, bound)
end
