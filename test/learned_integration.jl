# Run in the full registry integration environment. Training is optional for CBLS.
using Test, Constraints, ConstraintLearning, CBLS, JuMP
import LocalSearchSolvers as LS
import MathOptInterface as MOI

@testset "Shared fitted scores" begin
    slots = ((:all_index_pairs,), (:first_indices,), (:second_indices,),
        (:gather,), (:gather,), (:compare,), (:reduce_boolean_score,))
    rows(r) = vec([collect(row) for row in Iterators.product(fill(r, 3)...)])
    learned = learn_icn_composition((;), rows(1:3), allunique;
        operation_slots = slots, max_structural_candidates = 5000, stop_at_first = true)
    library = PenaltyLibrary()
    register_learned_penalty!(library, :all_different, :pairs, learned, rows(4:6);
        preferred = true)
    mktempdir() do directory
        file = joinpath(directory, "library.toml")
        save_penalties(file, library)
        lib = load_penalties(file)
        native = LS.model(; penalties = lib)
        vars = [LS.variable!(native) for _ in 1:3]
        LS.constraint!(native, :all_different, vars)
        jump = JuMP.Model()
        JuMP.@variable(jump, x[1:3])
        JuMP.@constraint(jump, x in CBLS.AllDifferent())
        opt = CBLS.Optimizer(; penalties = lib)
        MOI.copy_to(opt, JuMP.backend(jump))
        for model in (native, opt.backend_model)
            @test LS.get_constraint(model, 1).f isa LS.GuardedPenalty
            for values in rows(1:6)
                @test LS.compute_costs(model, values, nothing) == learned.candidate(values)
            end
        end
    end
end
