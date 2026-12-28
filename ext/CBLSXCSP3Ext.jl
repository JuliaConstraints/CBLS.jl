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

# Resolve the carrier module before defining methods. During incremental
# compilation Julia can restrict automatic loading of nested extensions.
const XCSP3CPE = let ext = Base.get_extension(XCSP3, :XCSP3CPEExt)
    if isnothing(ext)
        name = "XCSP3CPEExt"
        Base.require(Base.PkgId(Base.uuid5(Base.PkgId(XCSP3).uuid, name), name))
    else
        ext
    end
end

include("cbls/xcsp3.jl")
include("cbls/xcsp3_core.jl")
include("cbls/penalty_selection.jl")

end
