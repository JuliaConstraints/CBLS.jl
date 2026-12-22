MOI.supports(::Optimizer, ::MOI.ObjectiveSense) = true
function MOI.get(model::Optimizer, ::MOI.ObjectiveSense)
    return model.objective_sense
end
@optimizer_edit function MOI.set(
        model::Optimizer, ::MOI.ObjectiveSense, sense::MOI.OptimizationSense)
    model.objective_sense = sense
    _sync_objective!(model)
end

"""
    ScalarFunction{F <: Function, V <: Union{Nothing, VOV}} <: MOI.AbstractScalarFunction

A container to express any function with real value in JuMP syntax. Used with the `@objective` macro.

# Arguments:

  - `f::F`: function to be applied to `X`
  - `X::V`: a subset of the variables of the model.

The callback receives all values in insertion order when `X` is omitted, or an
indexed view in the order of `X`. Both minimization and maximization are selected
through JuMP's objective sense. The callback is retained by reference; copying a
`ScalarFunction` copies its variable indices but does not clone the callback.

```julia
# Applies to all variables in order of insertion.
# Recommended only when the function argument order does not matter.
@objective(model, Min, ScalarFunction(f))

# Generic use
@objective(model, Max, ScalarFunction(f, X))
```
"""
struct ScalarFunction{F <: Function, V <: Union{Nothing, VOV}} <: MOI.AbstractScalarFunction
    f::F
    X::V

    ScalarFunction(f, ::Nothing = nothing) = new{typeof(f), Nothing}(f, nothing)
    ScalarFunction(f, X::VOV) = new{typeof(f), VOV}(f, X)
end

# external constructors

ScalarFunction(f, x::VI) = ScalarFunction(f, VOV([x]))

# copy
function Base.copy(func::ScalarFunction)
    ScalarFunction(func.f, isnothing(func.X) ? nothing : copy(func.X))
end

# supports
function MOI.supports(::Optimizer,
        ::OF{ScalarFunction{F, V}}) where {F <: Function, V <: Union{Nothing, VI, VOV}}
    return true
end

# set
const ScalarPolynomial = Union{
    MOI.ScalarAffineFunction{<:Real}, MOI.ScalarQuadraticFunction{<:Real}}
const IntegerPolynomial = Union{
    MOI.ScalarAffineFunction{<:Integer}, MOI.ScalarQuadraticFunction{<:Integer}}
const SupportedObjective = Union{ScalarFunction, VI, ScalarPolynomial}
function MOI.supports(
        ::Optimizer, ::OF{F}
) where {F <: Union{
        VI, MOI.ScalarAffineFunction{<:Real}, MOI.ScalarQuadraticFunction{<:Real}}}
    return true
end
"""
    _objective_value(f, values)

Evaluate a supported objective against values indexed by MOI variable number.
`ScalarFunction` callbacks receive the whole assignment or an `ObjectiveSubset`;
standard MOI scalar functions use `MOIU.eval_variables`. Callback exceptions
propagate unchanged.
"""
_objective_value(f::ScalarFunction{F, Nothing}, values) where {F} = f.f(values)
"""
    ObjectiveSubset(values, variables) <: AbstractVector

Read-only indexed view of `values` in the order of a vector of MOI variable
indices. Both inputs are retained by reference. Access maps through each
index's `value`, so changes to the underlying assignment remain visible.
"""
struct ObjectiveSubset{T, A} <: AbstractVector{T}
    values::A
    variables::Vector{VI}
end
function ObjectiveSubset(values, variables)
    ObjectiveSubset{eltype(values), typeof(values)}(values, variables)
end
"""
    Base.size(x::ObjectiveSubset)

Return the one-dimensional size `(length(x.variables),)` of the objective view.
"""
Base.size(x::ObjectiveSubset) = (length(x.variables),)
"""
    Base.IndexStyle(::Type{<:ObjectiveSubset})

Declare linear indexing for the one-dimensional objective view.
"""
Base.IndexStyle(::Type{<:ObjectiveSubset}) = IndexLinear()
"""
    Base.getindex(x::ObjectiveSubset, i::Int)

Read the assignment value for the `i`th selected MOI variable. Bounds errors
from the selection or underlying assignment propagate; no copy is made.
"""
Base.getindex(x::ObjectiveSubset, i::Int) = x.values[x.variables[i].value]
function _objective_value(f::ScalarFunction{F, VOV}, values) where {F}
    f.f(ObjectiveSubset(values, f.X.variables))
end
function _objective_value(f::MOI.AbstractScalarFunction, values)
    MOIU.eval_variables(v -> values[v.value], f)
end
_objective_value(f::ScalarPolynomial, values) = _polynomial_value(f, values)

_stored_precision(::Real) = 0
_stored_precision(value::BigFloat) = precision(value)

function _affine_precision(terms, values, bits)
    for term in terms
        bits = max(bits, _stored_precision(term.coefficient),
            _stored_precision(values[term.variable.value]))
    end
    return bits
end

function _polynomial_precision(f::MOI.ScalarAffineFunction, values, bits)
    _affine_precision(f.terms, values, bits)
end
function _polynomial_precision(f::MOI.ScalarQuadraticFunction, values, bits)
    bits = _affine_precision(f.affine_terms, values, bits)
    for term in f.quadratic_terms
        bits = max(bits, _stored_precision(term.coefficient),
            _stored_precision(values[term.variable_1.value]), _stored_precision(values[term.variable_2.value]))
    end
    return bits
end

