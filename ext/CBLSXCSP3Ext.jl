module CBLSXCSP3Ext

import CBLS
import XCSP3
import ConstraintProgrammingExtensions as CPE
import MathOptInterface as MOI
import LocalSearchSolvers as LS
import Constraints
import ConstraintDomains
using TestItems: @testitem

using CBLS: Optimizer, VOV, CI, constraint!, _IntegerEvaluator, _exception_parameters
import CBLS: _semantic_penalty, _add_constraint_backend!, _selected_constraint_vars,
             _prepare_constraint_domains!

# The XCSP3 carriers live in XCSP3CPEExt. Cross-extension type references
# cannot be resolved while this extension is being precompiled (the
# precompile worker restricts which extensions may load), so the carrier
# binding and the method definitions are deferred to __init__. At runtime
# CBLSXCSP3Ext declares one more trigger than XCSP3CPEExt, and Julia loads
# extensions with the fewest triggers first, so the carriers are always
# present here regardless of package load order.
function __init__()
    carriers = Base.get_extension(XCSP3, :XCSP3CPEExt)
    carriers === nothing && error(
        "CBLSXCSP3Ext requires XCSP3CPEExt: load ConstraintProgrammingExtensions and MathOptInterface together with XCSP3")
    @eval const XCSP3CPE = $carriers
    for file in ("xcsp3.jl", "xcsp3_core.jl", "penalty_selection.jl")
        @eval include(joinpath($(@__DIR__), "cbls", $file))
    end
    return nothing
end

end
