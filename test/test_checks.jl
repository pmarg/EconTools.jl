@testset "Welfare, checks and macros" begin
    # log utility: a 1% rise in consumption in every period
    β = 0.96; T = 40; c = fill(2.0, T); D = sum(β^(t - 1) for t in 1:T)
    V(c) = sum(β^(t - 1) * log(c[t]) for t in 1:T)
    @test cev_crra(V(c), V(1.01 .* c), D) ≈ 0.01
    σ = 2.0; u(x) = x^(1 - σ) / (1 - σ); Vs(c) = sum(β^(t - 1) * u(c[t]) for t in 1:T)
    C = Vs(c)
    @test cev_crra(Vs(c), Vs(1.05 .* c), C; σ = σ) ≈ 0.05
    @test cev_crra([V(c)], [V(1.02 .* c)], [D]) ≈ [0.02]
    @test isapprox(cev(λ -> Vs((1 + λ) .* c), Vs(0.97 .* c)), -0.03; atol = 1e-8)
    @test isinf(cev_crra(0.0, 100.0, -1.0; σ = 2.0))
    # golden check
    p = tempname()
    out = Dict("a" => [1.0, 2.0], "b" => 3)
    @test golden_check(out, p; save = true)[1]
    @test golden_check(out, p)[1]
    pass, rep = golden_check(Dict("a" => [1.0, 2.0 + eps(2.0)], "b" => 3, "c" => [1]), p)
    @test !pass && rep.name == ["a", "b", "c"] && rep.status == ["DIFFERENT", "same", "new"]
    @test golden_digest(1) == golden_digest([1.0])
    # maximiser check: a two-peaked function, a local maximum is flagged
    f(x) = exp(-(x[1] - 0.2)^2 / 0.01) + 2exp(-(x[1] - 0.8)^2 / 0.01)
    r1 = check_maximizer(f, [0.2], [0.0], [1.0])
    @test !r1.ok && r1.global_gain > 0 && r1.local_gain <= 0 && abs(r1.best_x[1] - 0.8) < 0.05
    r2 = check_maximizer(f, [0.8], [0.0], [1.0])
    @test r2.ok
    @test check_maximizer(f, [0.75], [0.0], [1.0]).local_gain > 0
    # macros
    a = tempname(); b = tempname()
    write_latex_macros(a, ["\\x" => "0.50", "\\y" => latex_number(-0.2), "\\z" => "63\\%", "\\gone" => "1"])
    write_latex_macros(b, ["\\x" => "0.52", "\\y" => "0.10", "\\z" => "80\\%", "\\new" => "2"])
    @test read_latex_macros(a)["\\y"] == "\$-0.20\$"
    d = diff_macros(a, b)
    fl = Dict(r.name => r.flag for r in eachrow(d))
    @test fl["\\x"] == "changed"                                   # 4% < 10%: changed, not large
    @test fl["\\y"] == "sign" && fl["\\z"] == "large" && fl["\\gone"] == "removed" && fl["\\new"] == "added"
    @test d.flag[1] == "sign"
end
