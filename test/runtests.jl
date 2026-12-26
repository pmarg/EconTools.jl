using EconTools
using Test
using DataFrames
using StableRNGs
using Statistics
using LinearAlgebra

# Import necessary plotting types
using PGFPlotsX

@testset "EconTools.jl" begin
    include("test_grids.jl")
    include("test_dataset_tools.jl")
    include("test_statistics_dispatch.jl")
    include("test_plotting.jl")
    include("test_latex_output.jl")
    include("test_batch_lm.jl")
    include("test_workflow.jl")
    include("test_moments.jl")
    include("test_response.jl")
    include("test_fixed_point.jl")
    include("test_survey.jl")
    include("test_checks.jl")
    include("test_scripts.jl")
    include("test_guides.jl")
end
