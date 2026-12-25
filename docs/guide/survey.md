# Survey-weighted moments and their standard errors

Most targets come from complex surveys: NHANES, MEPS, NHIS, the CPS, the PSID. These samples are not simple random
samples. Households are drawn in clusters (primary sampling units, PSUs) within strata, and each respondent has a weight.
Two consequences matter for an estimation:

- **Weights.** An unweighted mean describes the sample, not the population. Every moment uses the survey's weight.
- **Clustering.** Respondents in the same PSU resemble each other, so a moment is less precise than the sample size
  suggests. An i.i.d. standard error is too small, often by a factor of 1.5 to 3. Tolerances built on it over-weight
  those moments, and the estimate's standard errors come out too small.

EconTools gives two estimators. They match R's `survey` package (`svymean`, `svyby`) exactly.

| | `survey_mean` | `survey_bootstrap` |
|---|---|---|
| For | means and shares, overall or by group | any vector of moments (sd, quantiles, regression slopes) |
| Gives | estimate and standard error | estimate, standard errors and the full covariance |
| Method | Taylor linearisation | Rao-Wu rescaling bootstrap |
| Speed | instant | `reps` × the moment function |

## The design in NHANES

NHANES publishes the design in three variables:

- `SDMVSTRA`: the variance stratum.
- `SDMVPSU`: the PSU, numbered 1, 2 within each stratum. EconTools treats PSU ids as nested in strata, so stratum 3's
  PSU 1 and stratum 4's PSU 1 are different PSUs.
- `WTMEC2YR`: the examination weight. Use the interview weight `WTINT2YR` for questionnaire-only variables. When you pool
  k two-year cycles, divide the weight by k.

MEPS (`VARSTR`, `VARPSU`, `PERWTyyF`) and NHIS (`PSTRAT`, `PPSU`, `WTFA`) have the same structure.

## Means and shares

An example sample with 10 strata of 2 PSUs, where outcomes vary by PSU (the clustering):

```julia
using EconTools, DataFrames, Statistics, StableRNGs

rng = StableRNG(5)
n = 4000
nh = DataFrame(SDMVSTRA = repeat(1:10, inner = 400), SDMVPSU = repeat(repeat(1:2, inner = 200), 10),
               w = 0.5 .+ rand(rng, n), edu = rand(rng, ["HS", "College"], n))
psu_effect = Dict((s, p) => 0.8 * randn(rng) for s in 1:10, p in 1:2)
nh.bmi = [28.0 - (nh.edu[i] == "College" ? 1.5 : 0.0) + psu_effect[(nh.SDMVSTRA[i], nh.SDMVPSU[i])] + 4randn(rng) for i in 1:n]
nh.obese = Float64.(nh.bmi .>= 30)

survey_mean(nh, :bmi; weight = :w, strata = :SDMVSTRA, psu = :SDMVPSU)
```

Compare with the standard error that ignores the design:

```julia
survey_mean(nh, :bmi; weight = :w)       # weights only, each respondent its own PSU: too small here
```

A share is the mean of a 0/1 variable. Use `by` for group estimates:

```julia
survey_mean(nh, :obese; weight = :w, strata = :SDMVSTRA, psu = :SDMVPSU, by = :edu)
```

**Do not filter to a group first.** `by` computes domain estimates: each group's variance is computed on the full
design, as `svyby` does. Filtering the data to college graduates and then estimating drops the PSUs where none were
sampled, which gets the variance wrong. For a subpopulation (ages 25–64, men), keep everyone and put the condition in
`by` (a column such as `in_sample = 25 .<= age .<= 64`), then keep the `true` rows of the result.

A respondent with a missing value of the variable is left out of the estimate but stays in the design. That is again
the domain logic, so there is no need to drop rows.

## Any vector of moments: the bootstrap

For a standard deviation, a quantile, a regression slope, or for the covariance between moments (which
`ls_covariance` needs), use the bootstrap. It recomputes your moment function on replicate weights. In each replicate,
every stratum draws nₕ − 1 of its nₕ PSUs with replacement, and weights are rescaled so the replicate represents the same
population.

Write the moment function so that it reads the weights from the weight column. It is called once on the data and once
per replicate with that column replaced:

```julia
function bmi_moments(d)
    out = Float64[]
    for e in ("HS", "College")
        g = d.edu .== e
        w = d.w[g]; y = d.bmi[g]
        m = sum(w .* y) / sum(w)
        push!(out, m)                                       # mean BMI
        push!(out, sqrt(sum(w .* (y .- m) .^ 2) / sum(w)))  # sd of BMI
        push!(out, sum(w .* (y .>= 30)) / sum(w))           # obesity rate
    end
    return out
end

b = survey_bootstrap(bmi_moments, nh; weight = :w, strata = :SDMVSTRA, psu = :SDMVPSU, reps = 300)
b.estimate, b.se
```

```julia
b.cov                                    # 6 × 6: the moments' covariance, for ls_covariance and ags_sensitivity
```

The bootstrap and linearised standard errors of a mean agree up to simulation noise (with 300 replicates the bootstrap
standard error is itself uncertain by about 4%). Use 500 or more replicates for final numbers.

## From moments to targets

The standard errors are the natural tolerances of a `MomentTable` ([moments.md](moments.md)), and the covariance is the
Σ of [smm.md](smm.md), step 5:

```julia
targets = DataFrame(moment = repeat(["bmi", "sd_bmi", "obese"], 2), edu = repeat(["HS", "College"], inner = 3),
                    data = b.estimate, tol = b.se)
mt = MomentTable(targets; keys = [:edu])
```

## Strata with a single PSU

After pooling cycles or restricting the sample, a stratum can be left with one PSU, and its variance contribution is
undefined. `survey_mean` stops with an error by default. `lonely_psu = :skip` leaves it out, and `lonely_psu = :centre`
measures it against the grand mean, as R's `options(survey.lonely.psu = "adjust")`. The bootstrap needs two PSUs in every
stratum. Merge a lonely stratum with a neighbouring one, the usual fix in NHANES practice.

## Reference

| Function | Does |
|---|---|
| `survey_mean(df, var; weight, strata, psu, by, lonely_psu)` | weighted mean and linearised se, by domain |
| `survey_bootstrap(f, df; weight, strata, psu, reps, rng)` | estimate, se, covariance and draws of f's moments |
