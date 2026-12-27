"""
    MOIOrdered{F <: Function, T <: Number, V <: Vector{T}} <: MOI.AbstractVectorSet

MOI ordered-sequence carrier storing adjacent comparison `op`, optional paired
constants `pair_vars`, and scope dimension. An empty paired vector is omitted
from the backend penalty's keyword arguments.
"""
struct MOIOrdered{F <: Function, T <: Number, V <: Vector{T}} <:
       MOI.AbstractVectorSet
    op::F
    pair_vars::V
    dimension::Int

    function MOIOrdered(op, pair_vars, moi_dim = 0)
        return new{typeof(op), eltype(pair_vars), typeof(pair_vars)}(
            op, pair_vars, moi_dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOIOrdered{F, T, V}}) where {
        F <: Function, T <: Number, V <: Vector{T}}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOIOrdered)
    function e(x; kwargs...)
        d = if isempty(set.pair_vars)
            Dict(:op => set.op)
        else
            Dict(:op => set.op, :pair_vars => set.pair_vars)
        end
        new_kwargs = merge(kwargs, d)
        return Constraints.penalty_f(USUAL_CONSTRAINTS[:ordered])(x; new_kwargs...)
    end
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{
        VOV, MOIOrdered{typeof(set.op), eltype(set.pair_vars), typeof(set.pair_vars)}}(cidx)
end

function Base.copy(set::MOIOrdered)
    return MOIOrdered(deepcopy(set.op), deepcopy(set.pair_vars), copy(set.dimension))
end

"""
Global constraint ensuring that the variables are ordered according to `op`.
"""
struct Ordered{F <: Function, T <: Number, V <: Vector{T}} <:
       CBLSVectorSet
    op::F
    pair_vars::V

    function Ordered(op, pair_vars)
        return new{typeof(op), eltype(pair_vars), typeof(pair_vars)}(op, pair_vars)
    end
end

function Ordered(; op = ≤, pair_vars = Vector{Number}())
    return Ordered(op, pair_vars)
end

function _moi_set(set::Ordered, dim::Int)
    return MOIOrdered(set.op, set.pair_vars, dim)
end

## SECTION - Test Items
@testitem "Ordered" tags=[:usual, :constraints, :ordered] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤5, Int)
    @variable(model, 1≤Y[1:5]≤5, Int)

    @constraint(model, X in Ordered())
    @constraint(model, Y in Ordered(; op = <))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
