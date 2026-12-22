"""
    Optimizer <: MOI.AbstractOptimizer

MOI adapter around a `LocalSearchSolvers.MainSolver` and its editable model.
Registered functions/sets and names are kept at the MOI boundary; optimization
uses a copied search model so subsequent edits retain the original structure.

# Fields

  - `solver::LS.MainSolver`: The main solver used for local search.
  - `backend_model`: Editable local-search model, retained across optimization.
  - `int_vars::Set{Int}`: Set of integer variables.
  - `compare_vars::Set{Int}`: Set of variables to compare.
  - `registry`: Owned function/set copies keyed by typed MOI constraint index.
  - `variable_names`, `constraint_names`, `model_name`: MOI naming metadata.
  - `objective`, `objective_sense`: Stored objective carrier and optimization sense.
  - `silent`: Requested MOI verbosity setting.
  - `optimized`: Whether the latest search has completed with queryable results.
  - `copy_memo`: Per-optimizer scratch for copying the search model, cleared after each copy.
  - `lifecycle`: Ownership guard serializing edits, preparation, and optimization.
"""
mutable struct Optimizer{S <: LS.MainSolver} <: MOI.AbstractOptimizer
    solver::S
    backend_model::LS._Model
    int_vars::Set{Int}
    compare_vars::Set{Int}
    registry::Dict{Any, Tuple{Any, Any}}
    variable_names::Dict{VI, String}
    constraint_names::Dict{Any, String}
    objective::Any
    objective_sense::MOI.OptimizationSense
    model_name::String
    silent::Bool
    optimized::Bool
    epsilon::Union{Nothing, Real}
    lifecycle::LS.ModelLifecycle
    copy_memo::IdDict{Any, Any}
end

"""
    @optimizer_edit function definition

Wrap a function body in edit guards for both its optimizer and editable backend
model. The optimizer must be the first positional argument and expose
`backend_model` and lifecycle state. Edits serialize with preparation and are
rejected while optimization holds an exclusive lease. The body result and
exceptions are preserved; the guards do not roll back partial mutations.
"""
macro optimizer_edit(def)
    signature = def.args[1]
    signature.head == :where && (signature = signature.args[1])
    firstarg = signature.args[2]
    variable = firstarg isa Symbol ? firstarg : firstarg.args[1]
    body = def.args[2]
    def.args[2] = :(LS._edit_model!(
        () -> LS._edit_model!(() -> $body, $variable.backend_model), $variable))
    return esc(def)
end

"""
    Optimizer(model = LS.model(); options = Options(), communication = Val(:distributed),
              epsilon = nothing)

Wrap an editable local-search model and create its solver with `options`.
Existing local-search objective sense is captured, but constraint/name metadata
starts empty; use `MOI.copy_to` to populate a complete MOI model. The model is
retained by reference rather than copied.

`communication=Val(:local)` creates an optimizer with process-local solver channels;
remote worker budgets are rejected by LocalSearchSolvers. Resets and repeated solves
retain this communication mode. The default preserves distributed execution.

For scalar floating-point polynomial constraints, the default `epsilon=nothing`
allows one unit of floating-point spacing at the operands' scale. The spacing
uses the operands' precision, including the precision stored in each BigFloat.
Pass a nonnegative absolute `epsilon` to override it, or `epsilon=0` for exact
comparison. Variable domains and constraints evaluated entirely with exact
numbers retain their semantics.

# Arguments

  - `model`: The model to be optimized.
  - `options::Options`: Options for configuring the solver.

# Returns

  - `Optimizer`: An instance of the optimizer.
"""
Optimizer(; penalties = nothing, penalty_policy = nothing, penalty_evaluations = 1, kwargs...) = Optimizer(
    LS.model(; penalties, penalty_policy, penalty_evaluations); kwargs...)

function Optimizer(
        model::LS._Model; options = Options(), communication = Val(:distributed),
        epsilon = nothing)
    if !isnothing(epsilon)
        epsilon isa Real && !(epsilon isa Bool) && isfinite(epsilon) && epsilon >= 0 ||
            throw(ArgumentError("epsilon must be finite and nonnegative"))
    end
    initial_objective = LS.is_sat(model) ? nothing :
                        ScalarFunction(LS.get_objective(model, 1).f)
    initial_sense = if isnothing(initial_objective)
        MOI.FEASIBILITY_SENSE
    elseif LS.sense(model) == 1
        MOI.MIN_SENSE
    else
        MOI.MAX_SENSE
    end
    return Optimizer(
        solver(model; options = options, communication),
        model,
        Set{Int}(),
        Set{Int}(), Dict{Any, Tuple{Any, Any}}(), Dict{VI, String}(), Dict{Any, String}(),
        initial_objective, initial_sense, "", false, false, epsilon, LS.ModelLifecycle(), IdDict()
    )
