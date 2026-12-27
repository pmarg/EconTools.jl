#=
Moment tables for simulated estimators (v2.10.0, 24 December 2026)

A MomentTable holds the targets of an estimation, one row per moment: a family name (`moment`), any number of key
columns (education, region, age, ...), the data value, its tolerance and, once a run is attached, the model value.
Everything an SMM loop needs follows from it: the weighted residuals (model − data) / tol, whose squares sum to the
objective; the contribution of each moment or family to the objective; and the comparison of two fits (which moments
got better, which got worse). Guide: docs/guide/moments.md.
=#

"""
    MomentTable(df; keys = Symbol[], moment = :moment, data = :data, tol = :tol, model = nothing)

The targets of an estimation, one row per moment.

# Arguments
- `df::AbstractDataFrame`: one row per moment.

# Keywords
- `keys`: the columns that identify a moment within its family, e.g. `[:edu, :age]`. Together with `moment` they
  must identify every row once.
- `moment`: column with the family name of each moment (`"wage"`, `"employed"`, ...).
- `data`: column with the data value.
- `tol`: column with the tolerance: the residual of a moment is (model − data) / tol, so its weight in the objective
  is 1 / tol². A standard error of the data moment is the usual choice; a larger tolerance down-weights a moment.
- `model`: column with the model value, if `df` already has one (otherwise attach it with [`attach_model`](@ref)).

# Returns
A `MomentTable`. Its columns are renamed to `:moment`, the keys, `:data`, `:tol` and `:model` (`NaN` until a model
is attached), in that order; the row order of `df` is kept, and it is the order of the residual vector.

# Examples
```julia
targets = DataFrame(moment = ["wage", "wage", "employed", "employed"], edu = ["HS", "College", "HS", "College"],
                    data = [20.0, 30.0, 0.70, 0.80], se = [0.10, 0.12, 0.010, 0.012])
mt = MomentTable(targets; keys = [:edu], tol = :se)
```
"""
struct MomentTable
    df::DataFrame
    keys::Vector{Symbol}
end

function MomentTable(df::AbstractDataFrame; keys = Symbol[], moment::Symbol = :moment, data::Symbol = :data,
                     tol::Symbol = :tol, model::Union{Nothing,Symbol} = nothing)
    keys = Symbol.(keys isa Symbol ? [keys] : collect(keys))
    for c in [moment; keys; data; tol]
        hasproperty(df, c) || throw(ArgumentError("MomentTable: no column $c"))
    end
    out = DataFrame(:moment => string.(df[!, moment]))
    for k in keys
        out[!, k] = df[!, k]
    end
    out.data = Float64.(df[!, data])
    out.tol = Float64.(df[!, tol])
    out.model = model === nothing ? fill(NaN, nrow(df)) : Float64.(df[!, model])
    all(out.tol .> 0) || throw(ArgumentError("MomentTable: every tolerance must be positive"))
    nrow(unique(out[:, [:moment; keys]])) == nrow(out) ||
        throw(ArgumentError("MomentTable: moment and keys $(keys) do not identify every row once"))
    return MomentTable(out, keys)
end

Base.length(mt::MomentTable) = nrow(mt.df)
Base.copy(mt::MomentTable) = MomentTable(copy(mt.df), copy(mt.keys))
DataFrames.DataFrame(mt::MomentTable) = copy(mt.df)

function Base.show(io::IO, mt::MomentTable)
    fams = unique(mt.df.moment)
    has = !all(isnan, mt.df.model)
    print(io, "MomentTable: ", length(mt), " moments in ", length(fams), " families (", join(fams, ", "), ")",
          isempty(mt.keys) ? "" : ", keys " * join(string.(mt.keys), ", "),
          has ? @sprintf(", objective %.4g", moment_objective(mt)) : ", no model values yet")
end

"""
    attach_model(mt, model_df; model = :model) -> MomentTable

A copy of `mt` with the model values of a run: `model_df` has the columns `:moment`, the keys of `mt` and `model`,
and is matched to `mt` on them (its row order does not matter, and extra rows are ignored).

Throws an error if a moment of `mt` has no row in `model_df` or more than one; a moment the run could not compute
can be passed as `NaN` (it then counts as missing in [`moment_residuals`](@ref)).

# Examples
```julia
run = DataFrame(moment = ["wage", "wage", "employed", "employed"], edu = ["College", "HS", "HS", "College"],
                model = [30.2, 19.9, 0.69, 0.81])
fit = attach_model(mt, run)
```
"""
function attach_model(mt::MomentTable, model_df::AbstractDataFrame; model::Symbol = :model)
    on = [:moment; mt.keys]
    for c in [on; model]
        hasproperty(model_df, c) || throw(ArgumentError("attach_model: no column $c in the model values"))
    end
    m = DataFrame(model_df[:, [on; model]])
    m.moment = string.(m.moment)
    rename!(m, model => :__model)
    lookup = Dict{Any,Vector{Float64}}()
    for r in eachrow(m)
        push!(get!(lookup, Tuple(r[c] for c in on), Float64[]), Float64(r.__model))
    end
    out = copy(mt)
    for (i, r) in enumerate(eachrow(out.df))
        k = Tuple(r[c] for c in on)
        v = get(lookup, k, Float64[])
        length(v) == 1 || error("attach_model: moment $(k) has $(length(v)) rows in the model values (need one)")
        out.df.model[i] = v[1]
    end
    return out
end

