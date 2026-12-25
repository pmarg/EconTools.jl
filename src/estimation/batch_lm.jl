#=
Batch Levenberg-Marquardt for simulated estimators (SMM, indirect inference) whose objective is a sum of squared
residuals r(x) and whose evaluations are expensive, run outside Julia (cluster jobs) and in batches.

The solver never calls the model. It is driven by an ask/tell loop:

    st = BatchLM(x0, h; lb, ub, batch = 12)
    while !converged(st)
        X = ask(st)                       # points to evaluate (one per row)
        R = evaluate(X)                   # by the user: one residual vector per row (NaN rows are skipped)
        tell!(st, X, R)
        save_state("lm.jls", st)          # resume later with load_state
    end

Coordinates are scaled by the steps `h`: z = (x - x0) ./ h, so one unit is one finite-difference step in every
coordinate. The Jacobian is re-estimated at every iteration from all evaluated points (weighted least squares on the
points near the centre, shrunk towards the previous estimate, as in DFO-LS, Cartis and Roberts 2019), so every
evaluation, including the rejected ones, sharpens it. Each batch holds Levenberg-Marquardt candidates at several
radii (the trust region is searched in parallel) and geometry points around the best candidate that keep the
Jacobian well determined.
=#
using LinearAlgebra, Random, Serialization

"""
    BatchLM(x0, h; lb, ub, batch, Δ, Δmin, Δmax, ftol, seed)

State of a batch Levenberg-Marquardt minimisation of ``f(x) = \\|r(x)\\|^2`` started at `x0`, with finite-difference
steps (and scaling) `h`. `lb`, `ub`: bounds on `x`. `batch`: points asked per iteration after the first (which asks
the centre and one step in each coordinate, `length(x0) + 1` points). `Δ`: initial trust radius in steps
(∞-norm); `Δmin`: convergence radius; `ftol`: relative improvement below which two successive iterations count
as converged.
"""
mutable struct BatchLM
    x0::Vector{Float64}
    h::Vector{Float64}
    zl::Vector{Float64}
    zu::Vector{Float64}
    Z::Matrix{Float64}          # evaluated points, scaled (k × n)
    R::Matrix{Float64}          # their residuals (k × m)
    zc::Vector{Float64}         # centre (best point so far), scaled
    rc::Vector{Float64}
    fc::Float64
    J::Matrix{Float64}          # Jacobian estimate at the centre, scaled (m × n)
    Δ::Float64
    Δmin::Float64
    Δmax::Float64
    ftol::Float64
    batch::Int
    asked::Matrix{Float64}      # last batch, scaled
    predicted::Vector{Float64}  # model objective of the last batch's LM candidates (NaN for geometry points)
    iter::Int
    stalls::Int
    stage::Symbol               # :start, :iterate, :converged
    rng::MersenneTwister
    log::Vector{NamedTuple}
end

function BatchLM(x0::AbstractVector, h::AbstractVector; lb = fill(-Inf, length(x0)), ub = fill(Inf, length(x0)),
                 batch::Int = 12, Δ::Real = 1.0, Δmin::Real = 0.05, Δmax::Real = 4.0, ftol::Real = 1e-3, seed::Int = 1)
    n = length(x0)
    length(h) == n && all(h .> 0) || throw(ArgumentError("h must be positive, one per coordinate"))
    x0 = Float64.(x0); h = Float64.(h)
    zl = (Float64.(lb) .- x0) ./ h; zu = (Float64.(ub) .- x0) ./ h
    all(zl .<= 0 .<= zu) || throw(ArgumentError("x0 must lie within [lb, ub]"))
    return BatchLM(x0, h, zl, zu, zeros(0, n), zeros(0, 0), zeros(n), Float64[], Inf, zeros(0, n), Float64(Δ),
                   Float64(Δmin), Float64(Δmax), Float64(ftol), batch, zeros(0, n), Float64[], 0, 0, :start,
                   MersenneTwister(seed), NamedTuple[])
end

to_x(st::BatchLM, z::AbstractVector) = st.x0 .+ z .* st.h
to_z(st::BatchLM, x::AbstractVector) = (x .- st.x0) ./ st.h

