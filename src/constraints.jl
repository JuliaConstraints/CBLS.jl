"""
    MOIPenalty(f, dimension=0) <: MOI.AbstractVectorSet

MOI carrier for a user-provided nonnegative penalty callback on a variable vector.
Store the callback and vector dimension without validating the callback's output.
The local-search backend calls it on candidate values; zero denotes satisfaction.
"""
struct MOIPenalty{F <: Function} <: MOI.AbstractVectorSet
    f::F
    dimension::Int

    MOIPenalty(f, dim = 0) = new{typeof(f)}(f, dim)
end

"""
    MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{MOIPenalty{F}})

Return true for a vector of variables constrained by a custom penalty callback.
The callback's numerical correctness is the caller's responsibility.
"""
function MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{MOIPenalty{F}}
) where {F <: Function}
    return true
end

"""
    _add_constraint_backend!(optimizer, vars::VOV, set::MOIPenalty)

Register the callback on the supplied variable numbers and return its typed MOI
constraint index. Input validation and registry ownership are handled by the
outer `MOI.add_constraint` method. This adapter does not inspect callback results.
"""
function _add_constraint_backend!(optimizer::Optimizer, vars::MOI.VectorOfVariables,
        set::MOIPenalty{F}) where {F <: Function}
    cidx = constraint!(optimizer, set.f, map(x -> x.value, vars.variables))
    return CI{VOV, MOIPenalty{F}}(cidx)
end

"""
    Base.copy(set::MOIPenalty)

Deep-copy the callback carrier while preserving its vector dimension. Captured
state follows Julia's `deepcopy` rules for the callback's concrete type.
"""
Base.copy(set::MOIPenalty) = MOIPenalty(deepcopy(set.f), set.dimension)

"""
    Penalty{F <: Function} <: CBLSVectorSet

The solver evaluates a user-provided *penalty function* `penalty` on candidate
values. It must return a nonnegative real number; zero denotes satisfaction.

```julia
@constraint(model, X in Penalty(penalty))
```
"""
struct Penalty{F <: Function} <: CBLSVectorSet
    f::F
end

"""
    _moi_set(set::Penalty, dim::Int)

Create an `MOIPenalty` carrying the same callback and JuMP vector dimension.
Other CBLS JuMP-set overloads translate their stored parameters to the matching
MOI carrier; backend insertion owns the later copy and validation.
"""
_moi_set(set::Penalty{F}, dim::Int) where {F <: Function} = MOIPenalty(set.f, dim)

"""
    MOIIntention{F <: Function} <: MOI.AbstractVectorSet

Represents an intention set in the model.

# Arguments

  - `f::F`: A function representing the intention.
  - `dimension::Int`: The dimension of the vector set.
"""
struct MOIIntention{F <: Function} <: MOI.AbstractVectorSet
    f::F
    dimension::Int

    MOIIntention(f, dim = 0) = new{typeof(f)}(f, dim)
end

"""
    MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{MOIIntention{F}}) where {F <: Function}

Check if the optimizer supports a given intention constraint.

# Arguments

  - `::Optimizer`: The optimizer instance.
  - `::Type{VOV}`: The type of the variable.
  - `::Type{MOIIntention{F}}`: The type of the intention.

# Returns

  - `Bool`: True if the optimizer supports the constraint, false otherwise.
"""
function MOI.supports_constraint(
        ::Optimizer, ::Type{VOV}, ::Type{MOIIntention{F}}) where {F <: Function}
    return true
end

"""
    _add_constraint_backend!(optimizer::Optimizer, vars::VOV, set::MOIIntention)

Add a Boolean predicate as a local-search penalty: true maps to `0.0` and false
to `1.0`. Predicate exceptions propagate during evaluation. Return the typed
backend constraint index; the outer MOI insertion method handles registration.

# Arguments

  - `optimizer::Optimizer`: The optimizer instance.
  - `vars::MOI.VectorOfVariables`: The variables for the constraint.
  - `set::MOIIntention{F}`: The intention set defining the constraint.

# Returns

  - `CI{VOV, MOIIntention{F}}`: The constraint index.
"""
function _add_constraint_backend!(optimizer::Optimizer, vars::MOI.VectorOfVariables,
        set::MOIIntention{F}) where {F <: Function}
    err = x -> convert(Float64, !set.f(x))
    cidx = constraint!(optimizer, err, map(x -> x.value, vars.variables))
    return CI{VOV, MOIIntention{F}}(cidx)
