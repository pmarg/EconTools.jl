#=
Survey-weighted moments with design-based standard errors (v2.10.0, 24 December 2026)

Surveys such as NHANES, MEPS, NHIS or the CPS sample clusters (primary sampling units, PSUs) within strata, so
observations in the same PSU are correlated and the i.i.d. standard error is too small. Two estimators:
- survey_mean: a weighted mean (a share, for a 0/1 variable) and its Taylor-linearised standard error, overall, by
  group, or as domain estimates (a subgroup's mean with the variance computed on the full design, as R's survey::svyby);
- survey_bootstrap: any vector of moments recomputed on Rao-Wu rescaled bootstrap weights, giving the covariance of
  the whole vector (cross-moment covariances included), which a minimum-distance estimator needs (ls_covariance,
  ags_sensitivity).
Guide: docs/guide/survey.md.
=#

# design vectors: stratum index and PSU key (unique within stratum) for each row
function _design(df, strata, psu)
    n = nrow(df)
    h = strata === nothing ? fill(1, n) : df[!, strata]
    p = psu === nothing ? collect(1:n) : df[!, psu]
    any(ismissing, h) || any(ismissing, p) ? throw(ArgumentError("survey: missing strata or PSU values")) : nothing
    hs = unique(h); hid = Dict(v => i for (i, v) in enumerate(hs))
    hidx = [hid[v] for v in h]
    keys_ = [(hidx[i], p[i]) for i in 1:n]                 # a PSU id is unique within its stratum (NHANES SDMVPSU 1, 2)
    us = unique(keys_); pid = Dict(v => i for (i, v) in enumerate(us))
    pidx = [pid[k] for k in keys_]
    pstr = [k[1] for k in us]                               # the stratum of each PSU
    return hidx, pidx, pstr, length(hs)
end

# linearised variance of a total of scores z (one per row) under the design
function _lin_var(z, pidx, pstr, H; lonely_psu::Symbol)
    Z = zeros(length(pstr))
    for i in eachindex(z)
        Z[pidx[i]] += z[i]
    end
    v = 0.0
    for hh in 1:H
        Zh = Z[pstr .== hh]; nh = length(Zh)
        if nh == 1
            lonely_psu == :error && throw(ArgumentError("survey_mean: stratum $hh has a single PSU (lonely_psu = :skip or :centre to proceed)"))
            lonely_psu == :centre && (v += (Zh[1] - sum(Z) / length(Z))^2)
            continue
        end
        v += nh / (nh - 1) * sum(abs2, Zh .- mean(Zh))
    end
    return v
end

"""
    survey_mean(df, var; weight, strata = nothing, psu = nothing, by = nothing, lonely_psu = :error) -> DataFrame

Weighted mean of `df[!, var]` with its design-based (Taylor-linearised) standard error. For a 0/1 variable this is a
share (the obesity rate, the share trying to lose weight).

# Arguments
- `df`: the survey microdata, one row per respondent.
- `var`: the column to average. Rows where it is `missing` are left out of the estimate but stay in the design.

# Keywords
- `weight`: the column of sampling weights (e.g. NHANES `WTMEC2YR`, divided by the number of cycles when cycles are
  pooled).
- `strata`: the column of variance strata (NHANES `SDMVSTRA`); `nothing` treats the sample as one stratum.
- `psu`: the column of PSUs (NHANES `SDMVPSU`); PSU ids need only be unique within a stratum. `nothing` treats each row
  as its own PSU (weights only, no clustering).
- `by`: a column or columns: one estimate per group, each a domain estimate (its variance uses the full design, so a
  group that is absent from some PSUs is handled correctly; do not filter `df` to the group first).
- `lonely_psu`: what to do with a stratum that has one PSU (after the design, not after `by`): `:error` (default),
  `:skip` (it adds no variance) or `:centre` (its deviation from the grand mean of the PSU totals, as R's
  `options(survey.lonely.psu = "adjust")`).

# Returns
A `DataFrame` with the `by` columns, `estimate`, `se`, `n` (respondents with a value) and `wsum` (their weights).

# Examples
```julia
survey_mean(nh, :obese; weight = :w, strata = :SDMVSTRA, psu = :SDMVPSU)
survey_mean(nh, :bmi; weight = :w, strata = :SDMVSTRA, psu = :SDMVPSU, by = [:edu, :agegroup])
```
"""
function survey_mean(df::AbstractDataFrame, var::Symbol; weight::Symbol, strata = nothing, psu = nothing, by = nothing,
                     lonely_psu::Symbol = :error)
    lonely_psu in (:error, :skip, :centre) || throw(ArgumentError("survey_mean: lonely_psu must be :error, :skip or :centre"))
    hidx, pidx, pstr, H = _design(df, strata, psu)
    y = df[!, var]; w = Float64.(df[!, weight])
    has = .!ismissing.(y)
    yv = [has[i] ? Float64(y[i]) : 0.0 for i in eachindex(y)]
    function est(mask)
        d = mask .& has
        W = sum(w[d]); W > 0 || return (estimate = NaN, se = NaN, n = 0, wsum = 0.0)
        ybar = sum(w[d] .* yv[d]) / W
        z = [d[i] ? w[i] * (yv[i] - ybar) / W : 0.0 for i in eachindex(w)]
        return (estimate = ybar, se = sqrt(_lin_var(z, pidx, pstr, H; lonely_psu = lonely_psu)), n = count(d), wsum = W)
    end
    by === nothing && return DataFrame([est(trues(nrow(df)))])
    by = by isa Symbol ? [by] : collect(Symbol, by)
    gk = [Tuple(df[i, c] for c in by) for i in 1:nrow(df)]
    out = DataFrame()
    for g in sort(unique(gk))
        r = est(gk .== Ref(g))
        push!(out, merge(NamedTuple{Tuple(by)}(g), r))
    end
    return out
