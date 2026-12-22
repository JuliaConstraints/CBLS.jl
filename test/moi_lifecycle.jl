@testitem "Solver version follows the loaded backend without a package environment" tags=[
    :moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import LocalSearchSolvers
    import Test: @test
    expected = pkgversion(LocalSearchSolvers)
    @test expected isa VersionNumber
    optimizer = CBLS.Optimizer()
    mktempdir() do isolated
        project = joinpath(isolated, "Project.toml")
        write(project, "[deps]\n")
        previous = Base.ACTIVE_PROJECT[]
        try
            Base.ACTIVE_PROJECT[] = project
            @test MOI.get(optimizer, MOI.SolverVersion()) == "v" * string(expected)
        finally
            Base.ACTIVE_PROJECT[] = previous
        end
    end
end

@testitem "MOI registry copy, ownership and unsupported mutations" tags=[:moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import ConstraintProgrammingExtensions as CPE
    import Test: @test, @test_throws
    opt = CBLS.Optimizer()
    x = MOI.add_variables(opt, 3)
    sets = [MOI.Integer(), MOI.Interval(1.0, 7.0), CPE.Domain(Set([1, 3, 7]))]
    for v in x, s in sets
        ci = MOI.add_constraint(opt, v, s)
        @test ci.value == v.value
        @test MOI.is_valid(opt, ci)
        @test MOI.get(opt, MOI.ConstraintFunction(), ci) == v
    end
    f = MOI.VectorOfVariables(copy(x))
    s = XCSP3CPE.XCSP3AllDifferent(3; except = [0])
    ci = MOI.add_constraint(opt, f, s)
    MOI.set(opt, MOI.Name(), "registry")
    MOI.set(opt, MOI.VariableName(), x[1], "x")
    MOI.set(opt, MOI.ConstraintName(), ci, "distinct")
    f.variables[1] = x[3]
    s.except[1] = 8
    @test MOI.get(opt, MOI.ConstraintFunction(), ci).variables == x
    @test MOI.get(opt, MOI.ConstraintSet(), ci).except == [0]
    retrieved = MOI.get(opt, MOI.ConstraintFunction(), ci)
    retrieved.variables[1] = x[3]
    @test MOI.get(opt, MOI.ConstraintFunction(), ci).variables == x
    @test !MOI.is_valid(opt, MOI.VariableIndex(0))
    @test !MOI.is_valid(opt, typeof(ci)(ci.value + 1))
    @test !MOI.is_valid(opt, MOI.ConstraintIndex{MOI.VariableIndex, MOI.ZeroOne}(1))
    @test_throws MOI.InvalidIndex MOI.add_constraint(
        opt, MOI.VariableIndex(99), MOI.Integer())
    @test_throws MOI.DeleteNotAllowed MOI.delete(opt, ci)
    @test_throws MOI.DeleteNotAllowed MOI.delete(opt, x[1])
    @test_throws MOI.SetAttributeNotAllowed MOI.set(opt, MOI.ConstraintSet(), ci, copy(s))
    @test_throws MOI.ModifyConstraintNotAllowed MOI.modify(
        opt, ci, MOI.ScalarConstantChange(0.0))
    dest = CBLS.Optimizer()
    mapping = MOI.copy_to(dest, opt)
    @test MOI.get(dest, MOI.NumberOfVariables()) == 3
    bounded = CBLS.Optimizer()
    v = MOI.add_variable(bounded)
    MOI.add_constraint(bounded, v, MOI.GreaterThan(0.0))
    @test_throws MOI.LowerBoundAlreadySet MOI.add_constraint(bounded, v, MOI.EqualTo(1.0))
    MOI.add_constraint(bounded, v, MOI.LessThan(3.0))
    @test_throws MOI.UpperBoundAlreadySet MOI.add_constraint(bounded, v, MOI.LessThan(4.0))
    @test MOI.get(dest, MOI.Name()) == "registry"
    @test MOI.get(dest, MOI.ConstraintName(), mapping[ci]) == "distinct"
    for (F, S) in MOI.get(opt, MOI.ListOfConstraintTypesPresent())
        @test MOI.get(dest, MOI.NumberOfConstraints{F, S}()) ==
              MOI.get(opt, MOI.NumberOfConstraints{F, S}())
        @test all(
            i -> MOI.is_valid(dest, i), MOI.get(dest, MOI.ListOfConstraintIndices{F, S}()))
    end
    MOI.empty!(opt)
    @test MOI.is_empty(opt)
    @test !MOI.is_valid(opt, ci)
    @test !MOI.is_valid(opt, x[1])
    @test isempty(MOI.get(opt, MOI.ListOfConstraintTypesPresent()))
    @test MOI.get(dest, MOI.NumberOfVariables()) == 3
end

@testitem "MOI finite domains, repeated solve and objective replacement" tags=[:moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import ConstraintProgrammingExtensions as CPE
    import Test: @test, @test_throws
    for reverse_order in (false, true)
        opt = CBLS.Optimizer()
        x = MOI.add_variable(opt)
        sets = [MOI.Integer(), MOI.GreaterThan(1.5), MOI.LessThan(7.0),
            CPE.Domain(Set([1.0, 3.0, 7.0, 7.5]))]
        for set in (reverse_order ? reverse(sets) : sets)
            MOI.add_constraint(opt, x, set)
        end
        @test Set(CBLS.LS.get_domain(opt.solver, 1)) == Set([3, 7])
    end
    opt = CBLS.Optimizer()
    MOI.set(opt, MOI.Silent(), true)
    MOI.set(opt, MOI.NumberOfThreads(), 1)
    MOI.set(opt, MOI.RawOptimizerAttribute("iteration"), 10)
    MOI.set(opt, MOI.TimeLimitSec(), 2.0)
    x, y = MOI.add_variables(opt, 2)
    MOI.add_constraint(opt, x, MOI.EqualTo(2.0))
    MOI.add_constraint(opt, y, MOI.EqualTo(5.0))
    @test MOI.get(opt, MOI.ResultCount()) == 0
    @test_throws MOI.ResultIndexBoundsError MOI.get(opt, MOI.VariablePrimal(), x)
    # The subset must be read from the candidate, not the solver's current state.
    custom = CBLS.ScalarFunction(v -> v[1] - 2v[2], MOI.VectorOfVariables([y, x]))
    @test CBLS._objective_value(custom, [8, 3]) == -13
    MOI.set(opt, MOI.ObjectiveSense(), MOI.MIN_SENSE)
    for objective in (
        custom, x, MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(3.0, y)], 1.0))
        MOI.set(opt, MOI.ObjectiveFunction{typeof(objective)}(), objective)
        @test CBLS.LS.length_objs(opt.backend_model) == 1
        MOI.optimize!(opt)
        @test MOI.get(opt, MOI.ResultCount()) == 1
        @test MOI.get(opt, MOI.ObjectiveValue()) == CBLS._objective_value(objective, [2, 5])
        @test MOI.get(opt, MOI.PrimalStatus(2)) == MOI.NO_SOLUTION
        @test_throws MOI.ResultIndexBoundsError MOI.get(opt, MOI.ObjectiveValue(2))
    end
    z = MOI.add_variable(opt)
    MOI.add_constraint(opt, z, MOI.EqualTo(9.0))
    MOI.set(opt, MOI.ObjectiveSense(), MOI.FEASIBILITY_SENSE)
    MOI.optimize!(opt)
    @test MOI.get(opt, MOI.VariablePrimal(), z) == 9
    @test MOI.get(opt, MOI.ObjectiveValue()) == 0
    MOI.empty!(opt)
    @test MOI.get(opt, MOI.ResultCount()) == 0
    @test MOI.get(opt, MOI.TerminationStatus()) == MOI.OPTIMIZE_NOT_CALLED
    @test MOI.get(opt, MOI.ObjectiveSense()) == MOI.FEASIBILITY_SENSE
    @test MOI.get(opt, MOI.Silent())
    x = MOI.add_variable(opt)
    MOI.add_constraint(opt, x, MOI.Integer())
    @test_throws ArgumentError MOI.optimize!(opt)
    MOI.add_constraint(opt, x, MOI.Interval(0.2, 0.8))
    MOI.optimize!(opt)
    @test MOI.get(opt, MOI.TerminationStatus()) == MOI.INFEASIBLE
    @test MOI.get(opt, MOI.ResultCount()) == 0
end

@testitem "MOI real intervals with exact bounds use continuous search" tags=[:moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import Test: @test

    for (lower, upper) in ((0, 1), (0, 1.0f0), (1 // 10, 9 // 10))
        optimizer = CBLS.Optimizer(; communication = Val(:local))
        MOI.set(optimizer, MOI.Silent(), true)
        MOI.set(optimizer, MOI.NumberOfThreads(), 1)
        MOI.set(optimizer, MOI.RawOptimizerAttribute("iteration"), 80)
        MOI.set(optimizer, MOI.TimeLimitSec(), 60.0)
        variable = MOI.add_variable(optimizer)
        MOI.add_constraint(optimizer, variable, MOI.GreaterThan(lower))
        MOI.add_constraint(optimizer, variable, MOI.LessThan(upper))
        interval = only(CBLS.LS.get_domain(optimizer.solver, variable.value))
        @test lower <= first(interval) < last(interval) <= upper
        @test first(interval) isa (lower isa Rational ? typeof(lower) : AbstractFloat)
        target = lower isa Rational ? lower : 0.375
        objective = CBLS.ScalarFunction(values -> abs(only(values) - target), variable)
        MOI.set(optimizer, MOI.ObjectiveFunction{typeof(objective)}(), objective)
        MOI.set(optimizer, MOI.ObjectiveSense(), MOI.MIN_SENSE)
        MOI.optimize!(optimizer)
        @test MOI.get(optimizer, MOI.ResultCount()) == 1
        primal = MOI.get(optimizer, MOI.VariablePrimal(), variable)
        @test lower isa Rational ? primal === target : abs(primal - target) <= 1e-6
    end

    optimizer = CBLS.Optimizer()
    variable = MOI.add_variable(optimizer)
    rational_upper = big(1) + big(1) // (big(2)^300 + 1)
    MOI.add_constraint(optimizer, variable, MOI.GreaterThan(1))
    MOI.add_constraint(optimizer, variable, MOI.LessThan(rational_upper))
    interval = only(CBLS.LS.get_domain(optimizer.solver, variable.value))
    @test first(interval) isa Rational{BigInt}
    @test first(interval) == 1 < rational_upper == last(interval)

    variable = MOI.add_variable(optimizer)
    lower = Int64(2)^55 + 1
    MOI.add_constraint(optimizer, variable, MOI.Interval(lower, lower + 1))
    interval = only(CBLS.LS.get_domain(optimizer.solver, variable.value))
    @test first(interval) isa BigFloat
    @test first(interval) == lower && last(interval) == lower + 1

    lower, upper = setprecision(BigFloat, 512) do
        one(BigFloat), one(BigFloat) + BigFloat(2)^(-300)
    end
    variable = MOI.add_variable(optimizer)
    MOI.add_constraint(optimizer, variable, MOI.Interval(lower, upper))
    interval = only(CBLS.LS.get_domain(optimizer.solver, variable.value))
    @test precision(last(interval)) == 512
    @test first(interval) == lower < upper == last(interval)

    lower, target, upper = setprecision(BigFloat, 512) do
        step = BigFloat(2)^(-400)
        return (1 + step, 1 + 3step / 2, 1 + 2step)
    end
    setprecision(BigFloat, 128) do
        optimizer = CBLS.Optimizer(; communication = Val(:local))
        MOI.set(optimizer, MOI.Silent(), true)
        MOI.set(optimizer, MOI.NumberOfThreads(), 1)
        MOI.set(optimizer, MOI.RawOptimizerAttribute("iteration"), 8)
        MOI.set(optimizer, MOI.TimeLimitSec(), 60.0)
        variable = MOI.add_variable(optimizer)
        MOI.add_constraint(optimizer, variable, MOI.Interval(lower, upper))
        objective = CBLS.ScalarFunction(
            values -> abs(only(values) - target) / (upper - lower), variable)
        MOI.set(optimizer, MOI.ObjectiveFunction{typeof(objective)}(), objective)
        MOI.set(optimizer, MOI.ObjectiveSense(), MOI.MIN_SENSE)
        MOI.optimize!(optimizer)
        @test MOI.get(optimizer, MOI.ResultCount()) == 1
        @test MOI.get(optimizer, MOI.ObjectiveValue()) == 0
        primal = MOI.get(optimizer, MOI.VariablePrimal(), variable)
        @test primal == target && precision(primal) == 512
        @test precision(BigFloat) == 128

        fixed = CBLS.Optimizer(; communication = Val(:local), epsilon = 0)
        MOI.set(fixed, MOI.Silent(), true)
        MOI.set(fixed, MOI.NumberOfThreads(), 1)
        MOI.set(fixed, MOI.RawOptimizerAttribute("iteration"), 8)
        x = MOI.add_variable(fixed)
        MOI.add_constraint(fixed, x, MOI.EqualTo(target))
        affine_constraints = map((Int, Float64)) do T
            affine = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(one(T), x)], zero(T))
            @test CBLS._polynomial_value(affine, Real[target]) == target
            MOI.add_constraint(fixed, affine, MOI.EqualTo(target))
        end
        quadratic = MOI.ScalarQuadraticFunction([MOI.ScalarQuadraticTerm(2.0, x, x)],
            MOI.ScalarAffineTerm{Float64}[], 0.0)
        expected = setprecision(BigFloat, 512) do
            target^2
        end
        @test CBLS._polynomial_value(quadratic, [target]) == expected
        MOI.set(fixed, MOI.ObjectiveFunction{typeof(quadratic)}(), quadratic)
        MOI.set(fixed, MOI.ObjectiveSense(), MOI.MIN_SENSE)
        MOI.optimize!(fixed)
        @test MOI.get(fixed, MOI.PrimalStatus()) == MOI.FEASIBLE_POINT
        @test MOI.get(fixed, MOI.ObjectiveValue()) == Float64(expected)
        @test all(index -> MOI.get(fixed, MOI.ConstraintPrimal(), index) == target,
            affine_constraints)
        @test precision(BigFloat) == 128
    end
end

@testitem "Legacy backend objective survives MOI wrapping" tags=[:moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import Test: @test
    backend = CBLS.LS.model()
    CBLS.LS.variable!(backend, [3])
    CBLS.LS.objective!(backend, x -> 2x[1])
    opt = CBLS.Optimizer(backend)
    MOI.set(opt, MOI.Silent(), true)
    MOI.set(opt, MOI.NumberOfThreads(), 1)
    MOI.set(opt, MOI.RawOptimizerAttribute("iteration"), 2)
    MOI.optimize!(opt)
    @test MOI.get(opt, MOI.ObjectiveValue()) == 6
    @test MOI.get(opt, MOI.ObjectiveSense()) == MOI.MIN_SENSE
end

@testitem "MOI scalar bound penalties preserve feasibility across numeric types" tags=[
    :moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import Test: @test

    penalty = CBLS._polynomial_penalty
    @test penalty(UInt(1), MOI.Interval(UInt(0), UInt(2))) == 0.0
    @test penalty(UInt(0), MOI.Interval(UInt(1), UInt(2))) == 1.0
    @test penalty(typemax(Int), MOI.LessThan(typemin(Int))) ==
          Float64(big(typemax(Int)) - typemin(Int))
    @test penalty(typemin(Int), MOI.EqualTo(typemax(Int))) ==
          Float64(big(typemax(Int)) - typemin(Int))
    @test penalty(1 // 3, MOI.GreaterThan(UInt(1))) == Float64(2 // 3)
    @test penalty(BigFloat("1e-1000"), MOI.EqualTo(0.0)) > 0.0
    @test isinf(penalty(NaN, MOI.LessThan(1.0)))

    optimizer = CBLS.Optimizer(; communication = Val(:local))
    MOI.set(optimizer, MOI.Silent(), true)
    MOI.set(optimizer, MOI.NumberOfThreads(), 1)
    MOI.set(optimizer, MOI.RawOptimizerAttribute("iteration"), 80)
    MOI.set(optimizer, MOI.TimeLimitSec(), 60.0)
    x = MOI.add_variable(optimizer)
    MOI.add_constraint(optimizer, x, MOI.EqualTo(UInt(1)))
    affine = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(UInt(1), x)], UInt(0))
    MOI.add_constraint(optimizer, affine, MOI.Interval(UInt(0), UInt(2)))
    MOI.optimize!(optimizer)
    @test MOI.get(optimizer, MOI.PrimalStatus()) == MOI.FEASIBLE_POINT
    @test MOI.get(optimizer, MOI.VariablePrimal(), x) == 1

    MOI.empty!(optimizer)
    x = MOI.add_variable(optimizer)
    MOI.add_constraint(optimizer, x, MOI.Interval(0.0f0, 1.0f0))
    square = MOI.ScalarQuadraticFunction([MOI.ScalarQuadraticTerm(2.0, x, x)],
        MOI.ScalarAffineTerm{Float64}[], 0.0)
    MOI.add_constraint(optimizer, square, MOI.LessThan(0.25))
    MOI.set(optimizer, MOI.ObjectiveFunction{MOI.VariableIndex}(), x)
    MOI.set(optimizer, MOI.ObjectiveSense(), MOI.MAX_SENSE)
    MOI.optimize!(optimizer)
    @test MOI.get(optimizer, MOI.PrimalStatus()) == MOI.FEASIBLE_POINT
    @test MOI.get(optimizer, MOI.VariablePrimal(), x) == 0.5f0
end

@testitem "Floating polynomial feasibility uses typed and configurable epsilon" tags=[
    :moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import Test: @test, @test_throws

    penalty = CBLS._polynomial_penalty
    for T in (Float16, Float32, Float64)
        value = one(T)
        tolerance = eps(value)
        @test iszero(penalty(value + tolerance, MOI.EqualTo(value)))
        @test penalty(value + 2tolerance, MOI.EqualTo(value)) > 0
        @test penalty(value + tolerance, MOI.EqualTo(value), 0) > 0
        @test iszero(penalty(value + 2tolerance, MOI.EqualTo(value), 2tolerance))
    end
    hi = BigFloat(1; precision = 256)
    step = nextfloat(hi)
    two_steps = nextfloat(step)
    setprecision(BigFloat, 64) do
        @test iszero(penalty(step, MOI.EqualTo(hi)))
        @test penalty(two_steps, MOI.EqualTo(hi)) > 0
        @test penalty(step, MOI.EqualTo(hi), 0) > 0
    end
    exact = Int64(2)^55
    @test penalty(exact + 1, MOI.EqualTo(Float64(exact)), 0.5) == 1
    small = 2.0^-54
    @test penalty(1.0, MOI.EqualTo(-small), 1.0) > 0
    @test penalty(1.0, MOI.EqualTo(-small), 1 + big(1) // big(2)^55) > 0
    @test iszero(penalty(1.0, MOI.EqualTo(-small), 1 + big(1) // big(2)^54))
    @test iszero(penalty(floatmax(Float64), MOI.EqualTo(-floatmax(Float64)), big(2)^1025))
    @test penalty(2, MOI.EqualTo(1), 2) == 1
    @test_throws ArgumentError CBLS.Optimizer(; epsilon = -1)
    @test_throws ArgumentError CBLS.Optimizer(; epsilon = Inf)
    @test_throws ArgumentError CBLS.Optimizer(; epsilon = true)

    for (epsilon, target, expected) in (
        (nothing, nextfloat(1.0), MOI.FEASIBLE_POINT),
        (0, nextfloat(1.0), MOI.NO_SOLUTION),
        (1.0, -small, MOI.NO_SOLUTION)
    )
        optimizer = CBLS.Optimizer(; communication = Val(:local), epsilon)
        MOI.set(optimizer, MOI.Silent(), true)
        MOI.set(optimizer, MOI.RawOptimizerAttribute("iteration"), 8)
        MOI.set(optimizer, MOI.TimeLimitSec(), 20.0)
        x = MOI.add_variable(optimizer)
        MOI.add_constraint(optimizer, x, MOI.EqualTo(1.0))
        affine = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(1.0, x)], 0.0)
        MOI.add_constraint(optimizer, affine, MOI.EqualTo(target))
        MOI.optimize!(optimizer)
        @test MOI.get(optimizer, MOI.PrimalStatus()) == expected
    end
end

@testitem "MOI integer polynomials retain exact values before scoring" tags=[:moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    import Test: @test

    x, y = MOI.VariableIndex(1), MOI.VariableIndex(2)
    maximum = typemax(Int)
    affine = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(maximum, x)], 0)
    @test CBLS._objective_value(affine, [2]) == 2big(maximum)
    @test CBLS._objective_value(affine, Union{Int, Float64}[2, 0.5]) == 2big(maximum)
    @test CBLS._objective_value(affine, [0.5]) == maximum * 0.5
    @test CBLS._objective_value(affine, [UInt(2)]) == 2big(maximum)
    mixed = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(-3, x)], 0)
    @test CBLS._objective_value(mixed, [UInt(2)]) == -6
    quadratic = MOI.ScalarQuadraticFunction(
        [MOI.ScalarQuadraticTerm(3, x, x), MOI.ScalarQuadraticTerm(2, x, y)],
        [MOI.ScalarAffineTerm(-1, y)], 2)
    @test CBLS._objective_value(quadratic, [1, 2]) === 11 // 2
    large_quadratic = MOI.ScalarQuadraticFunction([MOI.ScalarQuadraticTerm(maximum, x, x)],
        MOI.ScalarAffineTerm{Int}[], 0)
    @test CBLS._objective_value(large_quadratic, [3]) == (9big(maximum)) // 2

    optimizer = CBLS.Optimizer(; communication = Val(:local))
    MOI.set(optimizer, MOI.Silent(), true)
    MOI.set(optimizer, MOI.NumberOfThreads(), 1)
    MOI.set(optimizer, MOI.TimeLimitSec(), 60.0)
    @test MOI.add_variable(optimizer) == x
    MOI.add_constraint(optimizer, x, MOI.EqualTo(2))
    MOI.add_constraint(optimizer, affine, MOI.EqualTo(2big(maximum)))
    MOI.optimize!(optimizer)
    @test MOI.get(optimizer, MOI.PrimalStatus()) == MOI.FEASIBLE_POINT
    @test MOI.get(optimizer, MOI.VariablePrimal(), x) == 2
end

@testitem "Official MOI attribute and model interface tests" tags=[:moi, :core] default_imports=false begin
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    # No stochastic optimization or unsupported deletion/modification is hidden
    # behind an unconstrained all-tests invocation. These are MOI's own tests.
    selected = ["test_model_default_", "test_model_VariableName",
        "test_model_VariableIndex_ConstraintName", "test_model_ScalarAffineFunction_ConstraintName",
        "test_model_Name", "test_model_empty",
        "test_model_copy_to_Unsupported",
        "test_model_LowerBoundAlreadySet", "test_model_UpperBoundAlreadySet",
        "test_attribute_NumberThreads", "test_attribute_Silent", "test_attribute_SolverName",
        "test_attribute_SolverVersion", "test_attribute_TimeLimitSec", "test_attribute_after_empty",
        "test_attribute_unsupported_constraint"]
    MOI.Test.runtests(
        CBLS.Optimizer(), MOI.Test.Config(exclude = Any[MOI.delete, MOI.optimize!]);
        include = selected, exclude = ["test_model_Name_VariableName_ConstraintName"], verbose = true)
    # MOI's supports_constraint_*_EqualTo fixtures assume UInt8 is unsupported.
    # CBLS deliberately accepts Real-valued bounds; test that broader contract.
    opt = CBLS.Optimizer()
    x = MOI.add_variable(opt)
    ci = MOI.add_constraint(opt, x, MOI.EqualTo(UInt8(3)))
    @assert MOI.is_valid(opt, ci)
end

@testitem "Repeated solves and domain narrowing invalidate stale incumbents" tags=[
    :moi, :core] default_imports=false begin
    using Test
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI
    options = CBLS.LS.Options(; progress_mode = :none, use_progress_meter = false,
        log_to_file = false, iteration = 16, time_limit = Inf, process_threads_map = Dict(1 => 1))
    opt = CBLS.Optimizer(; options)
    MOI.set(opt, MOI.Silent(), true)
    x = MOI.add_variable(opt)
    original = [1, 2, 3]
    MOI.add_constraint(opt, x, CBLS.DiscreteSet(original))
    empty!(original)
    MOI.set(opt, MOI.ObjectiveSense(), MOI.MIN_SENSE)
    MOI.set(opt, MOI.ObjectiveFunction{MOI.VariableIndex}(), x)
    for _ in 1:2
        MOI.optimize!(opt)
        @test CBLS.LS.iterations(opt.solver) == 16
        @test MOI.get(opt, MOI.ResultCount()) == 1
        value = MOI.get(opt, MOI.VariablePrimal(), x)
        @test value in 1:3
        @test MOI.get(opt, MOI.ObjectiveValue()) == value
    end
    MOI.add_constraint(opt, x, MOI.GreaterThan(3))
    @test MOI.get(opt, MOI.TerminationStatus()) == MOI.OPTIMIZE_NOT_CALLED
    @test MOI.get(opt, MOI.ResultCount()) == 0
    @test_throws MOI.ResultIndexBoundsError MOI.get(opt, MOI.VariablePrimal(), x)
    MOI.optimize!(opt)
    @test MOI.get(opt, MOI.VariablePrimal(), x) == 3
    MOI.add_constraint(opt, x, MOI.LessThan(2))
    @test MOI.get(opt, MOI.ResultCount()) == 0
    MOI.optimize!(opt)
    @test MOI.get(opt, MOI.TerminationStatus()) == MOI.INFEASIBLE
    @test MOI.get(opt, MOI.ResultCount()) == 0
end

@testitem "Known AllDifferent witnesses survive repeated optimize calls" tags=[:usual, :moi] default_imports=false begin
    using CBLS, JuMP, Test
    include(joinpath(pkgdir(CBLS), "test", "check_integer_result.jl"))
    for expected in ([1, 2, 3], [1, 1, 2])
        model = Model(CBLS.Optimizer)
        set_silent(model)
        set_attribute(model, "iteration", 4)
        set_attribute(model, "time_limit", Inf)
        set_attribute(model, "use_progress_meter", false)
        @variable(model, expected[i]<=x[i = 1:3]<=expected[i], Int)
        @constraint(model, x in CBLS.AllDifferent())
        for _ in 1:2
            optimize!(model)
            check_integer_result(model)
            @test has_values(model) == allunique(expected)
            if has_values(model)
                @test value.(x) == expected
            else
                @test termination_status(model) == JuMP.MOI.ITERATION_LIMIT
            end
        end
    end
end

@testitem "Search copies preserve aliases only within one solve" tags=[:moi, :core] default_imports=false begin
    using Test
    import CBLS
    import XCSP3
    const XCSP3CPE = Base.get_extension(XCSP3, :XCSP3CPEExt)
    const CBLSXCSP3 = Base.get_extension(CBLS, :CBLSXCSP3Ext)
    import MathOptInterface as MOI

    mutable struct FailingCopy end
    Base.deepcopy_internal(::FailingCopy, ::IdDict) = error("deliberate copy failure")
    opt = CBLS.Optimizer()
    memo = opt.copy_memo
    @test memo !== CBLS.Optimizer().copy_memo
    values = [1, 2, 3]
    graph = Any[values, values]
    push!(graph, graph)
    first_copy = CBLS._search_copy(graph, memo)
    @test first_copy[1] === first_copy[2]
    @test first_copy[3] === first_copy
    @test first_copy[1] !== values
    @test isempty(memo)
    @test_throws ErrorException CBLS._search_copy(Any[graph, FailingCopy()], memo)
    @test isempty(memo)
    push!(values, 4)
    for _ in 1:64
        next_copy = CBLS._search_copy(graph, memo)
        @test isempty(memo)
        @test next_copy[1] == values
        @test next_copy[1] !== values
        @test next_copy[1] === next_copy[2]
        @test next_copy[3] === next_copy
    end
    @test first_copy[1] == [1, 2, 3]
    MOI.empty!(opt)
    @test isempty(opt.copy_memo)
end
