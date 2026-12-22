"""
    MOICount <: MOI.AbstractVectorSet

MOI occurrence-count carrier: compare the number of entries belonging to `vals`
with `val` using `op`. Store the vector dimension separately. Insertion selects
specialized exactly/at-least/at-most penalties for `==`, `≥`, and `≤`.
"""
struct MOICount{F <: Function, T1 <: Number, T2 <: Number} <: MOI.AbstractVectorSet
    op::F
    val::T1
    vals::Vector{T2}
    dimension::Int

    function MOICount(op, val, vals, dim = 0)
        return new{typeof(op), typeof(val), eltype(vals)}(op, val, vals, dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOICount{F, T1, T2}}) where {F <: Function, T1 <: Number, T2 <: Number}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOICount)
    s = if set.op == ==
        :exactly
    elseif set.op == ≥
        :at_least
    elseif set.op == ≤
        :at_most
    else
        :count
    end
    parameters = s == :count ? (; vals = deepcopy(set.vals), val = set.val, op = set.op) :
                 (; vals = deepcopy(set.vals), val = set.val)
    e = Constraints.bind_penalty(Constraints.penalty_f(USUAL_CONSTRAINTS[s]); parameters...)
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV, MOICount{typeof(set.op), typeof(set.val), eltype(set.vals)}}(cidx)
end

function Base.copy(set::MOICount)
    return MOICount(
        deepcopy(set.op), deepcopy(set.val), deepcopy(set.vals), copy(set.dimension))
end

"""
    Count(; op, val, vals)

Require `op(count(x -> x in vals, X), val)` for a JuMP variable vector. `vals`
is retained until insertion, when the backend makes an owned copy for its
penalty. The comparison callback is executed during candidate evaluation.

```julia
@constraint(model, X in Count(; op = ≥, val = 2, vals = [1, 3]))
```
"""
struct Count{F <: Function, T1 <: Number, T2 <: Number} <: CBLSVectorSet
    op::F
    val::T1
    vals::Vector{T2}

    function Count(op, val, vals)
        return new{typeof(op), typeof(val), eltype(vals)}(op, val, vals)
    end
end

function Count(;
        op::F, val::T1, vals::Vector{T2}) where {
        F <: Function, T1 <: Number, T2 <: Number}
    return Count(op, val, vals)
end

function _moi_set(set::Count, dim::Int)
    return MOICount(set.op, set.val, set.vals, dim)
end

"""
Constraint ensuring that the number of occurrences of the values in `vals` in `x` is at least `val`.

```julia
@constraint(model, X in AtLeast(val, vals))
```
"""
struct AtLeast{T1 <: Number, T2 <: Number} <: CBLSVectorSet
    val::T1
    vals::Vector{T2}

    function AtLeast(val, vals)
        return new{typeof(val), eltype(vals)}(val, vals)
    end
end

function AtLeast(;
        val::T1, vals::Vector{T2}) where {T1 <: Number, T2 <: Number}
    return AtLeast(val, vals)
end

function _moi_set(set::AtLeast, dim::Int)
    return MOICount(≥, set.val, set.vals, dim)
end

"""
Constraint ensuring that the number of occurrences of the values in `vals` in `x` is at most `val`.

```julia
@constraint(model, X in AtMost(val, vals))
```
"""
struct AtMost{T1 <: Number, T2 <: Number} <: CBLSVectorSet
    val::T1
    vals::Vector{T2}

    function AtMost(val, vals)
        return new{typeof(val), eltype(vals)}(val, vals)
    end
end

function AtMost(;
        val::T1, vals::Vector{T2}) where {T1 <: Number, T2 <: Number}
    return AtMost(val, vals)
end

function _moi_set(set::AtMost, dim::Int)
    return MOICount(≤, set.val, set.vals, dim)
end

"""
Constraint ensuring that the number of occurrences of the values in `vals` in `x` is exactly `val`.

```julia
@constraint(model, X in Exactly(val, vals))
```
"""
struct Exactly{T1 <: Number, T2 <: Number} <: CBLSVectorSet
    val::T1
    vals::Vector{T2}

    function Exactly(val, vals)
        return new{typeof(val), eltype(vals)}(val, vals)
    end
end

function Exactly(;
        val::T1, vals::Vector{T2}) where {T1 <: Number, T2 <: Number}
    return Exactly(val, vals)
end

function _moi_set(set::Exactly, dim::Int)
    return MOICount(==, set.val, set.vals, dim)
end

## SECTION - Test Items
@testitem "Count" tags=[:usual, :constraints, :count] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:4]≤4, Int)
    @variable(model, 1≤X_at_least[1:4]≤4, Int)
    @variable(model, 1≤X_at_most[1:4]≤4, Int)
    @variable(model, 1≤X_exactly[1:4]≤4, Int)

    @constraint(model, X in Count(vals = [1, 2, 3, 4], op = ≥, val = 2))
    @constraint(model, X_at_least in AtLeast(vals = [1, 2, 3, 4], val = 2))
    @constraint(model, X_at_most in AtMost(vals = [1, 2], val = 1))
    @constraint(model, X_exactly in Exactly(vals = [1, 2], val = 2))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
