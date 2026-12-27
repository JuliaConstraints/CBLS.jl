```@meta
CurrentModule = CBLS
```

# API reference

## Penalty carriers and selection

| API | Role |
|---|---|
| `CBLS.Penalty(f)` | JuMP vector set for an explicit penalty callback. |
| `CBLS.MOIPenalty(f, dimension=0)` | MOI vector set carrying the callback and its dimension. |
| `CBLS.Optimizer(; penalties=nothing, penalty_policy=nothing, kwargs...)` | Create an optimizer with an optional shared library and selection policy. |
| `Constraints.PenaltyLibrary()` | Create an independent library populated with `Constraints.register_penalty!`. |

Exact callbacks receive candidate values and return a nonnegative real number;
zero denotes satisfaction. Surrogate scores guide search but do not certify
feasibility; the caller must validate the callback zero set. An explicit
`CBLS.Penalty` or `CBLS.MOIPenalty` callback is not replaced by library
selection. See [Repeated solves](reuse.md) for native and MOI sharing,
exactness, policies and persistence limits.

```@index
```

```@autodocs
Modules = [CBLS]
Order = [:type, :constant, :module]
```