"""
    ask(st::BatchLM) -> Matrix{Float64}

Points to evaluate next, one per row, in the original coordinates.
"""
function ask(st::BatchLM)
    n = length(st.x0)
    st.stage == :converged && return zeros(0, n)
    if st.stage == :start
        Z = zeros(n + 1, n)
        for i in 1:n
            Z[i+1, :] = st.zc
            Z[i+1, i] += st.zc[i] + 1 <= st.zu[i] ? 1.0 : -1.0       # step down at an upper bound
        end
        st.asked = Z; st.predicted = fill(NaN, n + 1)
        return reduce(vcat, (to_x(st, Z[k, :])' for k in 1:size(Z, 1)))
    end
    st.J = fit_jacobian(st)
    radii = unique(min.(st.Δ .* [0.25, 0.5, 1.0, 2.0], st.Δmax))
    radii = radii[1:min(length(radii), st.batch)]
    cand = [lm_step(st, ρ) for ρ in radii]
    pred = [sum(abs2, st.rc .+ st.J * s) for s in cand]
    sbest = cand[argmin(pred)]
    # geometry points: a Latin hypercube of ± 1 step around the best candidate, within the bounds
    ng = st.batch - length(cand)
    G = zeros(max(ng, 0), n)
    if ng > 0
        u = hcat([(randperm(st.rng, ng) .- rand(st.rng, ng)) ./ ng for _ in 1:n]...)
        for k in 1:ng
            G[k, :] = clamp.(st.zc .+ sbest .+ (2 .* u[k, :] .- 1), st.zl, st.zu)
        end
    end
    Z = vcat(reduce(vcat, ((st.zc .+ s)' for s in cand)), G)
    st.asked = Z; st.predicted = [pred; fill(NaN, ng)]
    return reduce(vcat, (to_x(st, Z[k, :])' for k in 1:size(Z, 1)))
end

"""
    tell!(st::BatchLM, X, R) -> st

Report evaluated points `X` (rows, original coordinates) and their residual vectors `R` (rows). Rows with any NaN
are skipped. Points need not be the ones asked (earlier runs can be told too); the trust region is updated from the
best point of the batch.
"""
function tell!(st::BatchLM, X::AbstractMatrix, R::AbstractMatrix)
    size(X, 1) == size(R, 1) || throw(ArgumentError("X and R need one row per point"))
    ok = [!any(isnan, R[k, :]) for k in 1:size(R, 1)]
    X = X[ok, :]; R = Float64.(R[ok, :])
    isempty(R) && return st
    Z = reduce(vcat, (to_z(st, X[k, :])' for k in 1:size(X, 1)))
    st.R = isempty(st.R) ? R : vcat(st.R, R)
    st.Z = vcat(st.Z, Z)
    f = vec(sum(abs2, R; dims = 2))
    k = argmin(f)
    if st.stage == :start
        c = findfirst(i -> norm(Z[i, :] .- st.zc, Inf) < 1e-9, 1:size(Z, 1))
        c === nothing && (c = k)
        st.zc = Z[c, :]; st.rc = R[c, :]; st.fc = f[c]
        if f[k] < st.fc
            st.zc = Z[k, :]; st.rc = R[k, :]; st.fc = f[k]
        end
        st.stage = :iterate
        push!(st.log, (iter = 0, f = st.fc, Δ = st.Δ, accepted = true, ratio = NaN))
        return st
    end
    st.iter += 1
    fold = st.fc
    accepted = f[k] < st.fc
    # ratio of actual to predicted reduction, for the asked LM candidate closest to the winner
    j = findmin([norm(Z[k, :] .- st.asked[i, :], Inf) for i in 1:size(st.asked, 1)])
    pred = (j[1] < 1e-9 && !isnan(st.predicted[j[2]])) ? st.predicted[j[2]] : NaN
    ratio = isnan(pred) ? NaN : (fold - f[k]) / max(fold - pred, eps())
    step = norm(Z[k, :] .- st.zc, Inf)
    if accepted
        st.zc = Z[k, :]; st.rc = R[k, :]; st.fc = f[k]
        (isnan(ratio) || ratio > 0.75) && step >= 0.9 * st.Δ && (st.Δ = min(2st.Δ, st.Δmax))
        ratio < 0.25 && (st.Δ = max(st.Δ / 2, st.Δmin / 2))
    else
        st.Δ /= 2
    end
    # a rejected batch only shrinks the region; stalls count accepted steps that improve by less than ftol
    accepted && (st.stalls = (fold - st.fc) <= st.ftol * fold ? st.stalls + 1 : 0)
    (st.Δ < st.Δmin || st.stalls >= 2) && (st.stage = :converged)
    push!(st.log, (iter = st.iter, f = st.fc, Δ = st.Δ, accepted = accepted, ratio = ratio))
    return st
end

"""
    fit_jacobian(st) -> Matrix

Jacobian of the residuals at the centre (scaled coordinates): weighted least squares of r(z) - r(zc) on z - zc over
every evaluated point, with weights falling with the distance from the centre (scale max(Δ, 1)), shrunk towards the
previous estimate so that a coordinate no point has moved keeps its old column.
"""
function fit_jacobian(st::BatchLM; μ::Real = 1e-6)
    n = length(st.zc); m = length(st.rc)
    J0 = size(st.J) == (m, n) ? st.J : zeros(m, n)
    D = st.Z .- st.zc'; E = st.R .- st.rc'
    ρ = max(st.Δ, 1.0)
    w = [1 / (1 + (norm(D[k, :]) / ρ)^2)^2 for k in 1:size(D, 1)]
    A = D' * (w .* D) + μ * I
    return Matrix((A \ (D' * (w .* E) .+ μ .* J0'))')
end

# Levenberg-Marquardt step of ∞-norm radius ρ (scaled), clipped to the bounds: s(λ) = −(J'J + λI)⁻¹ J'r with λ found
# by bisection in logs so that the step reaches the radius; the Gauss-Newton step when it is already inside
function lm_step(st::BatchLM, ρ::Real)
    J, r = st.J, st.rc
    n = size(J, 2)
    clip(s) = clamp.(clamp.(s, -ρ, ρ), st.zl .- st.zc, st.zu .- st.zc)
    s_of(λ) = -((J' * J + λ * I) \ (J' * r))
    s = s_of(1e-10 * max(tr(J' * J) / n, 1.0))
    norm(s, Inf) <= ρ && return clip(s)
    lo, hi = -10.0, 10.0
    for _ in 1:60
        mid = (lo + hi) / 2
        norm(s_of(10.0^mid), Inf) > ρ ? (lo = mid) : (hi = mid)
    end
    return clip(s_of(10.0^hi))
end

"""
    converged(st::BatchLM) -> Bool
"""
converged(st::BatchLM) = st.stage == :converged

"""
    best(st::BatchLM) -> (x, f, r)

Best point evaluated so far, its objective and its residuals.
"""
best(st::BatchLM) = (to_x(st, st.zc), st.fc, copy(st.rc))

"""
    jacobian(st::BatchLM) -> Matrix

Jacobian of the residuals at the best point, in the original coordinates (m × n), re-estimated from every
evaluated point.
"""
jacobian(st::BatchLM) = (st.stage == :start ? zeros(length(st.rc), length(st.zc)) : fit_jacobian(st)) ./ st.h'

"""
    save_state(path, st) / load_state(path)

Serialise a solver (`BatchLM` or `BatchFixedPoint`, every evaluated point included) so that a computation can stop and
resume across jobs; `load_state` returns the solver saved at `path`. The file is read back by the same Julia and
EconTools versions (Serialization), so keep the state with the estimation's folder, not as an archive.
"""
save_state(path::AbstractString, st::BatchLM) = (serialize(path, st); path)
function load_state(path::AbstractString)
    st = deserialize(path)
    st isa Union{BatchLM,BatchFixedPoint} || error("load_state: $path does not hold a BatchLM or BatchFixedPoint")
    return st
end

"""
    ls_sensitivity(J) -> Matrix

Sensitivity of the estimate to the (weighted) moments, −(J'J)⁻¹J' (n × m), with `J` the Jacobian of the weighted
residuals: column j is the response of the estimate to a one-unit shift in weighted moment j (Andrews, Gentzkow and
Shapiro 2017, with the weights folded into the residuals).
"""
ls_sensitivity(J::AbstractMatrix) = -((J' * J) \ J')

"""
    ls_covariance(J, Σ; S = Inf) -> Matrix

Sandwich covariance of a minimum-distance estimate, (1 + 1/S) A Σ A' with A = (J'J)⁻¹J', for weighted residuals
with Jacobian `J` and covariance `Σ` of the weighted data moments; `S` the ratio of simulated to data observations
(Gourieroux and Monfort 1996; Inf without simulation error).
"""
function ls_covariance(J::AbstractMatrix, Σ::AbstractMatrix; S::Real = Inf)
    A = (J' * J) \ J'
    return (1 + 1 / S) .* (A * Σ * A')
end

"""
    ags_sensitivity(G, W; Σ = nothing) -> Matrix
    ags_sensitivity(st::BatchLM, w; Σ = nothing) -> Matrix

Sensitivity of a minimum-distance estimate to its moments (Andrews, Gentzkow and Shapiro 2017, QJE), in moment units:
Λ = −(G'WG)⁻¹G'W (n × m), with `G` the Jacobian of the model moments (m × n) and `W` the weighting matrix. Column j is
the first-order change in the estimate when moment j is perturbed by one unit, so Λ a is the asymptotic bias from a
misspecification that shifts the moments by a.

With the covariance `Σ` of the data moments, the standardised matrix: Λ̃ᵢⱼ = Λᵢⱼ √Σⱼⱼ / √Vᵢᵢ, V = ΛΣΛ' (the estimate's
covariance without simulation error), the change in parameter i, in its standard errors, from a one-standard-error
change in moment j.

From a `BatchLM` whose residuals are `√w .* (model − data)` (diagonal weights `w`): G = J ./ √w with J the residual
Jacobian at the best point, and W = Diagonal(w).
"""
function ags_sensitivity(G::AbstractMatrix, W::AbstractMatrix; Σ = nothing)
    Λ = -((G' * W * G) \ (G' * W))
    Σ === nothing && return Λ
    V = Λ * Σ * Λ'
    return Λ .* sqrt.(diag(Σ))' ./ sqrt.(diag(V))
end
ags_sensitivity(st::BatchLM, w::AbstractVector; Σ = nothing) =
    ags_sensitivity(jacobian(st) ./ sqrt.(w), Diagonal(w); Σ = Σ)
