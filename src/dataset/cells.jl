#=
Aggregating cell means with chosen shares (v2.10.0, 24 December 2026)

A simulated population's mean over a group (a region's mean wage) depends on the group's composition in the simulation.
To compare with data, or to hold composition fixed across counterfactuals, the group mean can instead be built from
cell means (region × education) weighted by external shares (the data's education shares in each region). Cell means
themselves come from `mean(df, var; by, w)`. Guide: docs/guide/cells.md.
=#

"""
    aggregate_cells(cells, shares; over, value = nothing, share = :share) -> DataFrame

Group means built from cell means and external shares: for each group of the remaining columns,
Σ value × share / Σ share over the cells in `over`.

# Arguments
- `cells`: one row per cell, with the cell's columns and its mean (e.g. `mean(panel, :wage; by = [:region, :edu])`).
- `shares`: the weight of each cell, with the columns that identify a cell's share and `share`. It may identify cells
  by fewer columns than `cells` (shares by education only, applied in every region) and need not sum to one (they are
  normalised within each group).

# Keywords
- `over`: the column or columns to aggregate away (`:edu` gives region means from region × education cells).
- `value`: the column of cell means. By default the one floating-point column of `cells` that is not a key of
  `shares`; pass it whenever there could be more than one. Every other column of `cells` except `over` is a grouping
  column of the result, so `cells` should hold only the cell keys and the means.
- `share`: the column of shares in `shares`.

# Returns
A `DataFrame` with the remaining grouping columns of `cells` and `value`, the aggregated mean. Throws an error if a
cell has no share.

# Examples
```julia
cells = mean(panel, :wage; by = [:region, :edu])                    # simulated region × education means
pc = mean(panel, :wage; by = :region)                               # the simulation's own composition
c  = aggregate_cells(cells, data_shares; over = :edu, value = :wage)  # the data's education mix in each region
```
"""
function aggregate_cells(cells::AbstractDataFrame, shares::AbstractDataFrame; over, value = nothing, share::Symbol = :share)
    over = over isa Symbol ? [over] : collect(Symbol, over)
    skeys = [c for c in propertynames(shares) if c != share]
    for c in [skeys; over]
        hasproperty(cells, c) || throw(ArgumentError("aggregate_cells: cells have no column $c"))
    end
    all(o -> o in skeys, over) || throw(ArgumentError("aggregate_cells: shares must vary over $(over)"))
    if value === nothing
        rest = [c for c in propertynames(cells) if !(c in skeys)]
        vals = [c for c in rest if eltype(cells[!, c]) <: Union{Missing,AbstractFloat}]
        length(vals) == 1 || throw(ArgumentError("aggregate_cells: pass value = (cells have value candidates $(vals))"))
        value = vals[1]
    end
    groups = [c for c in propertynames(cells) if c != value && !(c in over)]
    s = Dict(Tuple(r[c] for c in skeys) => Float64(r[share]) for r in eachrow(shares))
    d = DataFrame(cells[:, [groups; over; value]])
    d.__s = map(eachrow(cells)) do r
        k = Tuple(r[c] for c in skeys)
        haskey(s, k) || error("aggregate_cells: no share for cell $(k)")
        s[k]
    end
    out = combine(groupby(d, groups), [value, :__s] => ((v, w) -> sum(v .* w) / sum(w)) => value)
    return out
end
