# Metadata lives at the MOI boundary, never in the candidate/movement loop.
"""
    MOI.is_valid(opt::Optimizer, index)

Return whether a variable index is in the solver's current one-based variable
range, or a constraint index is registered in `opt`. Indices do not carry an
optimizer identity, so an index from another model can have the same value.
"""
MOI.is_valid(opt::Optimizer, variable::VI) = 1 <= variable.value <=
                                             LS.length_vars(opt.solver)
MOI.is_valid(opt::Optimizer, index::CI) = haskey(opt.registry, index)
"""
    _valid!(opt, index)

Return `nothing` for a valid MOI index; otherwise throw `MOI.InvalidIndex(index)`.
This check does not modify the model.
"""
_valid!(opt, index) = MOI.is_valid(opt, index) ? nothing : throw(MOI.InvalidIndex(index))
"""
    _function_variables(f)

Collect the variable indices referenced by an MOI function. A variable becomes
a one-element tuple, a vector function exposes its existing `variables` vector,
and other functions are traversed with `MOIU.map_indices` and deduplicated in
first-occurrence order. The vector-function result aliases the function.
"""
_function_variables(f::VI) = (f,)
_function_variables(f::VOV) = f.variables
function _function_variables(f::MOI.AbstractFunction)
    result = VI[]
    MOIU.map_indices(f) do variable
        variable isa VI && push!(result, variable)
        return variable
    end
    return unique(result)
end
"""
    _has_lower(set)

Return whether `set` is a greater-than, equality, or interval bound. Used to
reject a second lower bound on the same MOI variable.
"""
_has_lower(set) = set isa Union{MOI.GreaterThan, MOI.EqualTo, MOI.Interval}
"""
    _has_upper(set)

Return whether `set` is a less-than, equality, or interval bound. Used to reject
a second upper bound on the same MOI variable.
"""
_has_upper(set) = set isa Union{MOI.LessThan, MOI.EqualTo, MOI.Interval}

"""
    MOI.add_constraint(opt::Optimizer, f::F, set::S)

Validate supported function/set types, referenced variables, vector dimensions,
and duplicate variable bounds; then copy the inputs, add the backend constraint,
and record its typed MOI index. A successful insertion invalidates old results.
Edits are serialized and rejected while optimization owns the model. Validation
errors occur before backend insertion; backend failures are not rolled back.
"""
@optimizer_edit function MOI.add_constraint(
        opt::Optimizer, f::F, set::S
) where {F <: MOI.AbstractFunction, S <: MOI.AbstractSet}
    MOI.supports_constraint(opt, F, S) || throw(MOI.UnsupportedConstraint{F, S}())
    foreach(variable -> _valid!(opt, variable), _function_variables(f))
    if set isa MOI.AbstractVectorSet
        MOI.output_dimension(f) == MOI.dimension(set) ||
            throw(DimensionMismatch("function and set dimensions differ"))
    end
    if f isa VI
        for (old_f, old_set) in values(opt.registry)
            old_f == f || continue
            _has_lower(old_set) && _has_lower(set) &&
                throw(MOI.LowerBoundAlreadySet{typeof(old_set), S}(f))
            _has_upper(old_set) && _has_upper(set) &&
                throw(MOI.UpperBoundAlreadySet{typeof(old_set), S}(f))
        end
        haskey(opt.registry, CI{F, S}(f.value)) &&
            throw(MOI.AddConstraintNotAllowed{F, S}("duplicate variable constraint"))
    end
    owned_f, owned_set = copy(f), copy(set)
    opt.solver.model = opt.backend_model
    index = _post_constraint!(opt, owned_f, owned_set)
    opt.registry[index] = (owned_f, owned_set)
    opt.optimized = false
    return index
end

MOI.get(opt::Optimizer, ::MOI.ListOfVariableIndices) = VI.(1:LS.length_vars(opt.solver))
function MOI.get(opt::Optimizer, ::MOI.ListOfConstraintIndices{F, S}) where {F, S}
    return sort!(CI{F, S}[index for index in keys(opt.registry) if index isa CI{F, S}];
        by = x -> x.value)
end
function MOI.get(opt::Optimizer, ::MOI.NumberOfConstraints{F, S}) where {F, S}
    return count(index -> index isa CI{F, S}, keys(opt.registry))
end
function MOI.get(opt::Optimizer, ::MOI.ListOfConstraintTypesPresent)
    types = Set{Tuple{Type, Type}}((typeof(f), typeof(set))
    for (f, set) in values(opt.registry))
    return sort!(collect(types); by = string)
end
function MOI.get(opt::Optimizer, ::MOI.ConstraintFunction, index::CI)
    _valid!(opt, index)
    return copy(opt.registry[index][1])
end
function MOI.get(opt::Optimizer, ::MOI.ConstraintSet, index::CI)
    _valid!(opt, index)
    return copy(opt.registry[index][2])
