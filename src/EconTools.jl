"""
    EconTools

Reusable tools for structural and applied economics projects:
- **Grids and Markov chains**: `expspace`, `tauchen`, `rouwenhorst`, `bilerp_flat`
- **Data frames**: weighted statistics by group (`mean(df, var; by, w)`), `assign_groups!`, `pivot_longer`
- **Survey data**: weighted means with design-based standard errors, the Rao-Wu bootstrap for moment covariances
- **Estimation**: `BatchLM`, a batch Levenberg-Marquardt (ask/tell, resumable) for simulated estimators, with sandwich
  covariance and sensitivity; moment tables, estimation coordinates and local response surfaces, a batch fixed-point
  solver, consumption-equivalent welfare
- **Papers**: figures in the house style (`line_plot`, `save_figure`), tables (`save_latex_table`), numbers for the text
- **Parameters**: values with a description and bounds (`Parameter`, `BoundedParameter`, `ParameterGroup`)
- **Checks**: bitwise regression tests, maximiser checks, comparison of a paper's generated numbers

Documentation: https://pmarg.github.io/EconTools.jl/ (its guides are in docs/guide/).
"""
module EconTools

## Core dependencies
using Statistics, Distributions, StatsFuns, StatsBase, StableRNGs
using PGFPlotsX, DataFrames, Printf, CategoricalArrays
using Literate

## Model Parameters
import Base.getproperty
import Base.show
include(joinpath("parameters","types.jl"))
include(joinpath("parameters","set.jl"))
include(joinpath("parameters","show.jl"))
include(joinpath("parameters", "get_bounds.jl"))



## Core utilities
include("grids/grids.jl")
include("dataset/dataset_tools.jl")
include("simulations/simulations.jl")

## LaTeX output for papers
include(joinpath("paper", "tables", "tables.jl"))
include(joinpath("paper", "tables", "generated.jl"))
include(joinpath("paper", "figures", "figures.jl"))
include(joinpath("paper", "figures", "pgfplots_setup.jl"))
__init__() = add_pgfplots_preamble()

## Literate rendering
include(joinpath("renderer", "literate_render.jl"))

## Estimation: batch Levenberg-Marquardt for simulated estimators (ask/tell, resumable)
include(joinpath("estimation", "batch_lm.jl"))
include(joinpath("estimation", "moments.jl"))
include(joinpath("estimation", "response.jl"))
include(joinpath("estimation", "fixed_point.jl"))
include(joinpath("estimation", "welfare.jl"))
include(joinpath("dataset", "survey.jl"))
include(joinpath("dataset", "cells.jl"))
include(joinpath("workflow", "workflow.jl"))
include(joinpath("workflow", "checks.jl"))


## ============================================================================
## EXPORTS
## ============================================================================

## Grid generation and numerical methods
export expspace, tauchen, rouwenhorst
export bilerp_flat
export simulate_markov_shocks, simulate_from_pdf, draw_from_cdf

## Data manipulation and transformation
export pivot_longer, reshape_results!
export assign_groups!, create_age_groups


## Plotting
export pgfplot, initialize_pgfplots

## Post-estimation analysis
## DataFrame methods of the Statistics functions (dataset_tools.jl). Re-exported so
## `using EconTools` alone makes them available; same functions as Statistics.mean etc.
export mean, var, median, quantile, std

## LaTeX output for papers
export save_latex_table, save_latex_table_simple, format_number
export latex_signed, latex_pct, latex_plain, latex_number, latex_row, write_latex_rows, write_latex_macros
export data_root, raw_path, parse_settings, dedupe_settings
export save_pgfplot, save_pgfplot_simple, create_line_plot
export line_plot, group_line_plot, save_figure, PALETTE, DATA_COLOR, MODEL_COLOR, DATA_MODEL_COLORS, EDU_COLORS

## Model Parameters system
export AbstractParameter,
       AbstractParameterSet,
       ParameterGroup,
       ParameterSpace,
       Parameter,
       BoundedParameter,
       getproperty,
       description,
       bounds,
       set,
       ←,
       show

## Estimation
export BatchLM, ask, tell!, converged, best, jacobian, save_state, load_state, ls_sensitivity, ls_covariance, ags_sensitivity

## Moments, coordinates and response surfaces, fixed points, welfare (v2.10; guides in docs/guide/)
export MomentTable, attach_model, moment_residuals, moment_weights, moment_objective, moment_contributions, compare_fit
export ParameterCoordinates, to_coords, from_coords, z_bounds, axis_design, latin_hypercube, fd_jacobian
export LocalQuadratic, fit_local_quadratic, predict_local, minimize_local
export BatchFixedPoint, fp_jacobian
export cev_crra, cev

## Survey moments and cell aggregation
export survey_mean, survey_bootstrap, aggregate_cells

## Checks and generated-number comparison
export golden_digest, golden_check, check_maximizer, read_latex_macros, diff_macros

## Literate rendering
export literate_render, literate_render_batch, literate_render_master

end # module EconTools
