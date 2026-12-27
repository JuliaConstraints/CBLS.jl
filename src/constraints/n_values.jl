"""
    MOINValues{F <: Function, T1 <: Number, T2 <: Number, V <: Vector{T2}} <: MOI.AbstractVectorSet

MOI distinct-value-count carrier storing comparison `op`, target `val`, excluded
values `vals`, and scope dimension. Empty exclusions become `nothing`; insertion
copies nonempty exclusions when binding the Constraints.jl nvalues penalty.
"""
struct MOINValues{F <: Function, T1 <: Number, T2 <: Number, V <: Vector{T2}} <:
       MOI.AbstractVectorSet
    op::F
    val::T1
    vals::V
    dimension::Int

    function MOINValues(op, val, vals, dim = 0)
        return new{typeof(op), typeof(val), eltype(vals), typeof(vals)}(op, val, vals, dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOINValues{F, T1, T2, V}}) where {
        F <: Function, T1 <: Number, T2 <: Number, V <: Vector{T2}}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOINValues)
    vals = isempty(set.vals) ? nothing : set.vals
    e = Constraints.bind_penalty(Constraints.penalty_f(USUAL_CONSTRAINTS[:nvalues]);
        op = set.op, val = set.val, vals = isnothing(vals) ? nothing : copy(vals))
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV,
        MOINValues{typeof(set.op), typeof(set.val), eltype(set.vals), typeof(set.vals)}}(cidx)
end

function Base.copy(set::MOINValues)
    return MOINValues(
        deepcopy(set.op), deepcopy(set.val), deepcopy(set.vals), copy(set.dimension))
end

"""
Global constraint ensuring that the number of distinct values in `X` satisfies the given condition.
"""
struct NValues{F <: Function, T1 <: Number, T2 <: Number, V <: Vector{T2}} <:
       CBLSVectorSet
    op::F
    val::T1
    vals::V

    function NValues(op, val, vals)
        return new{typeof(op), typeof(val), eltype(vals), typeof(vals)}(op, val, vals)
    end
end

NValues(; op = ==, val, vals = Vector{Number}()) = NValues(op, val, vals)

function _moi_set(set::NValues, dim::Int)
    vals = isnothing(set.vals) ? Vector{Number}() : set.vals
    return MOINValues(set.op, set.val, vals, dim)
end

## SECTION - Test Items
@testitem "NValues" tags=[:usual, :constraints, :nvalues] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤5, Int)
    @variable(model, 1≤Y[1:5]≤5, Int)
    @variable(model, 1≤Z[1:5]≤5, Int)

    @constraint(model, X in NValues(; op = ==, val = 5))
    @constraint(model, Y in NValues(; op = ==, val = 2))
    @constraint(model, Z in NValues(; op = <=, val = 5, vals = [1, 2]))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
