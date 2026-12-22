# CBLS.jl

CBLS exposes constraint-based local search through MathOptInterface (MOI).
Use finite variable domains and check the result status before reading a
solution. A local search may return a feasible incumbent without a proof of
global optimality.

## Penalty migration

The 0.x API uses `Penalty` terminology and has no compatibility aliases.
Update qualified names explicitly:

| Former name | Current name |
|---|---|
| `CBLS.Error` | `CBLS.Penalty` |
| `CBLS.MOIError` | `CBLS.MOIPenalty` |
| `error` field of `Constraints.Constraint` | `penalty` field |
| `Constraints.error_f` | `Constraints.penalty_f` |
| `Constraints.concept_error` / `Constraints.ConceptError` | `Constraints.concept_penalty` / `Constraints.ConceptPenalty` |
| `Constraints.make_error` | `Constraints.make_penalty` |
| `Constraints.bind_error` | `Constraints.bind_penalty` |
| `Constraints.BoundError` | `Constraints.BoundPenalty` |
| `LocalSearchSolvers.get_error` | `LocalSearchSolvers.get_penalty` |
| `LocalSearchSolvers.CompiledCompositionError` | `LocalSearchSolvers.CompiledCompositionPenalty` |

Julia exceptions and diagnostic logging are not part of this rename.

## Minimize a finite-domain variable

Install `CBLS` and `MathOptInterface` in your application environment.
This example sets a fixed budget and disables the time limit so that
compilation cannot consume the search budget.

```@example tutorial
import CBLS
import MathOptInterface as MOI

opt = CBLS.Optimizer()
MOI.set(opt, MOI.Silent(), true)
MOI.set(opt, MOI.NumberOfThreads(), 1)
MOI.set(opt, MOI.RawOptimizerAttribute("use_progress_meter"), false)
MOI.set(opt, MOI.RawOptimizerAttribute("iteration"), 64)
MOI.set(opt, MOI.TimeLimitSec(), nothing)
x = MOI.add_variable(opt)
MOI.add_constraint(opt, x, CBLS.DiscreteSet([1, 2, 3]))
MOI.set(opt, MOI.ObjectiveSense(), MOI.MIN_SENSE)
MOI.set(opt, MOI.ObjectiveFunction{MOI.VariableIndex}(), x)
MOI.optimize!(opt)
@assert MOI.get(opt, MOI.ResultCount()) == 1
value = MOI.get(opt, MOI.VariablePrimal(), x)
@assert value in 1:3
@assert MOI.get(opt, MOI.ObjectiveValue()) == value
(; value, status=MOI.get(opt, MOI.TerminationStatus()))
```

## Edit and solve again

Tightening the domain invalidates the previous result. The next search
must return the only remaining value.

```@example tutorial
MOI.add_constraint(opt, x, MOI.GreaterThan(3))
@assert MOI.get(opt, MOI.ResultCount()) == 0
@assert MOI.get(opt, MOI.TerminationStatus()) == MOI.OPTIMIZE_NOT_CALLED
MOI.optimize!(opt)
@assert MOI.get(opt, MOI.VariablePrimal(), x) == 3
MOI.get(opt, MOI.ObjectiveValue())
```

An inconsistent intersection can be detected before search.

```@example tutorial
MOI.add_constraint(opt, x, MOI.LessThan(2))
MOI.optimize!(opt)
@assert MOI.get(opt, MOI.ResultCount()) == 0
@assert MOI.get(opt, MOI.TerminationStatus()) == MOI.INFEASIBLE
```

## Custom penalties with MOI

`CBLS.MOIPenalty` stores a callback and its vector dimension. The example
below is exact for all-different: it returns a nonnegative real number and zero
denotes satisfaction. Surrogate scores only guide search and do not certify
feasibility.

```julia
import CBLS
import MathOptInterface as MOI

opt = CBLS.Optimizer()
x = MOI.add_variables(opt, 3)
for variable in x
    MOI.add_constraint(opt, variable, CBLS.DiscreteSet(1:3))
end

duplicates = values -> length(values) - length(unique(values))
@assert duplicates([1, 2, 3]) == 0
@assert duplicates([1, 1, 3]) > 0
MOI.add_constraint(
    opt,
    MOI.VectorOfVariables(x),
    CBLS.MOIPenalty(duplicates, 3),
)
```

## Custom penalties with JuMP

Load JuMP to activate `CBLSJuMPExt`. `CBLS.Penalty` is converted to
`CBLS.MOIPenalty` by `JuMP.moi_set`.

```julia
import CBLS
import JuMP

model = JuMP.Model(CBLS.Optimizer)
JuMP.@variable(model, x[1:3])
for variable in x
    JuMP.@constraint(model, variable in CBLS.DiscreteSet(1:3))
end

JuMP.@constraint(
    model,
    x in CBLS.Penalty(values -> length(values) - length(unique(values))),
)
```

## XCSP3 vector sets

The XCSP3CPEExt adapter (XCSP3 + ConstraintProgrammingExtensions + MathOptInterface)
accepts XCSP3 sets directly through MOI and JuMP. This JuMP
example posts an `all_different` with exceptions and a bounded `sum`:

```julia
import CBLS
import XCSP3
import JuMP

const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)

model = JuMP.Model(CBLS.Optimizer)
JuMP.@variable(model, x[1:3])
for variable in x
    JuMP.@constraint(model, variable in CBLS.DiscreteSet(0:6))
end

JuMP.@constraint(model, x in XCSP3CPE.XCSP3AllDifferent(3; except=[0]))
JuMP.@constraint(
    model,
    x in XCSP3CPE.XCSP3Sum(3; condition=XCSP3CPE.XCSP3Condition(:le, 6)),
)
```

With MOI, pass `MOI.VectorOfVariables(x)` and the same set to
`MOI.add_constraint`. Function and set dimensions must match. These are XCSP3 carrier sets
constructed by the extension: CBLS does not parse XCSP3 files or convert them to another
solver. Finite domains and supported argument forms remain required.

See [Repeated solves](reuse.md) for memory ownership and shared penalty
libraries, and the [API reference](api.md) for additional modeling options.
