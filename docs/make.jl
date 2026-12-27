# Builds the documentation website (Documenter.jl). Locally, from the package folder:
#   julia --project=docs -e 'using Pkg; Pkg.instantiate()'    (once)
#   julia --project=docs docs/make.jl                         then open docs/build/index.html
# GitHub Actions builds it on every push and publishes it at https://pmarg.github.io/EconTools.jl/
#
# The guides live in docs/guide/ (test/test_guides.jl runs their examples). They are copied to docs/src/guide/ here, which git
# ignores: edit the originals. A new guide must be added to GUIDES, and a new source file to a page of docs/src/reference/; the
# build stops if a guide or the documentation of an exported function is missing from the site.
using Documenter, EconTools

const GUIDES = ["basics", "smm", "moments", "response", "fixed_point", "survey", "cells", "welfare", "paper_numbers", "checks", "jobs"]

source, target = joinpath(@__DIR__, "guide"), joinpath(@__DIR__, "src", "guide")
unlisted = setdiff(filter(endswith(".md"), readdir(source)), ["README.md"; GUIDES .* ".md"])
isempty(unlisted) || error("docs/make.jl: not listed in GUIDES: " * join(unlisted, ", "))
rm(target; recursive = true, force = true)
mkpath(target)
for name in ["README"; GUIDES]
    text = read(joinpath(source, name * ".md"), String)
    text = replace(text, "](README.md)" => "](index.md)", "```julia notrun" => "```julia", "|---" => "|:---")
    header = "```@meta\nEditURL = \"../../guide/$name.md\"\n```\n\n"
    write(joinpath(target, (name == "README" ? "index" : name) * ".md"), header * text)
end

makedocs(
    sitename = "EconTools.jl",
    modules = [EconTools],
    checkdocs = :exports,
    format = Documenter.HTML(
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://pmarg.github.io/EconTools.jl",
    ),
    pages = [
        "Home" => "index.md",
        "Guides" => ["guide/index.md"; "guide/" .* GUIDES .* ".md"],
        "Reference" => [
            "reference/numerical.md",
            "reference/data.md",
            "reference/estimation.md",
            "reference/paper.md",
            "reference/parameters.md",
            "reference/workflow.md",
            "reference/index.md",
        ],
    ],
)

deploydocs(repo = "github.com/pmarg/EconTools.jl.git", devbranch = "master")