function _evaluate_polynomial(f::ScalarPolynomial, values)
    if f.constant isa BigFloat || BigFloat <: eltype(values)
        ambient = precision(BigFloat)
        bits = _polynomial_precision(f, values, max(ambient, _stored_precision(f.constant)))
        if bits > ambient
            return setprecision(BigFloat, bits) do
                MOIU.eval_variables(v -> values[v.value], f)
            end
        end
    end
    return MOIU.eval_variables(v -> values[v.value], f)
end

_polynomial_value(f::ScalarPolynomial, values) = _evaluate_polynomial(f, values)

function _integer_inputs(f::MOI.ScalarAffineFunction, values)
    all(term -> values[term.variable.value] isa Integer, f.terms)
end
function _integer_inputs(f::MOI.ScalarQuadraticFunction, values)
    return all(term -> values[term.variable.value] isa Integer, f.affine_terms) &&
           all(
        term -> values[term.variable_1.value] isa Integer &&
            values[term.variable_2.value] isa Integer,
        f.quadratic_terms)
end

function _polynomial_value(f::IntegerPolynomial, values)
    V = eltype(values)
    if !(V <: Integer) && (V <: AbstractFloat || !_integer_inputs(f, values))
        return _evaluate_polynomial(f, values)
    end
    preferred = promote_type(typeof(f.constant), V)
    T = isconcretetype(preferred) && preferred <: Union{Base.BitInteger, BigInt} ?
        preferred : Int
    try
        return _integer_polynomial(f, values, T)
    catch error
        error isa Union{InexactError, OverflowError} || rethrow()
        return _integer_polynomial(f, values, BigInt)
    end
end

function _integer_affine_value(terms, values, total::T) where {T <: Integer}
    for term in terms
        contribution = Base.Checked.checked_mul(
            T(term.coefficient), T(values[term.variable.value]))
        total = Base.Checked.checked_add(total, contribution)
    end
    return total
end

function _integer_polynomial(
        f::MOI.ScalarAffineFunction, values, ::Type{T}) where {T <: Integer}
    _integer_affine_value(f.terms, values, T(f.constant))
end

function _integer_polynomial(
        f::MOI.ScalarQuadraticFunction, values, ::Type{T}) where {T <: Integer}
    # MOI halves diagonal coefficients. Sum twice the polynomial so odd
    # diagonal coefficients retain their exact half-integer contribution.
    affine = _integer_affine_value(f.affine_terms, values, T(f.constant))
    total = Base.Checked.checked_add(affine, affine)
    for term in f.quadratic_terms
        scaled = Base.Checked.checked_mul(
            T(term.coefficient), T(values[term.variable_1.value]))
        contribution = Base.Checked.checked_mul(scaled, T(values[term.variable_2.value]))
        if term.variable_1 != term.variable_2
            contribution = Base.Checked.checked_add(contribution, contribution)
        end
        total = Base.Checked.checked_add(total, contribution)
    end
    return iseven(total) ? div(total, T(2)) : total // T(2)
end
"""
    _sync_objective!(opt)

Replace backend objectives with the optimizer's stored objective and sense.
Feasibility mode installs no objective; otherwise one callback evaluates the
stored MOI function. Reset the solver to the editable model, clear its objective
count, invalidate old results, and return `nothing`.
"""
function _sync_objective!(opt)
    opt.solver.model = opt.backend_model
    empty!(opt.backend_model.objectives)
    opt.backend_model.max_objs[] = 0
    sense!(opt, Val(opt.objective_sense == MOI.MAX_SENSE ? :max : :min))
    if !isnothing(opt.objective) && opt.objective_sense != MOI.FEASIBILITY_SENSE
        f = opt.objective
        objective!(opt, values -> _objective_value(f, values))
    end
    opt.optimized = false
    return nothing
end
@optimizer_edit function MOI.set(
        opt::Optimizer, ::OF{F}, f::F) where {F <: SupportedObjective}
    foreach(v -> _valid!(opt, v), _function_variables(f))
    opt.objective = copy(f)
    return _sync_objective!(opt)
end
function MOI.get(opt::Optimizer, ::MOI.ObjectiveFunctionType)
    return isnothing(opt.objective) ? MOI.ScalarAffineFunction{Float64} :
           typeof(opt.objective)
end
function MOI.get(opt::Optimizer, ::OF{F}) where {F}
    f = isnothing(opt.objective) ?
        MOI.ScalarAffineFunction(MOI.ScalarAffineTerm{Float64}[], 0.0) : opt.objective
    return f isa F ? copy(f) : convert(F, f)
end

"""
    MOIU.map_indices(index_map::Function, sf::ScalarFunction)

Copy the scalar callback carrier, remapping its explicit variable indices with
`index_map`. A carrier without an explicit subset retains `nothing` and never
calls the map. The callback itself is shared.
"""
function MOIU.map_indices(index_map::Function, sf::ScalarFunction{F, VOV}
) where {F <: Function}
    return ScalarFunction(sf.f, MOIU.map_indices(index_map, sf.X))
end

function MOIU.map_indices(::Function, sf::ScalarFunction{F, Nothing}) where {F <: Function}
    return ScalarFunction(sf.f, nothing)
end

"""
    MOIU._to_string(options, model, f::ScalarFunction)

Return a textual label containing the callback carrier's concrete type. This
printer does not expand or execute the callback or inspect its variable subset.
"""
function MOIU._to_string(::MOIU._PrintOptions, ::MOI.ModelLike, f::ScalarFunction)
    return "Scalar Objective function: $(typeof(f))"
end
