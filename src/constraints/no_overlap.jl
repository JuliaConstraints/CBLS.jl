"""
    MOINoOverlap{I <: Integer, T <: Number, V <: Vector{T}} <: MOI.AbstractVectorSet

MOI non-overlap carrier with geometric dimension `dim`, zero-length policy
`bool`, optional fixed lengths `pair_vars`, and MOI scope `dimension`. The
backend binds the `:pair_conflicts` penalty, supporting incremental evaluation.
"""
struct MOINoOverlap{I <: Integer, T <: Number, V <: Vector{T}} <:
       MOI.AbstractVectorSet
    bool::Bool
    dim::I
    pair_vars::V
    dimension::Int

    function MOINoOverlap(bool, dim, pair_vars, moi_dim = 0)
        return new{typeof(dim), eltype(pair_vars), typeof(pair_vars)}(
            bool, dim, pair_vars, moi_dim)
    end
end

function MOI.supports_constraint(::Optimizer,
        ::Type{VOV},
        ::Type{MOINoOverlap{I, T, V}}) where {
        I <: Integer, T <: Number, V <: Vector{T}}
    return true
end

function _add_constraint_backend!(
        optimizer::Optimizer, vars::MOI.VectorOfVariables, set::MOINoOverlap)
    penalty = Constraints.penalty_f(:no_overlap, :pair_conflicts)
    bound = if isempty(set.pair_vars)
        Constraints.bind_penalty(penalty; dim = set.dim, bool = set.bool)
    else
        Constraints.bind_penalty(
            penalty;
            dim = set.dim,
            bool = set.bool,
            pair_vars = set.pair_vars
        )
    end
    cidx = constraint!(optimizer, bound, map(x -> x.value, vars.variables))
    return CI{
        VOV, MOINoOverlap{typeof(set.dim), eltype(set.pair_vars), typeof(set.pair_vars)}}(cidx)
end

function Base.copy(set::MOINoOverlap)
    return MOINoOverlap(
        copy(set.bool), copy(set.dim), deepcopy(set.pair_vars), copy(set.dimension))
end

"""
    NoOverlap(; bool=true, dim=1, pair_vars=Number[])

Require non-overlapping objects in `dim` dimensions. `pair_vars` supplies fixed
lengths when present; otherwise lengths come from the constrained vector's
layout. `bool` controls zero-length handling in the Constraints.jl penalty.
The constructor retains the length vector; model insertion copies the carrier.

```julia
@constraint(model, X in NoOverlap(; dim = 1, pair_vars = [2, 3]))
```
"""
struct NoOverlap{I <: Integer, T <: Number, V <: Vector{T}} <:
       CBLSVectorSet
    bool::Bool
    dim::I
    pair_vars::V

    function NoOverlap(; bool = true, dim = 1, pair_vars = Vector{Number}())
        return new{typeof(dim), eltype(pair_vars), typeof(pair_vars)}(bool, dim, pair_vars)
    end
end

function _moi_set(set::NoOverlap, dim::Int)
    return MOINoOverlap(set.bool, set.dim, set.pair_vars, dim)
end

## SECTION - Test Items
@testitem "noOverlap" tags=[:usual, :constraints, :no_overlap] default_imports=false begin
    using CBLS
    using JuMP
    using Test
    import Constraints
    import LocalSearchSolvers

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:5]≤5, Int)
    @variable(model, 1≤Y[1:5]≤6, Int)
    @variable(model, 1≤Z[1:12]≤12, Int)

    @constraint(model, X in NoOverlap())
    @constraint(model, Y in NoOverlap(; pair_vars = [1, 1, 1, 1, 1]))
    @constraint(model,
        Z in NoOverlap(; pair_vars = [2, 4, 1, 4, 2, 3, 5, 1, 2, 3, 3, 2], dim = 3))

    optimize!(model)
    optimizer = JuMP.unsafe_backend(model)
    constraints = LocalSearchSolvers.get_constraints(optimizer.solver.model)
    @test length(constraints) == 3
    @test all(constraint -> Constraints.supports_incremental(constraint.f), constraints)

    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info termination_status(model)
end
