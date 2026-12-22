# Load-order contract for CBLSXCSP3Ext, exercised in fresh subprocesses so
# each order starts from a clean module graph. Temporary scripts live in a
# private directory that is removed on exit.
@testset "XCSP3 extension load orders" begin
    if isnothing(Base.find_package("XCSP3"))
        @info "XCSP3 unavailable; skipping load-order subprocess checks"
    else
        mktempdir() do dir
            julia = Base.julia_cmd()
            project = Base.active_project()
            scripts = Dict(
                "alone" => "using CBLS; @assert isnothing(Base.get_extension(CBLS, :CBLSXCSP3Ext)); println(\"alone ok\")",
                "cbls_first" => "using CBLS; using XCSP3; ext = Base.get_extension(CBLS, :CBLSXCSP3Ext); @assert ext !== nothing; @assert ext.XCSP3CPE !== nothing; println(\"cbls_first ok\")",
                "xcsp3_first" => "using XCSP3; using CBLS; ext = Base.get_extension(CBLS, :CBLSXCSP3Ext); @assert ext !== nothing; @assert ext.XCSP3CPE !== nothing; println(\"xcsp3_first ok\")",
            )
            for (name, script) in scripts
                file = joinpath(dir, name * ".jl")
                write(file, script)
                output = read(`$julia --startup-file=no --project=$project $file`, String)
                @test occursin(name * " ok", output)
            end
        end
    end
end
