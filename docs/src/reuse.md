# Repeated solves

Keep one optimizer when changing an objective or narrowing a domain.
Adding a finite domain updates the editable model immediately. Subsequent
calls to `MOI.optimize!` use that stored intersection. For an empty domain
the registry distinguishes contradictory bounds from missing finite bounds.
An integer constraint by itself does not supply finite bounds.

Each call still prepares an independent search model and strategy. This
protects the editable model during specialization and isolates mutable search
state. It also incurs allocations even when nothing changes. No manual
workspace setup is needed.

Read results before changing the model. If you need a solution history,
save the primal values you need in your own storage. After an edit, check
`MOI.ResultCount()` again before querying a primal. Use separate optimizers
for concurrent searches.

## Share a penalty library with native models

`Constraints.PenaltyLibrary` is an independent collection populated before
model preparation. Pass the same instance to native and MOI models; CBLS uses
the same native selection mechanism.

```julia
import CBLS
import Constraints
import LocalSearchSolvers as LS
import MathOptInterface as MOI

library = Constraints.PenaltyLibrary()
Constraints.register_penalty!(
    library, :all_different, :duplicate_count,
    values -> length(values) - length(unique(values));
    exactness=:exact, preferred=true,
)

native = LS.model(; penalties=library)
native_vars = [LS.variable!(native) for _ in 1:3]
LS.constraint!(native, :all_different, native_vars)

opt = CBLS.Optimizer(; penalties=library)
x = MOI.add_variables(opt, 3)
MOI.add_constraint(opt, MOI.VectorOfVariables(x), MOI.AllDifferent(3))
```

Here `duplicate_count` is exact because its zero set matches the satisfying
assignments for this parameter-free `all_different` form. Without that proof,
retain the default `exactness=:surrogate` for library entries: the native
selector guards the score with the original predicate.
Satisfaction, guidance score and objective remain
separate.

Selection occurs when a supported semantic constraint is posted, before search.
An optional `penalty_policy(context, candidates)` passed to both constructors
returns a candidate `name`. Native `LS.constraint!(...; profile=:name)` selects
a profile explicitly and takes precedence over the policy. Without a matching
preference or policy, the standard native penalty remains in use. Explicit
`CBLS.Penalty` and `CBLS.MOIPenalty` callbacks are not replaced.

`MOI.empty!` retains the library and policy. Use independent libraries and
optimizers when models need different choices or concurrent searches.

`Constraints.save_penalties` and `Constraints.load_penalties` support registered
profiles and portable compositions only. Opaque Julia functions such as
`duplicate_count` above are in-memory only; workspaces, closures, compiled
caches and solver state are not saved.

## Performance checks

Run the performance project from the repository root.

```sh
julia --project=perf -e 'using Pkg; Pkg.instantiate()'
julia --project=perf --threads=1 perf/run_reuse.jl
```

The two workloads repeat a search on four and 32 finite-domain variables.
Each run checks 64 iterations, the termination status, domain membership
and consistency between the objective and its selected variable.
The measured operation includes search preparation. Fixture construction
and independent validation are excluded.
