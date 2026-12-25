@testset "BatchFixedPoint" begin
    function solve(T, x0; kw...)
        st = BatchFixedPoint(x0; kw...)
        for _ in 1:100
            converged(st) && break
            X = ask(st)
            tell!(st, X, reduce(vcat, (T(X[k, :])' for k in 1:size(X, 1))))
        end
        st
    end
    # linear map with known slope: one step with the right slope
    s = 0.25; xstar = [30.0, 29.0, 28.0]
    T(x) = xstar .* (1 - s) .+ s .* x
    st = solve(T, [27.0, 27.0, 27.0]; slope = s, tol = 1e-8)
    @test converged(st) && st.iter <= 2 && best(st)[1] ≈ xstar
    # wrong prior slope: the Jacobian is learnt from the points
    st2 = solve(T, [27.0, 27.0, 27.0]; slope = 0.0, tol = 1e-8)
    @test converged(st2) && isapprox(best(st2)[1], xstar; atol = 1e-7)
    # nonlinear map with cross effects; batch probes
    T2(x) = [0.5 + 0.3 * x[2]^2, 0.2 * x[1] + 0.1 * sin(x[2]) + 0.4]
    st3 = solve(T2, [0.0, 0.0]; slope = 0.0, batch = 3, tol = 1e-10)
    x, gap = best(st3)
    @test converged(st3) && gap < 1e-10 && T2(x) ≈ x
    # resumable
    p = tempname()
    st4 = BatchFixedPoint([1.0]; slope = 0.5)
    tell!(st4, ask(st4), [1.4;;])
    save_state(p, st4)
    st5 = load_state(p)
    @test st5 isa BatchFixedPoint && ask(st5) == ask(st4)
    @test_throws ArgumentError BatchFixedPoint([1.0, 2.0]; slope = ones(3, 3))
end
