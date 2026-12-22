"""
    MOI.add_variable(model::Optimizer)
    MOI.add_variables(model::Optimizer, n::Int)

Append one or `n` variables to the editable backend model, returning MOI variable
indices in insertion order and invalidating prior optimization results. A
negative count throws `ArgumentError`; zero returns an empty vector. Supply
finite domains before optimization. Edits are forbidden during optimization.
"""
@optimizer_edit function MOI.add_variable(model::Optimizer)
    model.optimized = false
    model.solver.model = model.backend_model
    return VI(variable!(model))
end
"""
    MOI.add_variables(model::Optimizer, n::Int)

Append `n` variables with `MOI.add_variable` and return their indices. Reject
negative counts before insertion. This repeated insertion is not transactional.
"""
@optimizer_edit function MOI.add_variables(model::Optimizer, n::Int)
    n >= 0 || throw(ArgumentError("negative variable count"))
    return [MOI.add_variable(model) for _ in 1:n]
end

const NumericBoundSet = Union{MOI.EqualTo{<:Real}, MOI.LessThan{<:Real},
    MOI.GreaterThan{<:Real}, MOI.Interval{<:Real}}
const VariableSet = Union{
    NumericBoundSet, MOI.Integer, MOI.ZeroOne, DiscreteSet{<:Real}, CPE.Domain{<:Real}}
MOI.supports_constraint(::Optimizer, ::Type{VI}, ::Type{<:VariableSet}) = true

# Keep the selected endpoint in its original type. Mixed-type min/max can
# round it before the search interval has a chance to round inward.
_tighten_lower(current, bound) = isnan(bound) || bound > current ? bound : current
_tighten_upper(current, bound) = isnan(bound) || bound < current ? bound : current

function _representable_interval(::Type{T}, lower, upper) where {T <: AbstractFloat}
    lo, hi = convert(T, lower), convert(T, upper)
    lo < lower && (lo = nextfloat(lo))
    hi > upper && (hi = prevfloat(hi))
    return lo, hi
end

"""
    _variable_domain(opt, variable, new_set=nothing)

Intersect registered bounds, integrality, and enumerated sets for a variable,
including an optional pending set without registering it. Return a filtered
enumeration, integer range, continuous closed-interval domain, or an empty
vector for inconsistent finite bounds. Return `nothing` for an unbounded domain
without an enumeration; unbounded integers are never silently truncated.
"""
function _variable_domain(opt, variable, new_set = nothing)
    registered = (set for (function_, set) in values(opt.registry)
    if function_ isa VI && function_.value == variable.value)
    pending = isnothing(new_set) ? () : (new_set,)
    lower, upper = -Inf, Inf
    integer = false
    enumeration = nothing
    for set in Iterators.flatten((registered, pending))
        if set isa Union{MOI.Integer, MOI.ZeroOne}
            integer = true
            if set isa MOI.ZeroOne
                lower, upper = _tighten_lower(lower, 0), _tighten_upper(upper, 1)
            end
        elseif set isa Union{CPE.Domain, DiscreteSet}
            enumeration = isnothing(enumeration) ? collect(set.values) :
                          intersect(enumeration, set.values)
        elseif set isa MOI.EqualTo
            lower, upper = _tighten_lower(lower, set.value),
            _tighten_upper(upper, set.value)
        elseif set isa MOI.GreaterThan
            lower = _tighten_lower(lower, set.lower)
        elseif set isa MOI.LessThan
            upper = _tighten_upper(upper, set.upper)
        elseif set isa MOI.Interval
            lower, upper = _tighten_lower(lower, set.lower),
            _tighten_upper(upper, set.upper)
        end
    end
    if !isnothing(enumeration)
        filter!(x -> lower <= x <= upper && (!integer || isinteger(x)), enumeration)
        return integer ? Int.(enumeration) : enumeration
    end
    if isfinite(lower) && isfinite(upper)
        if integer
            return ceil(Int, lower):floor(Int, upper)
        end
        return if lower > upper
            Float64[]
        elseif lower == upper
            [lower]
        elseif lower isa Rational && upper isa Rational && typeof(lower) === typeof(upper)
            domain(Intervals.Interval{Intervals.Closed, Intervals.Closed}(lower, upper))
        elseif lower isa Union{Integer, Rational} && upper isa Union{Integer, Rational} &&
               (lower isa Rational || upper isa Rational)
            domain(Intervals.Interval{Intervals.Closed, Intervals.Closed}(
                Rational{BigInt}(lower), Rational{BigInt}(upper)))
        else
            T = float(promote_type(typeof(lower), typeof(upper)))
            lo, hi = _representable_interval(T, lower, upper)
            if !(isfinite(lo) && isfinite(hi) && lo <= hi)
                lo, hi = _representable_interval(BigFloat, lower, upper)
                isfinite(lo) && isfinite(hi) && lo <= hi ||
                    throw(ArgumentError("CBLS could not represent a search value within the real bounds."))
            end
            domain(Intervals.Interval{Intervals.Closed, Intervals.Closed}(lo, hi))
        end
    end
    # No artificial finite truncation of an unbounded integer domain.
    return nothing
end

"""
    _add_constraint_backend!(opt::Optimizer, variable::VI, set::VariableSet)

Apply the intersection of existing variable constraints with `set` to the local
search domain when finite, record integer/Boolean membership, and return a
typed constraint index sharing the variable's numeric index. Other overloads
translate their MOI set into a local-search penalty function and return its
backend constraint index. The caller owns input validation and MOI registration.
"""
function _add_constraint_backend!(opt::Optimizer, variable::VI, set::VariableSet)
    values = _variable_domain(opt, variable, set)
    if !isnothing(values)
        _set_domain!(opt, variable.value, values)
    end
    set isa Union{MOI.Integer, MOI.ZeroOne} && push!(opt.int_vars, variable.value)
    return CI{VI, typeof(set)}(variable.value)
end

## SECTION - Test Items
@testitem "Variable Index" begin
    using CBLS
    using JuMP

    model = Model(CBLS.Optimizer)

    @variable(model, 1≤X[1:4]≤4, Int)
    # @variable(model, Y[1:4], Bin)

    optimize!(model)
end

@testitem "CPE finite domain" tags=[:cpe, :moi] default_imports=false begin
    import CBLS
    import ConstraintProgrammingExtensions as CPE
    import MathOptInterface as MOI
    import Test: @test

    optimizer = CBLS.Optimizer()
    variable = MOI.add_variable(optimizer)
    set = CPE.Domain(Set([1, 3, 7]))
    @test MOI.supports_constraint(optimizer, MOI.VariableIndex, typeof(set))
    MOI.add_constraint(optimizer, variable, set)
    @test Set(CBLS.LS.get_domain(optimizer.solver, variable.value)) == set.values
end
