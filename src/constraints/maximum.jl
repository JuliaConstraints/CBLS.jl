"""
    MOIMaximum {F <: Function, T <: Number} <: MOI.AbstractVectorSet

MOI maximum carrier comparing the maximum of the variable scope with `val` using
`op`. Store comparison, target, and vector dimension; insertion binds the
Constraints.jl maximum penalty without evaluating a candidate.
"""
struct MOIMaximum{F <: Function, T <: Number} <: MOI.AbstractVectorSet
    op::F
    val::T
    dimension::Int

    function MOIMaximum(op, val, dim = 0)
        return new{typeof(op), typeof(val)}(op, val, dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOIMaximum{F, T}}) where {
        F <: Function, T <: Number}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOIMaximum)
    function e(x; kwargs...)
        new_kwargs = merge(kwargs, Dict(:op => set.op, :val => set.val))
        return Constraints.penalty_f(USUAL_CONSTRAINTS[:maximum])(x; new_kwargs...)
    end
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV, MOIMaximum{typeof(set.op), typeof(set.val)}}(cidx)
end

function Base.copy(set::MOIMaximum)
    return MOIMaximum(deepcopy(set.op), deepcopy(set.val), copy(set.dimension))
end

"""
Global constraint ensuring that the maximum value in the tuple `x` satisfies the condition `op(x) val`. This constraint is useful for specifying that the maximum value in the tuple must satisfy a certain condition.

```julia
@constraint(model, X in Maximum(; op = ==, val))
```
"""
struct Maximum{F <: Function, T <: Number} <: CBLSVectorSet
    op::F
    val::T

    function Maximum(op, val)
        return new{typeof(op), typeof(val)}(op, val)
    end
end

Maximum(; op::F = ==, val::T) where {F <: Function, T <: Number} = Maximum(op, val)

function _moi_set(set::Maximum, dim::Int)
    return MOIMaximum(set.op, set.val, dim)
end

## SECTION - Test Items
@testitem "Maximum" tags=[:usual, :constraints, :maximum] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤5, Int)

    @constraint(model, X in Maximum(; op = ==, val = 5))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
