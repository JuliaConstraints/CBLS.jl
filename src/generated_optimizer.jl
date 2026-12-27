"""
    FacadeContract(id, pairs::Tuple; version="1")

Name and version of a solver facade with its allowed `(FunctionType, SetType)`
pairs. Each pair must contain subtypes of the MOI function/set abstractions and
must be unique, otherwise construction throws `ArgumentError`. The facade still
checks the backend's capabilities before accepting a constraint. The version is
metadata and does not select solver behavior.
"""
struct FacadeContract{P <: Tuple}
    id::String
    version::String
    constraints::P
end
function FacadeContract(id::AbstractString, pairs::Tuple; version = "1")
    for (F, S) in pairs
        F <: MOI.AbstractFunction && S <: MOI.AbstractSet ||
            throw(ArgumentError("invalid MOI constraint pair"))
    end
    length(unique(pairs)) == length(pairs) ||
        throw(ArgumentError("duplicate MOI constraint pair"))
    return FacadeContract(String(id), String(version), pairs)
end
"""
    AbstractStrategyOptimizer <: MOI.AbstractOptimizer

Shared MOI protocol for facades with `backend`, `contract`, and `configure`
fields. Constraints are restricted by the contract; variables, attributes,
deletion, modification, and result queries delegate to the backend. Optimization
runs the configuration callback once before calling the backend.
"""
abstract type AbstractStrategyOptimizer <: MOI.AbstractOptimizer end
"""
    StrategyOptimizer(backend, contract::FacadeContract; configure=identity)

Wrap an existing MOI optimizer with an explicit supported-constraint contract.
The wrapper retains the backend and callback by reference. `configure(backend)`
runs before each optimization, outside the local-search loop; its return value
is ignored and its exceptions propagate without starting optimization.
"""
struct StrategyOptimizer{B <: MOI.AbstractOptimizer, C <: FacadeContract, F} <:
       AbstractStrategyOptimizer
    backend::B
    contract::C
    configure::F
end
function StrategyOptimizer(
        backend::MOI.AbstractOptimizer, contract::FacadeContract; configure = identity)
    return StrategyOptimizer(backend, contract, configure)
end

"""
    @optimizer_family Name

Define a facade type and constructor
`Name(backend, contract; configure=identity)` implementing the shared
`AbstractStrategyOptimizer` protocol. `Name` must be a symbol or expansion
throws `ArgumentError`. Configuration values are held in fields and do not
create a new method for every hyperparameter choice.
"""
macro optimizer_family(name)
    name isa Symbol || throw(ArgumentError("optimizer family needs a type name"))
    return esc(
        quote
        struct $name{B <: $(MOI.AbstractOptimizer), C <: $(FacadeContract), F} <:
               $(AbstractStrategyOptimizer)
            backend::B
            contract::C
            configure::F
        end
        function $name(backend::$(MOI.AbstractOptimizer),
                contract::$(FacadeContract); configure = identity)
            $name(backend, contract, configure)
        end
    end,
    )
end

"""
    MOI.supports_constraint(m::AbstractStrategyOptimizer, F, S)

Return true only when `(F, S)` occurs in the facade's contract and the wrapped
backend supports that exact function/set pair.
"""
function MOI.supports_constraint(
        m::AbstractStrategyOptimizer, ::Type{F}, ::Type{S}
) where {F <: MOI.AbstractFunction, S <: MOI.AbstractSet}
    return (F, S) in m.contract.constraints && MOI.supports_constraint(m.backend, F, S)
end
"""
    MOI.add_constraint(m::AbstractStrategyOptimizer, f, set)

Check the contract and backend support, throwing `MOI.UnsupportedConstraint`
when either refuses the pair. Otherwise delegate insertion and return the
backend's constraint index. The wrapper adds no independent registry.
"""
function MOI.add_constraint(
        m::AbstractStrategyOptimizer, f::F, s::S
) where {F <: MOI.AbstractFunction, S <: MOI.AbstractSet}
    MOI.supports_constraint(m, F, S) || throw(MOI.UnsupportedConstraint{F, S}())
    return MOI.add_constraint(m.backend, f, s)
