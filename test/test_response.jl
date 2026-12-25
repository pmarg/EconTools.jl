@testset "ParameterCoordinates and response surfaces" begin
    c = ParameterCoordinates(["a", "k", "s"], [0.5, 1.2, 0.3], [0.1, 0.1, 0.2]; transform = [:log, :identity, :logit],
                    lb = [0, 0, 0], ub = [Inf, Inf, 1])
    x = [0.6, 1.0, 0.45]
    @test from_coords(c, to_coords(c, x)) ≈ x
    @test isapprox(to_coords(c, c.x0), zeros(3); atol = 1e-12)
    @test to_coords(c, [0.5 * exp(0.1), 1.3, 0.3]) ≈ [1, 1, 0]
    zl, zu = z_bounds(c)
    @test zl ≈ [-Inf, -12, -Inf] && all(isinf, zu)
    @test_throws ArgumentError ParameterCoordinates(["a"], [0.0], [0.1]; transform = :log)
    Z, lab = axis_design(c)
    @test size(Z) == (7, 3) && lab[1] == "centre" && lab[2] == "a+1"
    # at a lower bound the down step becomes a second step up
    Z2, lab2 = axis_design(2; zl = [-0.5, -Inf])
    @test Z2[3, 1] == 2.0 && lab2[3] == "z1+2"
    L = latin_hypercube(3, 10)
    @test size(L) == (10, 3) && all(abs.(L) .<= 1)
    @test all(sort(floor.(Int, (L[:, 1] .+ 1) ./ 2 .* 10)) .== 0:9)          # one point per slice
    # quadratic residuals: fd_jacobian is exact at ±1 and at +1, +2
    A = [1.0 2.0; -1.0 0.5; 0.3 0.0]; Hq = [0.5 -1.0; 0.0 2.0; 1.0 1.0]; r0 = [0.2, -0.1, 0.4]
    rf(z) = r0 .+ A * z .+ 0.5 .* (Hq * (z .^ 2))
    for zlow in (-Inf, -0.5)
        Zd, _ = axis_design(2; zl = [zlow, -Inf])
        R = reduce(vcat, (rf(Zd[k, :])' for k in 1:size(Zd, 1)))
        J, H = fd_jacobian(Zd, R)
        @test J ≈ A && H ≈ Hq
    end
    # the local quadratic recovers the model on the axes plus joint moves, and predicts new points
    Zf = vcat(axis_design(2)[1], latin_hypercube(2, 6))
    R = reduce(vcat, (rf(Zf[k, :])' for k in 1:size(Zf, 1)))
    q = fit_local_quadratic(Zf, R)
    @test q.J ≈ A && q.H ≈ Hq && q.r0 ≈ r0 && maximum(q.rmse) < 1e-10
    @test predict_local(q, [0.3, -0.7]) ≈ rf([0.3, -0.7])
    ql = fit_local_quadratic(Zf, R; curvature = false)
    @test all(ql.H .== 0)
    # minimise a linear least-squares surface: the minimiser of ‖r0 + A z‖ inside a box
    q2 = LocalQuadratic(r0, A, zeros(3, 2), zeros(3))
    zs = -(A \ r0)
    z, f = minimize_local(q2; box = 5)
    @test isapprox(z, zs; atol = 1e-6)
    zb, _ = minimize_local(q2; box = 0.01)
    @test maximum(abs.(zb)) <= 0.01 + 1e-12
end
