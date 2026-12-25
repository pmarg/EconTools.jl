@testset "MomentTable" begin
    t = DataFrame(moment = ["bmi", "bmi", "obese", "obese"], edu = ["HS", "College", "HS", "College"],
                  data = [29.0, 27.5, 0.40, 0.30], se = [0.1, 0.1, 0.01, 0.01])
    mt = MomentTable(t; keys = [:edu], tol = :se)
    @test length(mt) == 4 && all(isnan, mt.df.model)
    @test_throws ArgumentError MomentTable(vcat(t, t[1:1, :]); keys = [:edu], tol = :se)    # duplicate moment
    run = DataFrame(moment = ["obese", "bmi", "bmi", "obese", "extra"], edu = ["College", "College", "HS", "HS", "HS"],
                    model = [0.32, 27.4, 29.2, 0.40, 1.0])
    fit = attach_model(mt, run)
    r = moment_residuals(fit)
    @test r ≈ [2.0, -1.0, 0.0, 2.0]
    @test moment_objective(fit) ≈ 9.0
    @test moment_weights(fit) ≈ [100, 100, 1e4, 1e4]
    @test_throws ErrorException attach_model(mt, run[2:end, :])                              # a moment without a row
    c = moment_contributions(fit)
    @test c.moment == ["bmi", "obese"] || c.moment == ["obese", "bmi"]
    @test sum(c.objective) ≈ 9.0 && sum(c.share) ≈ 1.0
    @test nrow(moment_contributions(fit; by = nothing)) == 4
    # NaN model value: residual NaN, objective over the rest
    run2 = copy(run); run2.model[1] = NaN
    f2 = attach_model(mt, run2)
    @test isnan(moment_residuals(f2)[4]) && length(moment_residuals(f2; skipnan = true)) == 3
    # compare: b fits bmi better, obese worse
    b = attach_model(mt, DataFrame(moment = ["bmi", "bmi", "obese", "obese"], edu = ["HS", "College", "HS", "College"],
                                    model = [29.0, 27.5, 0.43, 0.30]))
    d = compare_fit(fit, b)
    @test d.moment[1] == "obese" && d.worse[1]
    @test d.moment[end] == "total" && d.change[end] ≈ moment_objective(b) - moment_objective(fit)
    dm = compare_fit(fit, b; by = nothing)
    @test nrow(dm) == 5 && hasproperty(dm, :model_a)
    de = compare_fit(fit, b; by = :edu)
    @test de.edu[end] == "total"
end
