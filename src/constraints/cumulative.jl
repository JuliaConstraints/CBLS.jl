"""
    MOICumulative{F <: Function, T1 <: Number, T2 <: Number} <: MOI.AbstractVectorSet

MOI cumulative-resource carrier storing comparison `op`, task-duration/height
data `pair_vars`, capacity target `val`, and scope dimension. Empty paired data
is omitted when calling the Constraints.jl penalty, allowing its default layout.
"""
struct MOICumulative{F <: Function, T1 <: Number, T2 <: Number, V <: VecOrMat{T1}} <:
       MOI.AbstractVectorSet
    op::F
    pair_vars::V
    val::T2
    dimension::Int

    function MOICumulative(op, pair_vars, val, dim = 0)
        return new{typeof(op), eltype(pair_vars), typeof(val), typeof(pair_vars)}(
            op, pair_vars, val, dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOICumulative{F, T1, T2, V}}) where {
        F <: Function, T1 <: Number, T2 <: Number, V <: VecOrMat{T1}}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOICumulative)
    penalty = Constraints.penalty_f(USUAL_CONSTRAINTS[:cumulative])
    bound = if isempty(set.pair_vars)
        Constraints.bind_penalty(penalty; op = set.op, val = set.val)
    else
        Constraints.bind_penalty(
            penalty; op = set.op, val = set.val, pair_vars = set.pair_vars)
    end
    fixed = isempty(set.pair_vars) || eltype(set.pair_vars) === Int
    e = _IntegerEvaluator(bound, fixed ? bound : nothing)
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV,
        MOICumulative{
            typeof(set.op), eltype(set.pair_vars), typeof(set.val), typeof(set.pair_vars)}}(cidx)
end

function Base.copy(set::MOICumulative)
    return MOICumulative(
        deepcopy(set.op), deepcopy(set.pair_vars), deepcopy(set.val), copy(set.dimension))
end

"""
Global constraint ensuring that the cumulative sum of the heights of the tasks is less than or equal to `val`.

```julia
@constraint(model, X in Cumulative(; pair_vars, op, val))
```
"""
struct Cumulative{F <: Function, T1 <: Number, T2 <: Number, V <: VecOrMat{T1}} <:
       CBLSVectorSet
    op::F
    pair_vars::V
    val::T2

    function Cumulative(op, pair_vars, val)
        return new{typeof(op), eltype(pair_vars), typeof(val), typeof(pair_vars)}(
            op, pair_vars, val)
    end
end

Cumulative(; op = ≤, pair_vars = Vector{Number}(), val) = Cumulative(op, pair_vars, val)

function _moi_set(set::Cumulative, dim::Int)
    return MOICumulative(set.op, set.pair_vars, set.val, dim)
end

## SECTION - Test Items
@testitem "Cumulative" tags=[:usual, :constraints, :cumulative] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤5, Int)
    @variable(model, 1≤Y[1:5]≤5, Int)
    @variable(model, 1≤Z[1:5]≤5, Int)

    @constraint(model, X in Cumulative(; val = 1))
    @constraint(model,
        Y in Cumulative(; pair_vars = [3 2 5 4 2; 1 2 1 1 3], op = ≤, val = 5))
    @constraint(model,
        Z in Cumulative(; pair_vars = [3 2 5 4 2; 1 2 1 1 3], op = <, val = 5))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
