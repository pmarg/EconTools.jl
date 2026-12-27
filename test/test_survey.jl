@testset "Survey moments and cells" begin
    rng = StableRNG(3)
    n = 2000
    d = DataFrame(y = randn(rng, n) .+ 1, g = rand(rng, ["a", "b"], n), w = 0.5 .+ rand(rng, n))
    # no design: the linearised se of the unweighted mean is s/√n
    d.one = ones(n)
    r = survey_mean(d, :y; weight = :one)
    @test r.estimate[1] ≈ mean(d.y) && r.se[1] ≈ std(d.y) / sqrt(n)
    # weighted mean; groups as domains
    rw = survey_mean(d, :y; weight = :w)
    @test rw.estimate[1] ≈ sum(d.w .* d.y) / sum(d.w)
    rg = survey_mean(d, :y; weight = :w, by = :g)
    @test rg.g == ["a", "b"] && rg.estimate[1] ≈ sum((d.w .* d.y)[d.g .== "a"]) / sum(d.w[d.g .== "a"])
    # clustering: PSUs of identical outcomes inflate the se
    d.str = repeat(1:10, inner = 200); d.psu = repeat(repeat(1:2, inner = 100), 10)
    d.yc = [d.str[i] * 0.1 + d.psu[i] * 0.3 + 0.1 * randn(rng) for i in 1:n]
    s_iid = survey_mean(d, :yc; weight = :one).se[1]
    s_cl = survey_mean(d, :yc; weight = :one, strata = :str, psu = :psu).se[1]
    @test s_cl > 2 * s_iid
    # missing values leave the estimate but stay in the design
    dm = allowmissing(copy(d)); dm.y[1:10] .= missing
    @test survey_mean(dm, :y; weight = :w).n[1] == n - 10
    # lonely PSU
    d1 = d[1:300, :]
    @test_throws ArgumentError survey_mean(d1, :y; weight = :w, strata = :str, psu = :psu)      # stratum 2 has one PSU
    @test isfinite(survey_mean(d1, :y; weight = :w, strata = :str, psu = :psu, lonely_psu = :skip).se[1])
    # bootstrap: se close to the linearised one; covariance of a vector of moments
    f(x) = [sum(x.w .* x.yc) / sum(x.w), sum(x.w .* (x.yc .> 1)) / sum(x.w)]
    b = survey_bootstrap(f, d; weight = :w, strata = :str, psu = :psu, reps = 400)
    lin = survey_mean(d, :yc; weight = :w, strata = :str, psu = :psu).se[1]
    @test b.estimate ≈ f(d) && size(b.cov) == (2, 2) && isapprox(b.se[1], lin; rtol = 0.3)
    # cells: aggregate region × edu means with external shares
    cells = DataFrame(region = ["north", "north", "south", "south"], edu = ["HS", "Col", "HS", "Col"], wage = [30.0, 28.0, 28.0, 26.0])
    sh = DataFrame(region = ["north", "north", "south", "south"], edu = ["HS", "Col", "HS", "Col"], share = [0.75, 0.25, 0.5, 0.5])
    a = aggregate_cells(cells, sh; over = :edu)
    @test a.wage[a.region .== "north"][1] ≈ 29.5 && a.wage[a.region .== "south"][1] ≈ 27.0
    sh2 = DataFrame(edu = ["HS", "Col"], share = [3.0, 1.0])                                     # by edu only, not normalised
    a2 = aggregate_cells(cells, sh2; over = :edu, value = :wage)
    @test a2.wage[a2.region .== "south"][1] ≈ 27.5
    @test_throws ErrorException aggregate_cells(cells, sh2[1:1, :]; over = :edu)
end
