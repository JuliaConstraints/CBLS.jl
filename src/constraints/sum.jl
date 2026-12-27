"""
    MOISum{F <: Function, T1 <: Number, T2 <: Number, V <: Number} <: MOI.AbstractVectorSet

MOI sum carrier with comparison `op`, optional coefficients `pair_vars`, target
`val`, and scope dimension. The backend omits empty coefficients and binds the
stored condition to the Constraints.jl sum penalty.
"""
struct MOISum{F <: Function, T1 <: Number, T2 <: Number, V <: Vector{T1}} <:
       MOI.AbstractVectorSet
    op::F
    pair_vars::V
    val::T2
    dimension::Int

    function MOISum(op, pair_vars, val, dimension)
        return new{typeof(op), eltype(pair_vars), typeof(val), typeof(pair_vars)}(
            op, pair_vars, val, dimension)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOISum{F, T1, T2, V}}) where {F, T1, T2, V}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOISum)
    penalty = Constraints.penalty_f(USUAL_CONSTRAINTS[:sum])
    bound = if isempty(set.pair_vars)
        Constraints.bind_penalty(penalty; op = set.op, val = set.val)
    else
        Constraints.bind_penalty(
            penalty; op = set.op, val = set.val, pair_vars = set.pair_vars)
    end
    fixed = isempty(set.pair_vars) || (set.pair_vars isa Vector{Int} &&
             length(set.pair_vars) == length(vars.variables))
    e = _IntegerEvaluator(bound, fixed ? bound : nothing)
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV,
        MOISum{
            typeof(set.op), eltype(set.pair_vars), typeof(set.val), typeof(set.pair_vars)}}(cidx)
end

function Base.copy(set::MOISum)
    return MOISum(
        deepcopy(set.op), deepcopy(set.pair_vars), deepcopy(set.val), copy(set.dimension))
end

"""
Global constraint ensuring that the sum of the variables in `x` satisfies a given condition.
"""
struct Sum{F <: Function, T1 <: Number, T2 <: Number, V <: Vector{T1}} <:
       CBLSVectorSet
    op::F
    pair_vars::V
    val::T2

    function Sum(op, pair_vars, val)
        return new{typeof(op), eltype(pair_vars), typeof(val), typeof(pair_vars)}(
            op, pair_vars, val)
    end
end

function Sum(; op = ==, pair_vars = Vector{Number}(), val)
    return Sum(op, pair_vars, val)
end

function _moi_set(set::Sum, dim::Int)
    return MOISum(set.op, set.pair_vars, set.val, dim)
end

## SECTION - Test Items for Sum
@testitem "Sum" tags=[:usual, :constraints, :sum] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤5, Int)
    @variable(model, 1≤Y[1:5]≤5, Int)

    @constraint(model, X in Sum(; op = ==, val = 15))
    @constraint(model, Y in Sum(; op = <=, val = 10))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
