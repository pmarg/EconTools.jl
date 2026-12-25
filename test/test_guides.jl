# Every ```julia block of docs/guide/*.md runs, in order, in a fresh module per guide (blocks marked ```julia notrun need a
# project's files or a cluster and are skipped), so the guides cannot drift from the code.
@testset "guides" begin
    dir = joinpath(@__DIR__, "..", "docs", "guide")
    for f in sort(filter(endswith(".md"), readdir(dir)))
        blocks = [m[1] for m in eachmatch(r"^```julia\n(.*?)^```"ms, read(joinpath(dir, f), String))]
        isempty(blocks) && continue
        @testset "$f" begin
            mod = Module(Symbol("Guide_", replace(f, ".md" => "")))
            Core.eval(mod, :(include(x) = Base.include($mod, x)))
            for (i, b) in enumerate(blocks)
                ok = try
                    Base.include_string(mod, b, "$f block $i"); true
                catch e
                    @error "docs/guide/$f, block $i failed" exception = (e, catch_backtrace())
                    false
                end
                @test ok
            end
        end
    end
end