"""
    moment_residuals(mt; skipnan = false) -> Vector{Float64}

The weighted residuals (model − data) / tol, in the row order of `mt`. Their squares sum to the objective, so this is
the vector to hand to `BatchLM` (`tell!`) or to differentiate for a Jacobian.

A moment whose model value is `NaN` has residual `NaN`, so that `BatchLM` skips the run; with `skipnan = true` such
moments are dropped instead (and the vector is shorter).
"""
function moment_residuals(mt::MomentTable; skipnan::Bool = false)
    r = (mt.df.model .- mt.df.data) ./ mt.df.tol
    return skipnan ? r[.!isnan.(r)] : r
end

"""
    moment_weights(mt) -> Vector{Float64}

The weight of each moment in the objective, 1 / tol² (the diagonal of the weighting matrix W). `ags_sensitivity`
takes these as its `w`.
"""
moment_weights(mt::MomentTable) = 1 ./ mt.df.tol .^ 2

"""
    moment_objective(mt) -> Float64

The objective Σ ((model − data) / tol)², over the moments with a model value.
"""
moment_objective(mt::MomentTable) = sum(abs2, moment_residuals(mt; skipnan = true))

"""
    moment_contributions(mt; by = :moment) -> DataFrame

How much of the objective each group of moments accounts for.

# Keywords
- `by`: the columns to group by: `:moment` (default) gives one row per family, `[:moment, :edu]` splits each family
  by education, and `nothing` gives one row per moment.

# Returns
A `DataFrame` with the groups, `n` (moments), `objective` (their summed squared residuals), `share` (of the total),
`rmse` (root mean squared residual, in tolerances: about 1 is a fit within the tolerance) and `mean_resid` (the mean
residual: its sign says whether the model is above or below the data on average).
"""
function moment_contributions(mt::MomentTable; by = :moment)
    d = copy(mt.df)
    d.resid = moment_residuals(mt)
    d = d[.!isnan.(d.resid), :]
    total = sum(abs2, d.resid)
    if by === nothing
        out = select(d, :moment, mt.keys..., :data, :model, :resid)
        out.objective = out.resid .^ 2
        out.share = out.objective ./ total
        return out
    end
    by = by isa Symbol ? [by] : collect(Symbol, by)
    out = combine(groupby(d, by), nrow => :n, :resid => (r -> sum(abs2, r)) => :objective,
                  :resid => (r -> sqrt(mean(abs2, r))) => :rmse, :resid => mean => :mean_resid)
    out.share = out.objective ./ total
    return sort!(select(out, by..., :n, :objective, :share, :rmse, :mean_resid), :objective; rev = true)
end

"""
    compare_fit(a, b; by = :moment, labels = ("a", "b")) -> DataFrame

Which moments fit better and which worse in `b` than in `a`: two `MomentTable`s with the same targets (for instance
the benchmark estimate and a re-estimate with one parameter held), compared group by group.

# Keywords
- `by`: as in [`moment_contributions`](@ref); `nothing` compares moment by moment.
- `labels`: suffixes for the two fits' columns.

# Returns
A `DataFrame` with the groups, each fit's objective (`objective_a`, `objective_b`), `change` = b − a (positive: `b`
fits that group worse) and `worse::Bool`, sorted with the largest deterioration first. The last row, `"total"`, sums
over the groups; with `by = nothing` the keys and both model values are included.

# Examples
```julia
compare_fit(benchmark, restricted; labels = ("bench", "k0"))                  # by family
compare_fit(benchmark, restricted; by = [:moment, :edu])                    # family × education
compare_fit(benchmark, restricted; by = nothing)                            # moment by moment
```
"""
function compare_fit(a::MomentTable, b::MomentTable; by = :moment, labels = ("a", "b"))
    on = [:moment; a.keys]
    a.keys == b.keys && a.df[:, on] == b.df[:, on] && a.df.data == b.df.data && a.df.tol == b.df.tol ||
        throw(ArgumentError("compare_fit: the two tables must have the same moments, data and tolerances"))
    la, lb = Symbol.("objective_" .* labels)
    if by === nothing
        out = a.df[:, on]
        out.data = copy(a.df.data)                  # copies: the output is sorted in place below
        out[!, Symbol("model_", labels[1])] = copy(a.df.model)
        out[!, Symbol("model_", labels[2])] = copy(b.df.model)
        out[!, la] = moment_residuals(a) .^ 2
        out[!, lb] = moment_residuals(b) .^ 2
        by = on
    else
        by = by isa Symbol ? [by] : collect(Symbol, by)
        ca = moment_contributions(a; by = by); cb = moment_contributions(b; by = by)
        out = outerjoin(select(ca, by..., :objective => la), select(cb, by..., :objective => lb); on = by)
    end
    out[!, la] = coalesce.(out[!, la], NaN); out[!, lb] = coalesce.(out[!, lb], NaN)
    out.change = out[!, lb] .- out[!, la]
    out.worse = out.change .> 0
    sort!(out, :change; rev = true, lt = (x, y) -> isnan(y) ? false : isnan(x) ? true : isless(x, y))   # NaN last
    # the total row: "total" in the first group column (made a string column), the other groups missing
    out = allowmissing(out)
    out[!, by[1]] = Vector{Union{Missing,String}}(string.(out[!, by[1]]))
    sumok(v) = sum(x for x in v if !isnan(x); init = 0.0)
    ta, tb = sumok(out[!, la]), sumok(out[!, lb])
    tot = Dict{Symbol,Any}(c => missing for c in propertynames(out))
    tot[by[1]] = "total"; tot[la] = ta; tot[lb] = tb; tot[:change] = tb - ta; tot[:worse] = tb > ta
    push!(out, tot)
    return out
end