end
"""
    MOI.add_variable(m::AbstractStrategyOptimizer)

Delegate variable insertion and return the backend's MOI variable index.
"""
MOI.add_variable(m::AbstractStrategyOptimizer) = MOI.add_variable(m.backend)
"""
    MOI.supports_incremental_interface(m::AbstractStrategyOptimizer)

Report the wrapped backend's incremental-interface capability.
"""
MOI.supports_incremental_interface(m::AbstractStrategyOptimizer) = MOI.supports_incremental_interface(m.backend)
"""
    MOI.copy_to(m::AbstractStrategyOptimizer, src::MOI.ModelLike)

Copy an MOI source through the facade's supported interface and return the
`MOI.Utilities.IndexMap`. Unsupported contract pairs can reject the copy after
earlier entries have been copied; the operation is not transactional.
"""
MOI.copy_to(m::AbstractStrategyOptimizer, src::MOI.ModelLike) = MOIU.default_copy_to(m, src)
"""
    MOI.empty!(m::AbstractStrategyOptimizer)

Clear the backend model and return its result. The facade contract and
configuration callback remain attached.
"""
MOI.empty!(m::AbstractStrategyOptimizer) = MOI.empty!(m.backend)
"""
    MOI.is_empty(m::AbstractStrategyOptimizer)

Return the wrapped backend's model-emptiness status.
"""
MOI.is_empty(m::AbstractStrategyOptimizer) = MOI.is_empty(m.backend)
"""
    MOI.is_valid(m::AbstractStrategyOptimizer, index)

Delegate variable or constraint index validation to the backend.
"""
MOI.is_valid(m::AbstractStrategyOptimizer, i::Union{VI, CI}) = MOI.is_valid(m.backend, i)
"""
    MOI.delete(m::AbstractStrategyOptimizer, index_or_indices)

Delegate deletion of one variable/constraint index or a vector of indices.
Backend capability, edit restrictions, and exceptions apply unchanged.
"""
MOI.delete(m::AbstractStrategyOptimizer, i::Union{VI, CI}) = MOI.delete(m.backend, i)
function MOI.delete(m::AbstractStrategyOptimizer, is::Vector{<:Union{VI, CI}})
    MOI.delete(m.backend, is)
end
"""
    MOI.modify(m::AbstractStrategyOptimizer, index, change)

Delegate a constraint-function modification to the backend. No contract entry
or wrapper state is changed; backend refusal propagates.
"""
function MOI.modify(
        m::AbstractStrategyOptimizer, i::CI, change::MOI.AbstractFunctionModification)
    return MOI.modify(m.backend, i, change)
end
"""
    MOI.optimize!(m::AbstractStrategyOptimizer)

Call `m.configure(m.backend)` and then optimize the backend, returning the
backend result. Configuration runs once per call, and exceptions from either
step propagate. Results remain owned by the backend.
"""
function MOI.optimize!(m::AbstractStrategyOptimizer)
    # Configuration runs outside the solver hot loop on the editable model.
    m.configure(m.backend)
    return MOI.optimize!(m.backend)
end
"""
    MOI.get(m::AbstractStrategyOptimizer, attribute[, index])
    MOI.get(m::AbstractStrategyOptimizer, IndexType, name)

Return the contract identifier for `MOI.SolverName`. Delegate other optimizer,
model, variable, and constraint attributes and name lookups to the backend.
Result availability and return ownership follow the backend's methods.
"""
MOI.get(m::AbstractStrategyOptimizer, ::MOI.SolverName) = m.contract.id
for A in (MOI.AbstractOptimizerAttribute, MOI.AbstractModelAttribute)
    @eval begin
        MOI.get(m::AbstractStrategyOptimizer, a::$A) = MOI.get(m.backend, a)
        "Forward optimizer/model attribute writes to the wrapped backend without altering the facade contract."
        MOI.set(m::AbstractStrategyOptimizer, a::$A, value) = MOI.set(m.backend, a, value)
        "Report the wrapped backend's support for an optimizer or model attribute."
        MOI.supports(m::AbstractStrategyOptimizer, a::$A) = MOI.supports(m.backend, a)
    end
end
for (A, I) in ((MOI.AbstractVariableAttribute, VI), (MOI.AbstractConstraintAttribute, CI))
    @eval begin
        MOI.get(m::AbstractStrategyOptimizer, a::$A, i::$I) = MOI.get(m.backend, a, i)
        MOI.set(m::AbstractStrategyOptimizer, a::$A, i::$I, value) = MOI.set(
            m.backend, a, i, value)
        MOI.supports(m::AbstractStrategyOptimizer, a::$A, ::Type{I}) where {I <: $I} = MOI.supports(
            m.backend, a, I)
    end
end
function MOI.get(m::AbstractStrategyOptimizer, ::Type{VI}, name::String)
    MOI.get(m.backend, VI, name)
end
function MOI.get(m::AbstractStrategyOptimizer, ::Type{I}, name::String) where {I <: CI}
    MOI.get(m.backend, I, name)
end
