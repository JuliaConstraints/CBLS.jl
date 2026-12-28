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
                "xcsp3_first" => "using XCSP3; using CBLS; ext = Base.get_extension(CBLS, :CBLSXCSP3Ext); @assert ext !== nothing; @assert ext.XCSP3CPE !== nothing; println(\"xcsp3_first ok\")"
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

@testset "A downstream package can cache the XCSP3 extension" begin
    mktempdir() do dir
        # A top-level import alone does not exercise incremental compilation
        # while another package is being compiled.
        write(joinpath(dir, "CBLSCacheConsumer.jl"), """
        module CBLSCacheConsumer
        import XCSP3, CBLS, JuMP
        const ext = Base.get_extension(CBLS, :CBLSXCSP3Ext)
        const carriers = Base.get_extension(XCSP3, :XCSP3CPEExt)
        @assert ext.XCSP3CPE === carriers
        end
        """)
        code = """
        pushfirst!(LOAD_PATH, $(repr(dir)))
        import CBLSCacheConsumer as consumer
        ext = consumer.ext
        @assert ext === Base.get_extension(consumer.CBLS, :CBLSXCSP3Ext)
        set = consumer.carriers.XCSP3AllDifferent(2)
        optimizer = ext.Optimizer(; communication = Val(:local))
        @assert ext.MOI.supports_constraint(optimizer, ext.VOV, typeof(set))
        """
        julia = Base.julia_cmd()
        project = Base.active_project()
        for mode in ("yes", "strict")
            @test success(`$julia --startup-file=no --project=$project --compiled-modules=$mode -e $code`)
        end
    end
end