end

"""
    survey_bootstrap(f, df; weight, strata = nothing, psu = nothing, reps = 500, rng = StableRNG(1))

The sampling distribution of a vector of moments by the Rao-Wu rescaling bootstrap: in each replicate, every stratum
draws nₕ − 1 of its nₕ PSUs with replacement, and each respondent's weight is multiplied by
(times its PSU was drawn) × nₕ/(nₕ − 1); the moments are recomputed with those weights.

# Arguments
- `f`: a function of a `DataFrame` returning a vector of moments (or a number), computed with the weights in column
  `weight`. It is called once on `df` (the estimate) and once per replicate on a copy of `df` whose `weight` column
  holds the replicate weights, so it must read the weights from that column.
- `df`: the survey microdata.

# Keywords
- `weight`, `strata`, `psu`: as in [`survey_mean`](@ref). Each stratum needs at least two PSUs.
- `reps`: the number of replicates (500 is plenty for standard errors; more for tail quantiles).
- `rng`: random number generator (a fixed `StableRNG` makes the result reproducible).

# Returns
A named tuple: `estimate` (f on `df`), `se` (the bootstrap standard errors), `cov` (the m × m covariance of the
moments: the Σ of `ls_covariance` and `ags_sensitivity`, after the same weighting as the residuals) and `draws`
(reps × m).

# Example
```julia
moments(d) = [mean(d.bmi[d.edu .== e], weights(d.w[d.edu .== e])) for e in ("HS", "College")]
b = survey_bootstrap(moments, nh; weight = :w, strata = :SDMVSTRA, psu = :SDMVPSU)
b.se, b.cov
```
"""
function survey_bootstrap(f, df::AbstractDataFrame; weight::Symbol, strata = nothing, psu = nothing, reps::Int = 500,
                          rng = StableRNG(1))
    hidx, pidx, pstr, H = _design(df, strata, psu)
    est = collect(Float64, f(df) isa Number ? [f(df)] : f(df))
    m = length(est)
    np = length(pstr)
    nh = [count(==(hh), pstr) for hh in 1:H]
    any(nh .< 2) && throw(ArgumentError("survey_bootstrap: every stratum needs at least two PSUs"))
    members = [findall(==(hh), pstr) for hh in 1:H]
    w0 = Float64.(df[!, weight])
    d = copy(df); d[!, weight] = copy(w0)
    draws = zeros(reps, m)
    for r in 1:reps
        mult = zeros(np)
        for hh in 1:H
            for _ in 1:nh[hh]-1
                mult[members[hh][rand(rng, 1:nh[hh])]] += 1
            end
            mult[members[hh]] .*= nh[hh] / (nh[hh] - 1)
        end
        d[!, weight] = w0 .* mult[pidx]
        v = f(d)
        draws[r, :] = v isa Number ? [v] : v
    end
    C = cov(draws; dims = 1)
    return (estimate = est, se = sqrt.(diag(C)), cov = C, draws = draws)
end
