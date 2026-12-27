"""
    MOIInstantiation{T <: Number, V <: Vector{T}} <: MOI.AbstractVectorSet

MOI carrier fixing the variable vector to the corresponding entries of
`pair_vars`. Store that vector and the scope dimension without copying; the MOI
insertion boundary owns the copy used by the Constraints.jl instantiation penalty.
"""
struct MOIInstantiation{T <: Number, V <: Vector{T}} <:
       MOI.AbstractVectorSet
    pair_vars::V
    dimension::Int

    function MOIInstantiation(pair_vars, dim = 0)
        return new{eltype(pair_vars), typeof(pair_vars)}(pair_vars, dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOIInstantiation{T, V}}) where {
        T <: Number, V <: Vector{T}}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOIInstantiation)
    function e(x; kwargs...)
        new_kwargs = merge(kwargs, Dict(:pair_vars => set.pair_vars))
        return Constraints.penalty_f(USUAL_CONSTRAINTS[:instantiation])(x; new_kwargs...)
    end
    cidx = constraint!(optimizer, e, map(x -> x.value, vars.variables))
    return CI{VOV, MOIInstantiation{eltype(set.pair_vars), typeof(set.pair_vars)}}(cidx)
end

function Base.copy(set::MOIInstantiation)
    return MOIInstantiation(deepcopy(set.pair_vars), copy(set.dimension))
end

"""
The instantiation constraint is a global constraint used in constraint programming that ensures that a list of variables takes on a specific set of values in a specific order.
"""
struct Instantiation{T <: Number, V <: Vector{T}} <: CBLSVectorSet
    pair_vars::V

    function Instantiation(; pair_vars)
        return new{eltype(pair_vars), typeof(pair_vars)}(pair_vars)
    end
end

function _moi_set(set::Instantiation, dim::Int)
    return MOIInstantiation(set.pair_vars, dim)
end

## SECTION - Test Items
@testitem "Instantiation" tags=[:usual, :constraints, :instantiation] default_imports=false begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤6, Int)
    @variable(model, 1≤Y[1:5]≤6, Int)

    @constraint(model, X in Instantiation(; pair_vars = [1, 2, 3, 4, 5]))
    @constraint(model, Y in Instantiation(; pair_vars = [1, 2, 3, 4, 6]))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end
