#=
Consumption-equivalent welfare (v2.10.0, 24 December 2026)

The consumption equivalent λ of a policy is the permanent proportional change in baseline consumption that gives the
same lifetime utility as the policy: V₀(λ) = V₁, where V₀(λ) is baseline lifetime utility with consumption (1 + λ)c in
every period. With utility additively separable in consumption and CRRA in it, V₀(λ) has a closed form; otherwise λ is
found by root-finding on a function the user supplies. Guide: docs/guide/welfare.md.
=#

"""
    cev_crra(V0, V1, C; σ = 1.0) -> λ

Consumption equivalent of moving from lifetime utility `V0` (baseline) to `V1` (policy) when period utility is
u(c, ·) = c^(1−σ)/(1−σ) + (terms without consumption), or log c + (...) for σ = 1.

Scaling baseline consumption by (1 + λ) in every period changes baseline utility by ((1 + λ)^(1−σ) − 1) C, where
`C` = Σₜ βᵗ⁻¹ sₜ cₜ^(1−σ)/(1−σ) is the present value of the consumption term on the baseline path (sₜ: survival, or
the indicator of being alive in a simulated life). Solving V0 + ((1 + λ)^(1−σ) − 1) C = V1:
- σ = 1: λ = exp((V1 − V0) / D) − 1, with `C` = D = Σₜ βᵗ⁻¹ sₜ (the expected discounted years alive);
- σ ≠ 1: λ = (1 + (V1 − V0) / C)^(1/(1−σ)) − 1.

# Arguments
- `V0`, `V1`: lifetime utility on the baseline and the policy path (numbers or vectors, one per person).
- `C`: as above, on the baseline path. With σ = 1 it is the discounted number of years alive.

# Keywords
- `σ`: the curvature of utility in consumption (1: log).

# Returns
λ (broadcast over vectors): 0.01 means the policy is worth a permanent 1% rise in consumption.

# Notes
- λ of a group: per-person λ and then a mean is the average of individual equivalents; λ from the group's mean V0, V1
  and C (`cev_crra(mean(V0), mean(V1), mean(C))`) is the equivalent of the group's expected utility, the utilitarian
  measure. The two differ; say which one you report.
- For σ > 1 the consumption term is negative and bounded above by zero (C < 0), so a gain V1 − V0 ≥ −C cannot be
  matched by any rise in consumption: the function returns `Inf`. For σ < 1 a loss V1 − V0 ≤ −C cannot be matched by
  any cut short of zero consumption: it returns −1.
"""
function cev_crra(V0::Real, V1::Real, C::Real; σ::Real = 1.0)
    if σ == 1
        C > 0 || throw(ArgumentError("cev_crra: with σ = 1, C (discounted years alive) must be positive"))
        return expm1((V1 - V0) / C)
    end
    x = 1 + (V1 - V0) / C
    x <= 0 && return σ > 1 ? Inf : -1.0
    return x^(1 / (1 - σ)) - 1
end
cev_crra(V0::AbstractArray, V1::AbstractArray, C::AbstractArray; σ::Real = 1.0) = cev_crra.(V0, V1, C; σ = σ)

"""
    cev(V0_of, V1; lo = -0.99, hi = 10.0, tol = 1e-10) -> λ

Consumption equivalent for any utility: the λ that solves `V0_of(λ) = V1`, by bisection on [`lo`, `hi`].

# Arguments
- `V0_of`: a function λ ↦ baseline lifetime utility with consumption scaled by (1 + λ) in every period (for a simulated
  economy: re-evaluate the baseline paths' utility with consumption × (1 + λ), holding every other choice fixed).
  It must be increasing in λ.
- `V1`: lifetime utility on the policy path.

# Keywords
- `lo`, `hi`: the bracket (it must contain the solution: V0_of(lo) ≤ V1 ≤ V0_of(hi)).
- `tol`: the tolerance on λ.

# Example
```julia
V0_of(λ) = sum(β^(t-1) * alive[t] * u((1 + λ) * c[t], e[t], bmi[t]) for t in 1:T)
λ = cev(V0_of, V1)
```
"""
function cev(V0_of, V1::Real; lo::Real = -0.99, hi::Real = 10.0, tol::Real = 1e-10)
    flo, fhi = V0_of(lo) - V1, V0_of(hi) - V1
    flo <= 0 <= fhi || throw(ArgumentError("cev: the bracket [$lo, $hi] does not contain the solution (V0_of must be increasing)"))
    a, b = Float64(lo), Float64(hi)
    while b - a > tol
        m = (a + b) / 2
        V0_of(m) - V1 <= 0 ? (a = m) : (b = m)
    end
    return (a + b) / 2
end
