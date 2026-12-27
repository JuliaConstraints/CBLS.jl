"""
    MOICircuit <: MOI.AbstractVectorSet

MOI circuit carrier comparing cycle length with `val` using `op`. The backend
interprets `val=0` as the constrained-vector length. `dimension` is the MOI
scope size, distinct from the requested cycle-length condition.
"""
struct MOICircuit{F <: Function, T <: Number} <: MOI.AbstractVectorSet
    op::F
    val::T
    dimension::Int

    function MOICircuit(op, val, dim_moi = 0)
        return new{typeof(op), typeof(val)}(op, val, dim_moi)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOICircuit{F, T}}) where {F <: Function, T <: Number}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOICircuit)
    val = iszero(set.val) ? length(vars.variables) : set.val
    function e(x; kwargs...)
        new_kwargs = merge(kwargs, Dict(:op => set.op, :val => val))
        return Constraints.penalty_f(USUAL_CONSTRAINTS[:circuit])(x; new_kwargs...)
    end
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV, MOICircuit{typeof(set.op), typeof(set.val)}}(cidx)
end

function Base.copy(set::MOICircuit)
    return MOICircuit(deepcopy(set.op), deepcopy(set.val), copy(set.dimension))
end

"""
    Circuit(; op=≥, val=0)

Constrain a successor vector using the Constraints.jl circuit penalty and
cycle-length condition `op(length, val)`. A zero target defaults to the scope
length during insertion. The constructor stores the callback and target.

```julia
@constraint(model, X in Circuit())
```
"""
struct Circuit{F <: Function, T <: Number} <: CBLSVectorSet
    op::F
    val::T

    function Circuit(op, val)
        return new{typeof(op), typeof(val)}(op, val)
    end
end

function Circuit(; op::F = ≥, val::T = 0) where {F <: Function, T <: Number}
    return Circuit(op, val)
end

_moi_set(set::Circuit, dim_moi::Int) = MOICircuit(set.op, set.val, dim_moi)

@testitem "Circuit" tags=[:usual, :constraints, :circuit] begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:4]≤4, Int)
    @variable(model, 1≤Y[1:4]≤4, Int)
    @variable(model, 1≤Z[1:4]≤4, Int)

    @constraint(model, X in Circuit())
    @constraint(model, Y in Circuit(op = ==, val = 3))
    @constraint(model, Z in Circuit(op = >, val = 0))

    optimize!(model)

    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
