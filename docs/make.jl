using CBLS
using Documenter

DocMeta.setdocmeta!(CBLS, :DocTestSetup, :(using CBLS); recursive = true)

makedocs(;
    modules = [CBLS],
    authors = "Jean-Francois Baffier",
    remotes = nothing,
    sitename = "CBLS.jl",
    format = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://JuliaConstraints.github.io/CBLS.jl",
        repolink = nothing, edit_link = nothing,
        assets = String[]
    ),
    pages = [
        "Getting started" => "index.md",
        "Repeated solves" => "reuse.md",
        "API reference" => "api.md",
        "Functions" => "functions.md"
    ]
)

if get(ENV, "GITHUB_ACTIONS", "false") == "true"
    deploydocs(;
        repo = "github.com/JuliaConstraints/CBLS.jl",
        devbranch = "main"
    )
end
