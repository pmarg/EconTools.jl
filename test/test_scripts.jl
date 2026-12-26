# scripts/jobs.sh and scripts/ls.sh (v2.11.0): job folders, job.txt, STATUS and the listing, without SLURM (no sacct on the path:
# the state is STATUS)
@testset "Job folders (scripts, v2.11.0)" begin
    scripts = joinpath(@__DIR__, "..", "scripts")
    Sys.iswindows() || mktempdir() do d
        root = joinpath(d, "Proj")
        env = ("WORKROOT" => d, "PROJROOT" => root, "CLUSTER" => "testcluster", "DESC" => nothing, "PATH" => "/usr/bin:/bin")
        sh(cmd) = withenv(env...) do
            readchomp(pipeline(`bash -c "source $(joinpath(scripts, "jobs.sh")); $cmd"`; stdin = devnull))
        end
        a = sh("job_new run1 grid 'first job' 'bash x.sh'")
        b = sh("job_new run1 grid 'same minute' cmd")
        @test isdir(joinpath(a, "logs"))
        @test b == a * "-2"
        @test startswith(basename(a), r"\d{8}-\d{4}-run1")
        txt = read(joinpath(a, "job.txt"), String)
        for k in ("project: Proj", "cluster: testcluster", "kind: grid", "name: run1", "purpose: first job", "slurm:", "command: bash x.sh")
            @test occursin(k, txt)
        end
        @test endswith(readchomp(joinpath(a, "STATUS")), "queued")
        sh("job_slurm $a 11 12; job_slurm $a 13; job_status $b running 2/4 vfi age 3")
        @test occursin(r"^slurm: 11 12 13$"m, read(joinpath(a, "job.txt"), String))
        @test endswith(readchomp(joinpath(b, "STATUS")), "running 2/4 vfi age 3")
        sh("(job_on_exit $a; exit 3) || true")
        @test endswith(readchomp(joinpath(a, "STATUS")), "failed exit 3")
        cfg = joinpath(d, "grid.txt"); write(cfg, "# compare two solvers\nrun_a X=1\n")
        @test sh("job_purpose $cfg") == "compare two solvers"
        @test sh("DESC=given job_purpose $cfg") == "given"
        # estimations: dated folders in smm/, found by their short name (the latest)
        s1 = sh("JOB_AREA=smm job_new est smm 'an estimation' cmd")
        @test dirname(s1) == joinpath(root, "smm") && endswith(s1, "-est")
        s2 = sh("JOB_AREA=smm job_new est smm 'again' cmd")
        @test sh("job_dir est smm 2>/dev/null") == s2
        @test sh("job_dir $s1 smm") == s1
        @test sh("job_dir nothere smm 2>/dev/null || echo missing") == "missing"
        rm(s1; recursive = true); rm(s2; recursive = true)
        e = joinpath(root, "smm", "est"); mkpath(e)
        sh("job_describe $e smm est 'an estimation' cmd; job_status $e done converged")
        ls(args...) = withenv(env...) do; readchomp(`bash $(joinpath(scripts, "ls.sh")) $args`); end
        out = ls()
        @test occursin("smm/est", out) && occursin("done converged", out)
        @test occursin("failed exit 3", out) && occursin("running 2/4 vfi age 3", out)
        act = ls("--active")
        @test occursin(basename(b), act) && !occursin("smm/est", act) && !occursin("failed", act)
        @test occursin("Proj/jobs/", ls("--all"))
    end
end
