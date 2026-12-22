_semantic_penalty(set) = nothing
_semantic_penalty(::MOI.AllDifferent) = (:all_different, (;))
_semantic_penalty(::CPE.AllEqual) = (:all_equal, (;))
_exception_parameters(vals) = isempty(vals) ? (;) : (; vals)
_semantic_penalty(s::MOIAllDifferent) = (:all_different, _exception_parameters(s.vals))
function _semantic_penalty(s::MOISum)
    params = (; op = s.op, val = s.val)
    return (:sum, isempty(s.pair_vars) ? params : (; params..., pair_vars = s.pair_vars))
end


"""
    _selected_constraint_vars(set, vars)

Dispatch hook for the variable selection used when posting a registry-backed
penalty. Extensions specialize it for their own set families; the default
keeps the constraint scope unchanged.
"""
_selected_constraint_vars(set, vars) = vars

function _post_constraint!(opt, f, set)
    if f isa VOV && !isnothing(opt.backend_model.penalties)
        semantic = _semantic_penalty(set)
        if !isnothing(semantic)
            id, params = semantic
            vars = _selected_constraint_vars(set, map(v -> v.value, f.variables))
            selected = LS._selected_constraint(opt.backend_model, id, vars, params)
            if !isnothing(selected)
                LS._post_selected!(opt.backend_model, selected)
                return CI{VOV, typeof(set)}(LS._max_cons(opt.backend_model))
            end
        end
    end
    return _add_constraint_backend!(opt, f, set)
end
