# Group means with a chosen composition

A group's mean in a simulation (a region's mean wage) mixes two things: the mean within each cell (region × education)
and the simulated population's composition across cells. Two definitions are both legitimate, and they answer different
questions:

- **The population's own mean.** Average over the simulated people of the region. Its composition is whatever the
  simulation produced, and it moves when a counterfactual changes who is where (or who survives to an age).
- **The reweighted mean.** Average the cell means with fixed external shares, such as the data's education shares in each
  region. It holds composition at the data's, so it compares like with like across counterfactuals and against the data.

If a decomposition takes changes from one definition and divides by a gap measured with the other, the shares it reports
are a mix of both. Pick one and use it throughout. These tools make the choice a single argument.

## Example

```julia
using EconTools, DataFrames, StableRNGs

rng = StableRNG(2)
n = 6000
panel = DataFrame(region = rand(rng, ["north", "centre", "south"], n))
panel.edu = [rand(rng) < (r == "north" ? 0.5 : r == "centre" ? 0.6 : 0.7) ? "HS" : "College" for r in panel.region]
panel.wage = [25.0 + (r == "north" ? 2.0 : r == "south" ? -2.0 : 0.0) + (e == "HS" ? -5.0 : 5.0) + 3randn(rng)
             for (r, e) in zip(panel.region, panel.edu)]

own = mean(panel, :wage; by = :region)                      # the population's own composition
cells = mean(panel, :wage; by = [:region, :edu])            # region × education cell means
```

`mean(df, var; by, w)` is EconTools' grouped (optionally weighted) mean. Now the data's education shares in each region:

```julia
data_shares = DataFrame(region = ["north", "north", "centre", "centre", "south", "south"],
                        edu = ["HS", "College", "HS", "College", "HS", "College"],
                        share = [0.55, 0.45, 0.60, 0.40, 0.65, 0.35])

reweighted = aggregate_cells(cells, data_shares; over = :edu, value = :wage)
```

`over` names the dimension that is averaged away. Shares need not sum to one within a group (they are normalised), and
they may be given at a coarser level than the cells. Shares by education alone apply the same mix in every region:

```julia
national = DataFrame(edu = ["HS", "College"], share = [0.6, 0.4])
aggregate_cells(cells, national; over = :edu, value = :wage)
```

`aggregate_cells` stops with an error if a cell has no share, rather than dropping it silently.

## Gaps and decompositions

Compute the benchmark gap and every counterfactual's change with the same definition:

```julia
gap(df) = df.wage[df.region .== "north"][1] - df.wage[df.region .== "south"][1]
gap(own), gap(reweighted)
```

## Reference

| Function | Does |
|---|---|
| `mean(df, var; by, w)` | grouped, optionally weighted means (also `median`, `quantile`, `std`, `var`) |
| `aggregate_cells(cells, shares; over, value, share)` | group means from cell means and external shares |