end
"""
    MOI.delete(opt::Optimizer, index)

Check the variable or constraint index, then throw `MOI.DeleteNotAllowed`.
Structural deletion requires rebuilding through `MOI.empty!` and `MOI.copy_to`.
"""
@optimizer_edit function MOI.delete(opt::Optimizer, index::Union{VI, CI})
    _valid!(opt, index)
    throw(MOI.DeleteNotAllowed(
        index, "CBLS requires empty! and copy_to for structural deletion"))
end
"""
    MOI.modify(opt::Optimizer, index::CI, change)

Validate `index`, then throw `MOI.ModifyConstraintNotAllowed`; rebuild the model
to change constraint coefficients. No modification is applied.
"""
@optimizer_edit function MOI.modify(
        opt::Optimizer, index::CI, change::MOI.AbstractFunctionModification)
    _valid!(opt, index)
    throw(MOI.ModifyConstraintNotAllowed(
        index, change, "rebuild the model to modify constraints"))
end
@optimizer_edit function MOI.set(
        opt::Optimizer, attr::Union{MOI.ConstraintFunction, MOI.ConstraintSet}, index::CI, value
)
    _valid!(opt, index)
    throw(MOI.SetAttributeNotAllowed(attr, "rebuild the model to replace constraint data"))
end

MOI.supports(::Optimizer, ::MOI.Name) = true
MOI.get(opt::Optimizer, ::MOI.Name) = opt.model_name
@optimizer_edit function MOI.set(opt::Optimizer, ::MOI.Name, value::String)
    opt.model_name = value
    nothing
end
MOI.supports(::Optimizer, ::MOI.VariableName, ::Type{VI}) = true
MOI.supports(::Optimizer, ::MOI.ConstraintName, ::Type{<:CI}) = true
MOI.supports(::Optimizer, ::MOI.ConstraintName, ::Type{<:CI{VI}}) = false
function MOI.get(opt::Optimizer, ::MOI.VariableName, index::VI)
    _valid!(opt, index)
    return get(opt.variable_names, index, "")
end
@optimizer_edit function MOI.set(
        opt::Optimizer, ::MOI.VariableName, index::VI, value::String)
    _valid!(opt, index)
    opt.variable_names[index] = value
    return nothing
end
function MOI.get(opt::Optimizer, ::MOI.ConstraintName, index::CI)
    _valid!(opt, index)
    return get(opt.constraint_names, index, "")
end
@optimizer_edit function MOI.set(
        opt::Optimizer, attr::MOI.ConstraintName, index::CI, value::String)
    _valid!(opt, index)
    index isa CI{VI} && throw(MOI.VariableIndexConstraintNameError())
    MOI.supports(opt, attr, typeof(index)) || throw(MOI.UnsupportedAttribute(attr))
    opt.constraint_names[index] = value
    return nothing
end
"""
    _named_index(names, type, name)

Find the sole index of `type` with the requested name in a name dictionary.
Return `nothing` when absent and throw an error when the name is ambiguous.
"""
function _named_index(names, type, name)
    indices = [index for (index, value) in names if value == name && index isa type]
    length(indices) <= 1 || error("multiple indices have name $name")
    return isempty(indices) ? nothing : only(indices)
end
function MOI.get(opt::Optimizer, ::Type{VI}, name::String)
    _named_index(opt.variable_names, VI, name)
end
function MOI.get(opt::Optimizer, ::Type{CI{F, S}}, name::String) where {F, S}
    return _named_index(opt.constraint_names, CI{F, S}, name)
end
function MOI.get(opt::Optimizer, ::Type{CI}, name::String)
    _named_index(opt.constraint_names, CI, name)
end
function MOI.get(opt::Optimizer, ::MOI.ListOfVariableAttributesSet)
    return isempty(opt.variable_names) ? MOI.AbstractVariableAttribute[] :
           MOI.AbstractVariableAttribute[MOI.VariableName()]
end
function MOI.get(opt::Optimizer, ::MOI.ListOfConstraintAttributesSet{F, S}) where {F, S}
    return any(index -> index isa CI{F, S}, keys(opt.constraint_names)) ?
           MOI.AbstractConstraintAttribute[MOI.ConstraintName()] :
           MOI.AbstractConstraintAttribute[]
end
function MOI.get(opt::Optimizer, ::MOI.ListOfModelAttributesSet)
    attrs = MOI.AbstractModelAttribute[]
    isempty(opt.model_name) || push!(attrs, MOI.Name())
    opt.objective_sense == MOI.FEASIBILITY_SENSE || push!(attrs, MOI.ObjectiveSense())
    isnothing(opt.objective) || push!(attrs, MOI.ObjectiveFunction{typeof(opt.objective)}())
    return attrs
end

# Standard MOI numerical forms, alongside the exact XCSP3 carriers.
function MOI.supports_constraint(
        ::Optimizer, ::Type{<:ScalarPolynomial}, ::Type{<:NumericBoundSet})
    true
end