end

"""
    Base.copy(set::MOIIntention)

Copy an intention set.

# Arguments

  - `set::MOIIntention`: The intention set to be copied.

# Returns

  - `MOIIntention`: A copy of the intention set.
"""
Base.copy(set::MOIIntention) = MOIIntention(deepcopy(set.f), copy(set.dimension))

"""
    Predicate{F <: Function} <: CBLSVectorSet

Deprecated: Use `Intention` instead.

Represents a predicate set in the model.

# Arguments

  - `f::F`: A function representing the predicate.
"""
struct Predicate{F <: Function} <: CBLSVectorSet
    f::F
end

"""
    Intention{F <: Function} <: CBLSVectorSet

Represents an intention set in the model.

# Arguments

  - `f::F`: A function representing the intention.
"""
struct Intention{F <: Function} <: CBLSVectorSet
    f::F
end

"""
    _moi_set(set::Predicate, dim::Int) -> MOIIntention

Convert a `Predicate` set to a `MOIIntention` set.

# Arguments

  - `set::Predicate`: The predicate set to be converted.
  - `dim::Int`: The dimension of the vector set.

# Returns

  - `MOIIntention`: The converted MOIIntention set.
"""
_moi_set(set::Predicate, dim::Int) = MOIIntention(set.f, dim)

"""
    _moi_set(set::Intention, dim::Int) -> MOIIntention

Convert an `Intention` set to a `MOIIntention` set.

# Arguments

  - `set::Intention`: The intention set to be converted.
  - `dim::Int`: The dimension of the vector set.

# Returns

  - `MOIIntention`: The converted MOIIntention set.
"""
_moi_set(set::Intention, dim::Int) = MOIIntention(set.f, dim)

## SECTION - Test Items
@testitem "User penalty copy and evaluation" tags=[:moi, :penalty] default_imports=false begin
    import CBLS
    import MathOptInterface as MOI
    import Test: @test

    mutable struct UserPenalty <: Function
        offset::Int
    end

    (penalty::UserPenalty)(values; X = nothing) = abs(values[1] - values[2]) +
                                                  penalty.offset

    original = CBLS.MOIPenalty(UserPenalty(0), 2)
    copied = copy(original)
    original.f.offset = 3
    @test copied !== original
    @test copied.f !== original.f
    @test copied.dimension == 2
    @test original.f([1, 4]) == 6
    @test copied.f([1, 4]) == 3

    optimizer = CBLS.Optimizer()
    variables = MOI.add_variables(optimizer, 2)
    index = MOI.add_constraint(optimizer, MOI.VectorOfVariables(variables), copied)
    @test MOI.get(optimizer, MOI.ConstraintSet(), index).dimension == 2
    evaluator = CBLS.LS.get_constraint(optimizer.solver, index.value).f
    @test evaluator([1, 4]) == 3
    @test evaluator([2, 2]) == 0
end

@testitem "Penalty and Intention" begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:4]≤4, Int)
    @variable(model, 1≤Y[1:4]≤4, Int)

    @constraint(model, X in Penalty(x -> x[1] + x[2] + x[3] + x[4] == 10))
    @constraint(model, Y in Intention(x -> x[1] + x[2] + x[3] + x[4] == 10))

    optimize!(model)
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    check_integer_result(model)
    @info solution_summary(model)
end

# Keep the original full evaluator for validation and non-integer trajectories.
# In particular, changing the order of floating-point sums can change equality.
struct _IntegerEvaluator{F, I} <: Function
    full::F
    incremental::I
end

(e::_IntegerEvaluator)(values; X = nothing) = e.full(values; X)
function Constraints.supports_incremental(e::_IntegerEvaluator)
    e.incremental !== nothing && Constraints.supports_incremental(e.incremental)
end

function Constraints.initialize_invariant(e::_IntegerEvaluator, values; X = nothing)
    if eltype(values) === Int && !isempty(values) && Constraints.supports_incremental(e)
        return Constraints.initialize_invariant(e.incremental, values; X)
    end
    return invoke(Constraints.initialize_invariant, Tuple{Function, Any}, e, values; X)
end