end

# forward functions from Solver
@forward Optimizer.solver LS.variable!, LS._set_domain!, LS.constraint!, LS.solution
@forward Optimizer.solver LS.max_domains_size, LS.objective!, LS._inc_cons!
@forward Optimizer.solver LS._best_bound, LS.best_value, LS.is_sat, LS.get_value
@forward Optimizer.solver LS.domain_size, LS.best_values, LS._max_cons, LS.update_domain!
@forward Optimizer.solver LS.get_variable, LS.has_solution, LS.sense, LS.sense!
@forward Optimizer.solver LS.time_info, LS.status, LS.length_vars

# forward functions from Solver (from Options)
@forward Optimizer.solver LS.set_option!, LS.get_option

"""
    MOI.get(::Optimizer, ::MOI.SolverName)

Get the name of the solver.

# Arguments

  - `::Optimizer`: The optimizer instance.

# Returns

  - `String`: The name of the solver.
"""
MOI.get(::Optimizer, ::MOI.SolverName) = "CBLS"

"""
    MOI.set(::Optimizer, ::MOI.Silent, bool = true)

Set the verbosity of the solver.

# Arguments

  - `::Optimizer`: The optimizer instance.
  - `::MOI.Silent`: The silent option for the solver.
  - `bool::Bool`: Whether to set the solver to silent mode.

# Returns

  - `Nothing`
"""
@optimizer_edit function MOI.set(opt::Optimizer, ::MOI.Silent, value::Bool)
    opt.silent = value
    set_option!(opt, "print_level", value ? :silent : :minimal)
    set_option!(opt, "log_mode", value ? :silent : :minimal)
    return nothing
end
MOI.supports(::Optimizer, ::MOI.Silent) = true
MOI.get(opt::Optimizer, ::MOI.Silent) = opt.silent

"""
    MOI.is_empty(model::Optimizer)

Check if the model is empty.

# Arguments

  - `model::Optimizer`: The optimizer instance.

# Returns

  - `Bool`: True if the model is empty, false otherwise.
"""
function MOI.is_empty(model::Optimizer)
    return LS._is_empty(model.solver) && isempty(model.registry) &&
           isnothing(model.objective) && model.objective_sense == MOI.FEASIBILITY_SENSE &&
           isempty(model.model_name)
end

"""
    MOI.supports_incremental_interface(::Optimizer)

Check if the optimizer supports incremental interface.

# Arguments

  - `::Optimizer`: The optimizer instance.

# Returns

  - `Bool`: True if the optimizer supports incremental interface, false otherwise.
"""
MOI.supports_incremental_interface(::Optimizer) = true

"""
    MOI.copy_to(model::Optimizer, src::MOI.ModelLike)

Copy the source model to the optimizer.

# Arguments

  - `model::Optimizer`: The optimizer instance.
  - `src::MOI.ModelLike`: The source model to be copied.

# Returns

  - `MOI.Utilities.IndexMap`: Mapping from source indices to destination indices.
"""
function MOI.copy_to(model::Optimizer, src::MOI.ModelLike)
    return MOIU.default_copy_to(model, src)
end

"""
    MOI.optimize!(model::Optimizer)

Optimize the model using the optimizer.

# Arguments

  - `model::Optimizer`: The optimizer instance.

# Returns

  - `Nothing`
"""
function MOI.optimize!(optimizer::Optimizer)
    lease = LS._lease_model!(optimizer; exclusive = true)
    backend_lease = nothing
    try
        backend_lease = LS._lease_model!(optimizer.backend_model; exclusive = true)
        _optimize_owned!(optimizer)
    finally
        backend_lease === nothing || LS._release_model!(backend_lease)
        LS._release_model!(lease)
    end
end
"""
    _search_copy(model, memo)

Copy the complete mutable graph under the optimizer's exclusive lease. Reuse
only the identity table's capacity, never objects from a previous solve.
"""
function _search_copy(model, memo::IdDict)
    try
        return Base.deepcopy_internal(model, memo)::typeof(model)
    finally
        # empty!(::IdDict) discards capacity on Julia 1.12 and 1.13.
        for key in keys(memo)
            delete!(memo, key)
        end
    end
end

"""
    _prepare_constraint_domains!(optimizer, model, index, function_, set)

Dispatch hook for domain-sensitive constraint preparation before search.
Extensions specialize it for their own set families; the default does nothing,
so sessions without the extension pay only the registry loop.
"""
_prepare_constraint_domains!(optimizer, model, index, function_, set) = nothing

"""
    _prepare_search_domains!(optimizer, model)

Run the per-constraint domain preparation hooks over the registry and return
the mutated search model.
"""
function _prepare_search_domains!(optimizer, model)
    for (index, (function_, set)) in optimizer.registry
        _prepare_constraint_domains!(optimizer, model, index, function_, set)
    end
    return model