_bound_gap(value, bound) = Float64(value - bound)
_bound_gap(value::Integer, bound::Integer) = Float64(big(value) - big(bound))
function _bound_gap(value::Union{Integer, Rational}, bound::Rational)
    Float64(big(value) - big(bound))
end
_bound_gap(value::Rational, bound::Integer) = Float64(big(value) - big(bound))
@inline function _bound_gap(value::T, bound::T) where {T <: Base.BitInteger}
    difference, overflow = Base.Checked.sub_with_overflow(value, bound)
    return overflow ? Float64(big(value) - big(bound)) : Float64(difference)
end

_bound_spacing(::Real) = 0
_bound_spacing(x::AbstractFloat) = iszero(x) ? zero(x) : eps(x)
function _bound_spacing(x::BigFloat)
    return setprecision(BigFloat, precision(x)) do
        iszero(x) ? zero(x) : eps(x)
    end
end

_float_precision(::Real) = 0
_float_precision(x::AbstractFloat) = precision(x)

@inline function _floating_bound_gap(value, bound)
    (value isa BigFloat || bound isa BigFloat) || return value - bound
    bits = max(_float_precision(value), _float_precision(bound))
    return setprecision(BigFloat, bits) do
        value - bound
    end
end

_exact_bound_value(x::Union{Integer, Rational, AbstractFloat}) = Rational{BigInt}(x)
function _exact_bound_value(x::BigFloat)
    return setprecision(BigFloat, precision(x)) do
        Rational{BigInt}(x)
    end
end
function _floating_bound_gap(value::Union{Integer, Rational}, bound::AbstractFloat)
    _exact_bound_value(value) - _exact_bound_value(bound)
end
function _floating_bound_gap(value::AbstractFloat, bound::Union{Integer, Rational})
    _exact_bound_value(value) - _exact_bound_value(bound)
end

_within_bound_tolerance(value, bound, gap, tolerance) = gap <= tolerance
@inline function _within_bound_tolerance(value, bound, gap::AbstractFloat, tolerance)
    # A rounded gap can straddle the threshold, including when a native
    # subtraction overflows but epsilon has a wider exponent range.
    nextfloat(gap) <= tolerance && return true
    prevfloat(gap) > tolerance && return false
    return _exact_bound_value(value) - _exact_bound_value(bound) <= tolerance
end

@inline function _upper_bound_penalty(value, bound, epsilon)
    value <= bound && return 0.0
    value > bound || return Inf
    if (value isa AbstractFloat || bound isa AbstractFloat) && isfinite(value) &&
       isfinite(bound)
        gap = _floating_bound_gap(value, bound)
        tolerance = isnothing(epsilon) ? max(_bound_spacing(value), _bound_spacing(bound)) :
                    epsilon
        !iszero(tolerance) && _within_bound_tolerance(value, bound, gap, tolerance) &&
            return 0.0
        return max(nextfloat(0.0), Float64(gap))
    end
    # A violated bound must stay strictly positive even after converting the
    # difference from the source numeric type to the solver's Float64 score.
    return max(nextfloat(0.0), _bound_gap(value, bound))
end

function _polynomial_penalty(value, set::MOI.LessThan, epsilon = nothing)
    _upper_bound_penalty(value, set.upper, epsilon)
end
function _polynomial_penalty(value, set::MOI.GreaterThan, epsilon = nothing)
    _upper_bound_penalty(set.lower, value, epsilon)
end
function _polynomial_penalty(value, set::MOI.EqualTo, epsilon = nothing)
    max(_upper_bound_penalty(value, set.value, epsilon),
        _upper_bound_penalty(set.value, value, epsilon))
end
function _polynomial_penalty(value, set::MOI.Interval, epsilon = nothing)
    max(_upper_bound_penalty(set.lower, value, epsilon),
        _upper_bound_penalty(value, set.upper, epsilon))
end

function _add_constraint_backend!(opt::Optimizer, f::ScalarPolynomial, set::NumericBoundSet)
    variables = _function_variables(f)
    position = Dict(variable => i for (i, variable) in enumerate(variables))
    local_f = MOIU.map_indices(variable -> VI(position[variable]), f)
    epsilon = opt.epsilon
    error = function (values; X = nothing)
        value = _polynomial_value(local_f, values)
        return _polynomial_penalty(value, set, epsilon)
    end
    index = constraint!(opt, error, getfield.(variables, :value))
    return CI{typeof(f), typeof(set)}(index)
end
MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{MOI.AllDifferent}) = true
MOI.supports_constraint(::Optimizer, ::Type{VOV}, ::Type{CPE.AllEqual}) = true
function _add_constraint_backend!(
        opt::Optimizer, f::VOV, set::Union{MOI.AllDifferent, CPE.AllEqual})
    kind = set isa MOI.AllDifferent ? :all_different : :all_equal
    index = constraint!(opt, Constraints.make_penalty(kind), getfield.(f.variables, :value))
    return CI{VOV, typeof(set)}(index)
end
