function MOI.supports_constraint(
        ::Optimizer, ::Type{VOV}, ::Type{<:XCSP3CPE.XCSP3AllDifferent})
    return true
end

function _add_constraint_backend!(optimizer::Optimizer, vars::VOV,
        set::XCSP3CPE.XCSP3AllDifferent)
    length(vars.variables) == MOI.dimension(set) || throw(DimensionMismatch(
        "XCSP3AllDifferent function and set dimensions differ"))
    except = isempty(set.except) ? nothing : set.except
    evaluator = Constraints.bind_penalty(
        Constraints.make_penalty(:all_different); vals = except)
    index = constraint!(
        optimizer, evaluator, map(variable -> variable.value, vars.variables))
    return CI{VOV, typeof(set)}(index)
end

"""
    _xcsp3_operator(operator::Symbol)
    _xcsp3_operator(::Val{operator})

Resolve XCSP3 condition operators `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `in`, and
`notin` to comparison or membership functions. An unsupported symbol has no
method and throws `MethodError`; no expression is evaluated during resolution.
"""
@inline _xcsp3_operator(::Val{:eq}) = ==
@inline _xcsp3_operator(::Val{:ne}) = !=
@inline _xcsp3_operator(::Val{:lt}) = <
@inline _xcsp3_operator(::Val{:le}) = <=
@inline _xcsp3_operator(::Val{:gt}) = >
@inline _xcsp3_operator(::Val{:ge}) = >=
@inline _xcsp3_operator(::Val{:in}) = (value, interval) -> value in interval
@inline _xcsp3_operator(::Val{:notin}) = (value, interval) -> value ∉ interval
@inline _xcsp3_operator(operator::Symbol) = _xcsp3_operator(Val(operator))

"""
    XCSP3SumEvaluator(set, penalty, operator) <: Function

Callable sum-constraint adapter retaining a CPE set and a Constraints.jl penalty
function. Calling with an assignment checks the complete set dimension, takes
views of the list and variable-coefficient blocks, resolves the condition's
constant or variable target, and returns the penalty. The optional `X`
keyword is forwarded. Assignment views are used only during the call.
"""
struct XCSP3SumEvaluator{S, E, F} <: Function
    set::S
    penalty::E
    operator::F
end

function (evaluator::XCSP3SumEvaluator)(values; X = nothing)
    set = evaluator.set
    length(values) == MOI.dimension(set) || throw(DimensionMismatch(
        "XCSP3Sum received an assignment of the wrong dimension"))
    list = @view values[1:(set.list_length)]
    next_position = set.list_length + 1
    coefficients = if set.coefficients isa XCSP3CPE.XCSP3Variables
        last_position = next_position + set.list_length - 1
        result = @view values[next_position:last_position]
        next_position = last_position + 1
        result
    else
        set.coefficients.values
    end
    operand = set.condition.operand
    target = if operand isa XCSP3CPE.XCSP3Variable
        values[next_position]
    elseif operand isa XCSP3CPE.XCSP3Position
        values[operand.index]
    elseif operand isa XCSP3CPE.XCSP3Constant
        operand.value
    elseif operand isa XCSP3CPE.XCSP3ValueSet
        operand.values
    else
        (operand.lower):(operand.upper)
    end
    return evaluator.penalty(
        list; X, op = evaluator.operator, pair_vars = coefficients, val = target)
end

function MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{<:XCSP3CPE.XCSP3Sum})
    return true
end

function _add_constraint_backend!(optimizer::Optimizer, vars::VOV, set::XCSP3CPE.XCSP3Sum)
    length(vars.variables) == MOI.dimension(set) || throw(DimensionMismatch(
        "XCSP3Sum function and set dimensions differ"))
    evaluator = _xcsp3_evaluator(set)
    index = constraint!(
        optimizer, evaluator, map(variable -> variable.value, vars.variables))
    return CI{VOV, typeof(set)}(index)
end

