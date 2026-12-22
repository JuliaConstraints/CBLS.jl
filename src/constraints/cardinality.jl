"""
    MOICardinality <: MOI.AbstractVectorSet

MOI cardinality carrier with counted-value/count-bound rows in `vals`, closed
mode in `bool`, and constrained-vector `dimension`. Inputs are retained until
the MOI insertion boundary copies them. Closed mode disallows unlisted values.
"""
struct MOICardinality{T <: Number, V <: VecOrMat{T}} <: MOI.AbstractVectorSet
    bool::Bool
    vals::V
    dimension::Int

    MOICardinality(bool, vals, dim = 0) = new{eltype(vals), typeof(vals)}(bool, vals, dim)
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOICardinality{T, V}}) where {T <: Number, V <: VecOrMat{T}}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOICardinality)
    e = Constraints.bind_penalty(Constraints.penalty_f(USUAL_CONSTRAINTS[:cardinality]);
        bool = set.bool, vals = deepcopy(set.vals))
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV, MOICardinality{eltype(set.vals), typeof(set.vals)}}(cidx)
end

function Base.copy(set::MOICardinality)
    return MOICardinality(copy(set.bool), deepcopy(set.vals), copy(set.dimension))
end

"""
    Cardinality(; vals, bool=false)

Constrain occurrence counts using rows `[value, minimum, maximum]` of `vals`.
With `bool=false`, unlisted values are allowed; `true` closes the value universe.
The vector/matrix is retained by reference until model insertion.

```julia
@constraint(model, X in Cardinality(; vals = [1 0 2; 2 1 3]))
```
"""
struct Cardinality{T <: Number, V <: VecOrMat{T}} <: CBLSVectorSet
    bool::Bool
    vals::V

    Cardinality(bool, vals) = new{eltype(vals), typeof(vals)}(bool, vals)
end

function Cardinality(; vals::VecOrMat{T}, bool::Bool = false) where {T <: Number}
    return Cardinality(bool, vals)
end

_moi_set(set::Cardinality, dim::Int) = MOICardinality(set.bool, set.vals, dim)

"""
    CardinalityOpen(vals)
    CardinalityOpen(; vals)

Open cardinality constraint with `[value, minimum, maximum]` rows. Equivalent to
`Cardinality(; vals, bool=false)`; values absent from the table are permitted.
The constructor retains `vals` rather than copying it.
"""
struct CardinalityOpen{T <: Number, V <: VecOrMat{T}} <: CBLSVectorSet
    vals::V

    CardinalityOpen(vals) = new{eltype(vals), typeof(vals)}(vals)
end

function CardinalityOpen(; vals::VecOrMat{T}) where {T <: Number}
    return CardinalityOpen(vals)
end

_moi_set(set::CardinalityOpen, dim::Int) = MOICardinality(false, set.vals, dim)

"""
    CardinalityClosed(vals)
    CardinalityClosed(; vals)

Closed cardinality constraint with `[value, minimum, maximum]` rows. Equivalent
to `Cardinality(; vals, bool=true)`; assignments must use listed values only.
The constructor retains `vals` rather than copying it.
"""
struct CardinalityClosed{T <: Number, V <: VecOrMat{T}} <: CBLSVectorSet
    vals::V

    CardinalityClosed(vals) = new{eltype(vals), typeof(vals)}(vals)
end

function CardinalityClosed(; vals::VecOrMat{T}) where {T <: Number}
    return CardinalityClosed(vals)
end

_moi_set(set::CardinalityClosed, dim::Int) = MOICardinality(true, set.vals, dim)

@testitem "Cardinality" tags=[:usual, :constraints, :cardinality] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:4]≤10, Int)
    @variable(model, 1≤Y[1:4]≤10, Int)
    @variable(model, 1≤Z[1:4]≤10, Int)

    @constraint(model, X in Cardinality(; vals = [2 0 1; 5 1 3; 10 2 3]))
    @constraint(model, Y in CardinalityOpen(; vals = [2 0 1; 5 1 3; 10 2 3]))
    @constraint(model, Z in CardinalityClosed(; vals = [2 0 1; 5 1 3; 10 2 3]))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