end

"""
    _optimize_owned!(optimizer::Optimizer)

Run optimization while the caller holds optimizer/backend leases. Require
explicit finite domains, mark an empty domain immediately infeasible, otherwise
copy the editable model, prepare domain-sensitive evaluators through dispatch hooks, and solve
with copied strategies. Set `optimized=true` only on a normal return. Failure
leaves results invalid and propagates; the editable model is retained.
"""
function _optimize_owned!(optimizer::Optimizer)
    optimizer.optimized = false
    # Preserve the editable model across solver specialization and repeated runs.
    for index in 1:LS.length_vars(optimizer.backend_model)
        variable = VI(index)
        # The editable model already stores each finite intersection. Only
        # an empty domain needs classification as unbounded or infeasible.
        isempty(LS.get_variable(optimizer.backend_model, index)) || continue
        d = _variable_domain(optimizer, variable)
        if isnothing(d)
            throw(ArgumentError("CBLS requires an explicit finite domain for variable $(variable.value)"))
        elseif isempty(d)
            optimizer.solver = LS.solver(
                optimizer.backend_model; options = optimizer.solver.options,
                strategies = optimizer.solver.strategies, communication = LS.communication_mode(optimizer.solver))
            optimizer.solver.status = :infeasible
            optimizer.optimized = true
            return nothing
        end
    end
    search_model = _search_copy(optimizer.backend_model, optimizer.copy_memo)
    _prepare_search_domains!(optimizer, search_model)
    optimizer.solver = LS.solver(search_model;
        options = optimizer.solver.options, strategies = deepcopy(optimizer.solver.strategies),
        communication = LS.communication_mode(optimizer.solver))
    solve!(optimizer.solver)
    optimizer.optimized = true
    return nothing
end

"""
    DiscreteSet(values)

Create a discrete set of values.

# Arguments

  - `values::Vector{T}`: A vector of values to include in the set.

# Returns

  - `DiscreteSet{T}`: A discrete set containing the specified values.
"""
struct DiscreteSet{T <: Number} <: MOI.AbstractScalarSet
    values::Vector{T}
end
DiscreteSet(values) = DiscreteSet(collect(values))
DiscreteSet(first::T, rest::T...) where {T <: Number} = DiscreteSet(T[first, rest...])

"""
    Base.copy(set::DiscreteSet)

Copy a discrete set.

# Arguments

  - `set::DiscreteSet`: The discrete set to be copied.

# Returns

  - `DiscreteSet`: A copy of the discrete set.
"""
Base.copy(set::DiscreteSet) = DiscreteSet(copy(set.values))

"""
    MOI.empty!(opt)

Empty the optimizer.

# Arguments

  - `opt::Optimizer`: The optimizer instance.

# Returns

  - `Nothing`
"""
@optimizer_edit function MOI.empty!(opt::Optimizer)
    opt.backend_model = LS.model(; penalties = opt.backend_model.penalties,
        penalty_policy = opt.backend_model.penalty_policy,
        penalty_evaluations = opt.backend_model.penalty_evaluations)
    opt.solver = LS.solver(opt.backend_model; options = opt.solver.options,
        strategies = opt.solver.strategies, communication = LS.communication_mode(opt.solver))
    empty!(opt.copy_memo)
    empty!(opt.int_vars)
    empty!(opt.compare_vars)
    empty!(opt.registry)
    empty!(opt.variable_names)
    empty!(opt.constraint_names)
    opt.objective = nothing
    opt.objective_sense = MOI.FEASIBILITY_SENSE
    opt.model_name = ""
    opt.optimized = false
    return nothing
end
"""
    Base.empty!(opt::Optimizer)

Clear model contents through `MOI.empty!`, preserving solver options/strategies.
Return `nothing`; optimizer and backend edit guards apply.
"""
Base.empty!(opt::Optimizer) = MOI.empty!(opt)

"""
    MOI.is_valid(optimizer::Optimizer, index::CI{VI, MOI.Integer})

Check if an index is valid for the optimizer.

# Arguments

  - `optimizer::Optimizer`: The optimizer instance.
  - `index::CI{VI, MOI.Integer}`: The index to be checked.

# Returns

  - `Bool`: True if the index is valid, false otherwise.
"""
function MOI.is_valid(optimizer::Optimizer, index::CI{VI, MOI.Integer})
    return haskey(optimizer.registry, index)
end

"""
    MOI.get(::Optimizer, ::MOI.SolverVersion)

Get the version of the solver, here `LocalSearchSolvers.jl`.
"""
function MOI.get(::Optimizer, ::MOI.SolverVersion)
    return _SOLVER_VERSION
end

MOI.get(opt::Optimizer, ::MOI.NumberOfVariables) = LS.length_vars(opt)