# Argument descriptors carry layout only. Views read the current assignment, even
# when one MOI variable appears in several blocks of the constrained vector.
"""
    _xcsp3_argument(arg, assignment, position)

Return `(values, next_position)` for an XCSP3 argument block. Constants expose
their stored values without consuming assignment positions; variable blocks
return a view and advance by their declared length. Normal indexing bounds
checks apply.
"""
@inline _xcsp3_argument(arg::XCSP3CPE.XCSP3Constants, assignment, position) = (
    arg.values, position)
@inline _xcsp3_argument(arg::XCSP3CPE.XCSP3Variables, assignment, position) = (
    @view(assignment[position:(position + arg.length - 1)]), position + arg.length)
"""
    _xcsp3_target(arg, assignment, position)

Resolve a condition operand to the current positional assignment value, an
explicitly indexed value, a constant, a stored value set, or a closed integer
range. Inputs are not copied; invalid assignment positions throw bounds errors.
"""
@inline _xcsp3_target(arg::XCSP3CPE.XCSP3Variable, assignment, position) = assignment[position]
@inline _xcsp3_target(arg::XCSP3CPE.XCSP3Position, assignment, position) = assignment[arg.index]
@inline _xcsp3_target(arg::XCSP3CPE.XCSP3Constant, assignment, position) = arg.value
@inline _xcsp3_target(arg::XCSP3CPE.XCSP3ValueSet, assignment, position) = arg.values
@inline _xcsp3_target(arg::XCSP3CPE.XCSP3Interval, assignment, position) = (arg.lower):(arg.upper)

"""
    XCSP3CountEvaluator(set, penalty, operator) <: Function

Callable adapter counting occurrences of selected values in the leading list
block. Resolve constant/variable counted values and the condition target from
each current assignment, then forward `X`, `vals`, `op`, and `val` to the penalty
function. A wrong complete assignment dimension throws `DimensionMismatch`.
"""
struct XCSP3CountEvaluator{S, E, F} <: Function
    set::S
    penalty::E
    operator::F
end
"""
    XCSP3NValuesEvaluator(set, penalty, operator) <: Function

Callable distinct-value-count adapter. Use the leading list view, the set's
excluded values, and its resolved condition target to compute a Constraints.jl
penalty. Check the full assignment dimension before reading any block and
forward the optional `X` keyword.
"""
struct XCSP3NValuesEvaluator{S, E, F} <: Function
    set::S
    penalty::E
    operator::F
end

function (evaluator::XCSP3CountEvaluator)(assignment; X = nothing)
    set = evaluator.set
    length(assignment) == MOI.dimension(set) ||
        throw(DimensionMismatch("invalid count assignment"))
    list = @view assignment[1:(set.list_length)]
    vals, next_position = _xcsp3_argument(set.values, assignment, set.list_length + 1)
    target = _xcsp3_target(set.condition.operand, assignment, next_position)
    return evaluator.penalty(list; X, vals, op = evaluator.operator, val = target)
end

function (evaluator::XCSP3NValuesEvaluator)(assignment; X = nothing)
    set = evaluator.set
    length(assignment) == MOI.dimension(set) ||
        throw(DimensionMismatch("invalid nValues assignment"))
    list = @view assignment[1:(set.list_length)]
    target = _xcsp3_target(set.condition.operand, assignment, set.list_length + 1)
    return evaluator.penalty(
        list; X, vals = set.except, op = evaluator.operator, val = target)
end

# Read-only column adapter, not a materialized hcat per candidate. Constraints.jl
# owns the counting semantics and penalty; this adapter only exposes its matrix API.
"""
    XCSP3OccurrenceTable(values, occurs) <: AbstractMatrix

Read-only three-column adapter exposing `[value, minimum_count, maximum_count]`
rows without materializing a matrix for every candidate. A scalar occurrence
supplies both bounds; a range supplies its endpoints. Inputs are retained by
reference, and entries convert to a promoted value/count element type.
"""
struct XCSP3OccurrenceTable{T, V, O} <: AbstractMatrix{T}
    values::V
    occurs::O
