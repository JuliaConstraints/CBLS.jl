@testitem "XCSP3 prepared updates match complete evaluation" tags=[:xcsp3, :incremental] default_imports=false begin
    using Test
    import CBLS
    import Constraints as C
    import ConstraintProgrammingExtensions as P
    import MathOptInterface as MOI

    function prepared(set; domain = 0:4)
        opt = CBLS.Optimizer()
        vars = MOI.add_variables(opt, MOI.dimension(set))
        ci = MOI.add_constraint(opt, MOI.VectorOfVariables(vars), set)
        for v in vars
            MOI.add_constraint(opt, v, CBLS.DiscreteSet(collect(domain)))
        end
        model = CBLS._prepare_xcsp3_domains!(opt, deepcopy(opt.backend_model))
        return CBLS.LS.get_constraint(model, ci.value).f
    end

    V, condition = P.XCSP3Positions, P.XCSP3Condition
    cumulative = P.XCSP3Cumulative(3; origins = V(1:3), lengths = [2, 1, 2],
        heights = [1, 2, 1], condition = condition(:le, 2))
    overlap = P.XCSP3NoOverlap(
        3; origins = V(1:3), lengths = [2, 0, 1], zero_ignored = false)
    weighted = P.XCSP3Sum(3; coefficients = P.XCSP3Constants([2, -1, 1]),
        condition = condition(:eq, 2))
    membership = P.XCSP3Sum(3; condition = condition(:in, Set([3, 5])))
    for set in (
        weighted, membership, overlap, cumulative, P.XCSP3AllDifferent(3; except = [0]),
        CBLS.MOIAllDifferent([0], 3), CBLS.MOISum(==, [2, -1, 1], 2, 3),
        CBLS.MOICumulative(<=, [2 1 2; 1 2 1], 2, 3))
        f = prepared(set)
        @test C.supports_incremental(f)
        x = [0, 2, 4]
        state = C.initialize_invariant(f, x)
        @test C.supports_incremental(state)
        for y in Iterators.product(0:4, 0:4, 0:4)
            changes = (C.InvariantChange(1, 0, 1), C.InvariantChange(2, 2, y[2]),
                C.InvariantChange(1, 1, y[1]), C.InvariantChange(3, 4, y[3]))
            expected = f(collect(y))
            @test C.candidate_value(state, changes) == expected
            @test C.invariant_value(state) == f(x)
            @test C.commit_changes!(state, changes) == expected
            @test C.rollback_changes!(state, changes) == f(x)
        end
    end

    @test !C.supports_incremental(C.initialize_invariant(
        prepared(weighted), [0.0, 2.0, 4.0]))
    negative = prepared(cumulative; domain = -4:4)
    @test !C.supports_incremental(negative)
    @test negative([-3, -3, -3]) == 0
    @test !C.supports_incremental(prepared(overlap; domain = [0, typemax(Int)]))
    @test !C.supports_incremental(prepared(P.XCSP3NoOverlap(3;
        origins = V([2, 1, 3]), lengths = [1, 1, 1])))
    @test !C.supports_incremental(prepared(P.XCSP3Cumulative(6;
        origins = V(1:3), lengths = V(4:6), heights = [1, 1, 1], condition = condition(
            :le, 1))))
    @test !C.supports_incremental(prepared(P.XCSP3Sum(3;
        coefficients = P.XCSP3Variables(3), condition = condition(:le, 1))))
    @test !C.supports_incremental(prepared(P.XCSP3Sum(3;
        condition = condition(:eq, P.XCSP3Position(1)))))
end
