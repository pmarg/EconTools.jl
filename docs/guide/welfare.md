# Consumption-equivalent welfare

The consumption equivalent λ of a policy is the permanent proportional change in baseline consumption that would make a
person as well off as the policy does:

  V₀(λ) = V₁,

where V₁ is lifetime utility under the policy and V₀(λ) is lifetime utility on the baseline path with consumption
(1 + λ)cₜ in every period and every other choice unchanged. λ = 0.01 means the policy is worth a permanent 1% rise in
consumption.

## Closed form: utility separable and CRRA in consumption

If period utility is u(c, ·) = c^(1−σ)/(1−σ) + (terms without consumption), scaling consumption by (1 + λ) multiplies
the consumption term by (1 + λ)^(1−σ) and leaves the rest. So

  V₀(λ) = V₀ + ((1 + λ)^(1−σ) − 1) C,  with C = Σₜ βᵗ⁻¹ sₜ cₜ^(1−σ)/(1−σ),

where sₜ is survival (in a simulated life, the indicator of being alive). Solving for λ:

- log utility (σ = 1): λ = exp((V₁ − V₀) / D) − 1, with D = Σₜ βᵗ⁻¹ sₜ the expected discounted years alive;
- σ ≠ 1: λ = (1 + (V₁ − V₀)/C)^(1/(1−σ)) − 1.

`cev_crra(V0, V1, C; σ)` computes this. With σ = 1, pass D as `C`.

```julia
using EconTools, Statistics

β, T = 0.96, 50
alive = [t <= 40 ? 1.0 : 0.0 for t in 1:T]              # one simulated life: alive for 40 periods
c0 = fill(20.0, T)
V(c, other) = sum(β^(t - 1) * alive[t] * (log(c[t]) + other[t]) for t in 1:T)

V0 = V(c0, zeros(T))
V1 = V(c0, fill(0.02, T))                                 # the policy raises the non-consumption terms
D = sum(β^(t - 1) * alive[t] for t in 1:T)
λ = cev_crra(V0, V1, D)                                   # = exp(0.02) − 1 ≈ 0.0202
```

## Groups: two different averages

With one λ per person (vectors `V0`, `V1`, `D`), there are two group measures, and they differ:

```julia
V0s = [V0, V0 - 0.5, V0 + 0.3]; V1s = [V1, V1 - 0.2, V1 + 0.3]; Ds = [D, D, D]
mean(cev_crra(V0s, V1s, Ds))                       # the average of individual equivalents
cev_crra(mean(V0s), mean(V1s), mean(Ds))           # the equivalent of the group's expected utility (utilitarian)
```

The first answers "what is the typical person's gain". The second is the welfare of someone behind the veil of ignorance
in that group. Report which one you use. For treated and untreated people separately, compute either within each group.

## Any utility: root-finding

If utility is not separable in consumption (consumption interacts with health, food or leisure), there is no closed
form. Re-evaluate the baseline path with consumption scaled by (1 + λ), holding every other choice fixed, and solve for
λ:

```julia
u(c, h) = (c * h)^(1 - 2) / (1 - 2)                     # consumption and health interact
h0 = fill(0.9, T)
V0_of(λ) = sum(β^(t - 1) * alive[t] * u((1 + λ) * c0[t], h0[t]) for t in 1:T)
V1_policy = sum(β^(t - 1) * alive[t] * u(c0[t], 0.92) for t in 1:T)

cev(V0_of, V1_policy)                                   # bisection on [−0.99, 10]
```

`V0_of` must be increasing in λ, and the bracket `[lo, hi]` must contain the answer. `cev` stops with an error otherwise.

## In money

A λ is converted to dollars as λ times the present value of baseline consumption, Σₜ βᵗ⁻¹ sₜ cₜ. For a statement net of
treatment cost, subtract the present value of the cost per treated person.

## Pitfalls

- **Hold the other choices fixed.** V₀(λ) scales consumption on the baseline path only. Re-solving the model with more
  consumption gives a different object, the compensating variation with re-optimisation.
- **Survival.** If the policy changes survival, both V₁ and the years of life it adds count in V₁. C and D are on the
  baseline path, so λ prices the extra years at baseline consumption.
- **The utility used.** Use the same utility for both paths. If decision utility includes terms you do not count in
  welfare (a bias, a norm), remove them from both V₀ and V₁, not from one.

## Reference

| Function | Does |
|---|---|
| `cev_crra(V0, V1, C; σ)` | closed-form λ for utility separable and CRRA in consumption (broadcasts over vectors) |
| `cev(V0_of, V1; lo, hi, tol)` | λ for any utility, by bisection |
