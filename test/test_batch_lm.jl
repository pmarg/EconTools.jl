@testset "BatchLM" begin
    # drive the solver on a residual function, as a cluster loop would
    function run_lm(r, x0, h; kw...)
        st = BatchLM(x0, h; kw...)
        for _ in 1:200
            converged(st) && break
            X = ask(st)
            R = reduce(vcat, (r(X[k, :])' for k in 1:size(X, 1)))
            tell!(st, X, R)
        end
        return st
    end

    @testset "Rosenbrock" begin
        r(x) = [10 * (x[2] - x[1]^2), 1 - x[1]]
        st = run_lm(r, [-1.2, 1.0], [0.1, 0.1]; batch = 6, Δmin = 1e-3)
        x, f, _ = best(st)
        @test f < 1e-6
        @test isapprox(x, [1.0, 1.0]; atol = 1e-3)
    end

    @testset "exponential fit with bounds" begin
        t = collect(0:0.5:5); y = 2.0 .* exp.(-0.7 .* t)
        r(x) = x[1] .* exp.(-x[2] .* t) .- y
        st = run_lm(r, [1.0, 0.2], [0.05, 0.05]; lb = [0.0, 0.0], ub = [5.0, 0.65], batch = 8, Δmin = 1e-3)
        x, _, _ = best(st)
        @test x[2] <= 0.65 + 1e-12                                # the bound binds (true rate 0.7)
        st2 = run_lm(r, [1.0, 0.2], [0.05, 0.05]; batch = 8, Δmin = 1e-3)
        @test isapprox(best(st2)[1], [2.0, 0.7]; atol = 1e-3)
    end

    @testset "NaN rows skipped, save and resume" begin
        r(x) = [x[1] - 3, 2 * (x[2] + 1)]
        st = BatchLM([0.0, 0.0], [0.5, 0.5]; batch = 4)
        X = ask(st); R = reduce(vcat, (r(X[k, :])' for k in 1:size(X, 1)))
        R[end, :] .= NaN
        tell!(st, X, R)
        @test size(st.Z, 1) == size(X, 1) - 1
        path = tempname()
        save_state(path, st)
        st2 = load_state(path)
        for _ in 1:50
            converged(st2) && break
            X = ask(st2); tell!(st2, X, reduce(vcat, (r(X[k, :])' for k in 1:size(X, 1))))
        end
        @test isapprox(best(st2)[1], [3.0, -1.0]; atol = 1e-6)
        @test isapprox(jacobian(st2), [1.0 0.0; 0.0 2.0]; atol = 1e-6)
    end

    @testset "inference" begin
        # linear model: the sandwich with Σ = σ²I is OLS's σ²(X'X)⁻¹, and the sensitivity is −(X'X)⁻¹X'
        X = [ones(5) collect(1.0:5.0)]
        @test isapprox(ls_covariance(X, 2.0 * I(5)), 2.0 .* inv(X' * X))
        @test isapprox(ls_covariance(X, 2.0 * I(5); S = 4), 2.5 .* inv(X' * X))
        @test isapprox(ls_sensitivity(X), -(inv(X' * X) * X'))
    end

    @testset "AGS sensitivity" begin
        G = [1.0 0.5; 0.2 2.0; 1.0 1.0]; w = [4.0, 1.0, 0.25]
        Λ = ags_sensitivity(G, Diagonal(w))
        @test isapprox(Λ, -(inv(G' * Diagonal(w) * G) * G' * Diagonal(w)))
        @test isapprox(Λ, ls_sensitivity(sqrt.(w) .* G) * Diagonal(sqrt.(w)))   # the weighted-residual form
        @test isapprox(Λ * G, -I(2))                                             # moving the moments along G moves the estimate one-for-one
        @test isapprox(ags_sensitivity(G[1:2, :], I(2)), -inv(G[1:2, :]))       # just identified: −G⁻¹
        # standardised: a perturbation of one standard error in every moment the estimate leans on
        Σ = Diagonal([0.1, 0.2, 0.3]); Λs = ags_sensitivity(G, Diagonal(w); Σ = Σ)
        V = Λ * Σ * Λ'
        @test isapprox(Λs[1, 2], Λ[1, 2] * sqrt(0.2) / sqrt(V[1, 1]))
        # from the solver: residuals √w (G x − d), so its Jacobian divided by √w is G
        d = [1.0, 2.0, 0.5]
        r(x) = sqrt.(w) .* (G * x .- d)
        st = BatchLM([0.0, 0.0], [0.5, 0.5]; batch = 4)
        for _ in 1:50
            converged(st) && break
            X = ask(st); tell!(st, X, reduce(vcat, (r(X[k, :])' for k in 1:size(X, 1))))
        end
        @test isapprox(ags_sensitivity(st, w), Λ; atol = 1e-6)
    end
end
