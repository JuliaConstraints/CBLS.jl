module CBLSJuMPExt

import CBLS
import JuMP

function JuMP.moi_set(set::CBLS.CBLSVectorSet, dimension::Int)
    return CBLS._moi_set(set, dimension)
end

function JuMP.build_constraint(
        error_fn::Function, values::AbstractVector, set::CBLS.CBLSVectorSet)
    return JuMP.build_constraint(error_fn, values, JuMP.moi_set(set, length(values)))
end

function JuMP.build_constraint(
        error_fn::Function, values::AbstractVector{<:JuMP.AbstractJuMPScalar},
        sign::JuMP.Nonnegatives, set::CBLS.CBLSVectorSet)
    return JuMP.build_constraint(error_fn, values, sign, JuMP.moi_set(set, length(values)))
end

function JuMP.build_constraint(
        error_fn::Function, values::AbstractVector{<:JuMP.AbstractJuMPScalar},
        sign::JuMP.Nonpositives, set::CBLS.CBLSVectorSet)
    return JuMP.build_constraint(error_fn, values, sign, JuMP.moi_set(set, length(values)))
end

function JuMP.build_variable(
        error_fn::Function, variables::Vector{<:JuMP.AbstractVariable},
        set::CBLS.CBLSVectorSet)
    return JuMP.build_variable(error_fn, variables, JuMP.moi_set(set, length(variables)))
end

function JuMP.build_variable(::Function, info::JuMP.VariableInfo, set::CBLS.DiscreteSet)
    return JuMP.VariableConstrainedOnCreation(JuMP.ScalarVariable(info), set)
end

function CBLS.ScalarFunction(f, variables::AbstractArray{JuMP.VariableRef})
    return CBLS.ScalarFunction(f, CBLS.VOV(vec(map(JuMP.index, variables))))
end

CBLS.ScalarFunction(f, variable::JuMP.VariableRef) = CBLS.ScalarFunction(f, [variable])

JuMP.jump_function_type(::JuMP.GenericModel, F::Type{<:CBLS.ScalarFunction}) = F
JuMP.jump_function(::JuMP.GenericModel, objective::CBLS.ScalarFunction) = objective

end