end
"""
    _xcsp3_occurrence_type(T::Type)

Return a numeric occurrence type unchanged, the element type of a range, or
`Any` for other representations. Used only to choose the table's element type.
"""
_xcsp3_occurrence_type(::Type{T}) where {T <: Number} = T
_xcsp3_occurrence_type(::Type{T}) where {T <: AbstractRange} = eltype(T)
_xcsp3_occurrence_type(::Type) = Any
function XCSP3OccurrenceTable(values::V, occurs::O) where {V, O}
    T = promote_type(eltype(V), _xcsp3_occurrence_type(eltype(O)))
    return XCSP3OccurrenceTable{T, V, O}(values, occurs)
end
"""
    Base.size(table::XCSP3OccurrenceTable)

Return one row per counted value and three columns for value/lower/upper count.
"""
Base.size(table::XCSP3OccurrenceTable) = (length(table.values), 3)
"""
    Base.getindex(table::XCSP3OccurrenceTable, i::Int, j::Int)

Read the counted value in column one or the occurrence lower/upper endpoint in
columns two/three, converting to the table's element type. Bounds and conversion
errors propagate; this accessor does not allocate a complete occurrence table.
"""
@inline function Base.getindex(table::XCSP3OccurrenceTable{T}, i::Int, j::Int) where {T}
    @boundscheck checkbounds(table, i, j)
    j == 1 && return convert(T, table.values[i])
    occurrence = table.occurs[i]
    value = occurrence isa Number ? occurrence :
            (j == 2 ? first(occurrence) : last(occurrence))
    return convert(T, value)
end

"""
    XCSP3CardinalityEvaluator(set, penalty, distinct_penalty) <: Function

Callable open/closed cardinality adapter. Resolve list, counted-value, and
occurrence blocks from the current assignment and pass a read-only occurrence
table to the cardinality penalty. When both values and counts are variable blocks,
also add the counted-values distinctness penalty. Dimension errors and evaluator
exceptions propagate; `X` is forwarded to the cardinality penalty.
"""
struct XCSP3CardinalityEvaluator{S, E, D} <: Function
    set::S
    penalty::E
    distinct_penalty::D
end
function (evaluator::XCSP3CardinalityEvaluator)(assignment; X = nothing)
    set = evaluator.set
    length(assignment) == MOI.dimension(set) ||
        throw(DimensionMismatch("invalid cardinality assignment"))
    list = @view assignment[1:(set.list_length)]
    vals, position = _xcsp3_argument(set.values, assignment, set.list_length + 1)
    occurs, _ = _xcsp3_argument(set.occurs, assignment, position)
    table = XCSP3OccurrenceTable(vals, occurs)
    result = evaluator.penalty(list; X, vals = table, bool = set.closed)
    if set.values isa XCSP3CPE.XCSP3Variables && set.occurs isa XCSP3CPE.XCSP3Variables
        result += evaluator.distinct_penalty(vals)
    end
    return result
end

"""
    _xcsp3_evaluator(set)

Build a callable Constraints.jl penalty adapter for an XCSP3 counting, sum,
all-different, or structural set. Compilation of structural descriptors occurs
once here; assignments are resolved during calls. Counting/sum adapters retain
the supplied set, so callers needing ownership must copy it before construction.
Unsupported set kinds or condition operators raise their dispatch errors.
"""
function _xcsp3_evaluator(set::XCSP3CPE.XCSP3Count)
    return XCSP3CountEvaluator(
        set, Constraints.make_penalty(:count), _xcsp3_operator(set.condition.operator))
end
function _xcsp3_evaluator(set::XCSP3CPE.XCSP3NValues)
    return XCSP3NValuesEvaluator(
        set, Constraints.make_penalty(:nvalues), _xcsp3_operator(set.condition.operator))
end
function _xcsp3_evaluator(set::XCSP3CPE.XCSP3Cardinality)
    return XCSP3CardinalityEvaluator(
        set, Constraints.make_penalty(:cardinality), Constraints.make_penalty(:all_different))
end

const XCSP3CountingSet = Union{
    XCSP3CPE.XCSP3Count, XCSP3CPE.XCSP3NValues, XCSP3CPE.XCSP3Cardinality}
MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{<:XCSP3CountingSet}) = true
function _add_constraint_backend!(optimizer::Optimizer, vars::VOV, set::XCSP3CountingSet)
    length(vars.variables) == MOI.dimension(set) || throw(DimensionMismatch(
        "XCSP3 counting function and set dimensions differ"))
    evaluator = _xcsp3_evaluator(copy(set))
    index = constraint!(
        optimizer, evaluator, map(variable -> variable.value, vars.variables))
    return CI{VOV, typeof(set)}(index)
end

@testitem "provisional XCSP3 MOI vertical slice" tags=[:xcsp3, :moi] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    import ConstraintProgrammingExtensions as CPE
    import MathOptInterface as MOI
    import Test: @test, @test_throws

    optimizer = CBLS.Optimizer()
    variables = MOI.add_variables(optimizer, 7)

    all_different = XCSP3CPE.XCSP3AllDifferent(3; except = [0])
    @test MOI.supports_constraint(
        optimizer, MOI.VectorOfVariables, typeof(all_different))
    all_different_index = MOI.add_constraint(
        optimizer, MOI.VectorOfVariables(variables[1:3]), all_different)
    all_different_penalty = CBLS.LS.get_constraint(
        optimizer.solver, all_different_index.value).f
    @test all_different_penalty([0, 0, 1]) == 0.0
    @test all_different_penalty([1, 1, 2]) > 0.0

    variable_sum = XCSP3CPE.XCSP3Sum(3;
        coefficients = XCSP3CPE.XCSP3Variables(3),
        condition = XCSP3CPE.XCSP3Condition(:eq, XCSP3CPE.XCSP3Variable())
    )
    @test MOI.supports_constraint(optimizer, MOI.VectorOfVariables, typeof(variable_sum))
    sum_index = MOI.add_constraint(
        optimizer, MOI.VectorOfVariables(variables), variable_sum)
    sum_penalty = CBLS.LS.get_constraint(optimizer.solver, sum_index.value).f
    @test sum_penalty([2, 3, 4, 4, 5, -1, 19]) == 0.0
    @test sum_penalty([2, 3, 4, 4, 5, -1, 18]) > 0.0

    set_sum = XCSP3CPE.XCSP3Sum(3;
        condition = XCSP3CPE.XCSP3Condition(:in, XCSP3CPE.XCSP3ValueSet(Set([8, 9])))
    )
    set_sum_index = MOI.add_constraint(
        optimizer, MOI.VectorOfVariables(variables[1:3]), set_sum)
    set_sum_penalty = CBLS.LS.get_constraint(optimizer.solver, set_sum_index.value).f
    @test set_sum_penalty([2, 3, 4]) == 0.0
    @test set_sum_penalty([1, 2, 3]) > 0.0

    @test_throws DimensionMismatch MOI.add_constraint(
        optimizer, MOI.VectorOfVariables(variables[1:2]), all_different)
end

@testitem "JuMP accepts CPE XCSP3 sets directly" tags=[:xcsp3, :jump] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    import ConstraintProgrammingExtensions as CPE
    import JuMP
    import MathOptInterface as MOI
    import Test: @test

    model = JuMP.Model(CBLS.Optimizer)
    JuMP.@variable(model, x[1:3])
    JuMP.@constraint(model, domain[i = 1:3], x[i] in CPE.Domain(Set(1:3)))
    all_different = JuMP.@constraint(model, x in XCSP3CPE.XCSP3AllDifferent(3))
    bounded_sum = JuMP.@constraint(model,
        x in XCSP3CPE.XCSP3Sum(3; condition = XCSP3CPE.XCSP3Condition(:le, 6)))

    @test JuMP.index(all_different) isa
          MOI.ConstraintIndex{MOI.VectorOfVariables, <:XCSP3CPE.XCSP3AllDifferent}
    @test JuMP.index(bounded_sum) isa
          MOI.ConstraintIndex{MOI.VectorOfVariables, <:XCSP3CPE.XCSP3Sum}
    @test all(JuMP.constraint_object(constraint).set == CPE.Domain(Set(1:3))
    for constraint in domain)
end
