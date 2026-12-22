# CBLS

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://JuliaConstraints.github.io/CBLS.jl/stable)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://JuliaConstraints.github.io/CBLS.jl/dev)
[![Build Status](https://github.com/JuliaConstraints/CBLS.jl/workflows/CI/badge.svg)](https://github.com/JuliaConstraints/CBLS.jl/actions)
[![codecov](https://codecov.io/gh/JuliaConstraints/CBLS.jl/branch/main/graph/badge.svg?token=oX7V7dpG3G)](https://codecov.io/gh/JuliaConstraints/CBLS.jl)
[![Code Style: Blue](https://img.shields.io/badge/code%20style-blue-4495d1.svg)](https://github.com/invenia/BlueStyle)
[![ColPrac: Contributor's Guide on Collaborative Practices for Community Packages](https://img.shields.io/badge/ColPrac-Contributor's%20Guide-blueviolet)](https://github.com/SciML/ColPrac)

## MOI, JuMP and native models

`CBLS.Optimizer()` implements MathOptInterface (MOI). Exact custom penalties
return a nonnegative real number; zero denotes satisfaction. Surrogate scores
only guide search. Use `CBLS.MOIPenalty(f, dimension)` with MOI, or load JuMP
and use `JuMP.Model(CBLS.Optimizer)` with `CBLS.Penalty(f)` in
`JuMP.@constraint`.

The CBLS set constructors work in `JuMP.@constraint`, and `ScalarFunction`
accepts JuMP variable references. Dimension-independent constraint types share
the supertype `CBLS.CBLSVectorSet` and convert to the corresponding MOI sets.

Pass the same `Constraints.PenaltyLibrary` to `LocalSearchSolvers.model` and
`CBLS.Optimizer` with `penalties=library` to share penalty selection. XCSP3 carrier sets (XCSP3CPEExt)
can also be posted directly through MOI or JuMP.

See the [documentation](https://JuliaConstraints.github.io/CBLS.jl/dev/) for the
Penalty migration, examples, shared libraries and repeated solves.
