# spec/commit_spec.cr

require "./spec_helper"

private NESTED = "module A\n  class B\n  end\nend\n"
private FLAT   = "class A::B\nend\n"

private def git(*arguments : String) : String
  output = IO::Memory.new
  Process.run("git", arguments, output: output, error: output).success?.should be_true, output.to_s
  output.to_s.chomp
end

# Yields in a shard that is committed and on *branch*. Its spec expects *type*.
private def with_shard(branch = "main", type = "A::B", &) : Nil
  with_folder do |folder|
    Dir.cd(folder) do
      Dir.mkdir("src")
      Dir.mkdir("spec")
      File.write("shard.yml", "name: a\nversion: 0.1.0\n")
      File.write("src/a.cr", NESTED)
      File.write("spec/a_spec.cr", "require \"spec\"\nrequire \"../src/a\"\n\nit { A::B.new.should be_a(#{type}) }\n")
      git "init", "--quiet", "-b", "setup"
      git "config", "user.name", "a"
      git "config", "user.email", "a@example.com"
      git "add", "-A"
      git "commit", "--quiet", "-m", "setup"
      git "switch", "--quiet", "-c", branch
      yield
    end
  end
end

# Runs with *args* and returns the exit status and all output.
private def unnest(*args) : {Int32, String}
  output = IO::Memory.new
  {Unnest::CLI.run(["--commit", *args], output, output), output.to_s}
end

private def expect_untouched(branch = "main") : Nil
  git("branch", "--show-current").should eq(branch)
  git("log", "--format=%s").should eq("setup")
  File.read("src/a.cr").should eq(NESTED)
end

# The specs of this project run from Crystal's temporary file for specs, so those
# of the shards need another one.
private def with_cache(&) : Nil
  with_folder do |folder|
    previous = ENV["CRYSTAL_CACHE_DIR"]?
    ENV["CRYSTAL_CACHE_DIR"] = folder
    begin
      yield
    ensure
      ENV["CRYSTAL_CACHE_DIR"] = previous
    end
  end
end

describe Unnest::Commit do
  it "commits on a new branch if the specs pass" do
    with_cache do
      with_shard do
        status, output = unnest
        status.should eq(0)
        output.should contain("1 examples, 0 failures")
        output.should contain("committed 1 file on refactor/unnest")
        git("branch", "--show-current").should eq("refactor/unnest")
        git("log", "--format=%s", "--name-only", "-1").should eq("flatten nested types\n\nsrc/a.cr")
        git("status", "--porcelain").should be_empty
        git("log", "--format=%s", "main").should eq("setup")
        File.read("src/a.cr").should eq(FLAT)
      end
    end
  end

  it "leaves the changes uncommitted if the specs fail" do
    with_cache do
      with_shard(type: "String") do
        status, output = unnest
        status.should eq(1)
        output.should contain("specs fail; the changes are on refactor/unnest, uncommitted")
        git("log", "--format=%s").should eq("setup")
        git("status", "--porcelain").should eq(" M src/a.cr")
      end
    end
  end

  it "stays on another branch" do
    with_shard("feat/x") do
      unnest("--no-spec").first.should eq(0)
      git("branch", "--show-current").should eq("feat/x")
      git("log", "--format=%s", "-1").should eq("flatten nested types")
    end
  end

  it "starts the branch and rewrites the paths that the user names" do
    with_shard("feat/x") do
      File.write("src/b.cr", NESTED)
      git "add", "-A"
      git "commit", "--quiet", "-m", "b"
      unnest("--no-spec", "--branch", "flat", "./src/a.cr", "src/a.cr").should eq(
        {0, "committed 1 file on flat; review with: git show -w\n"})
      git("branch", "--show-current").should eq("flat")
      File.read("src/b.cr").should eq(NESTED)
    end
  end

  it "does nothing without nested types" do
    with_shard do
      unnest("spec").should eq({0, "nothing to flatten\n"})
      expect_untouched
    end
  end

  it "refuses to mix with other changes" do
    with_shard do
      File.write("new", "")
      unnest.should eq({2, "unnest: commit or stash your changes first:\n?? new\n"})
      expect_untouched
    end
  end

  it "changes nothing if a file fails" do
    with_shard do
      File.write("src/b.cr", "module")
      git "add", "-A"
      git "commit", "--quiet", "--amend", "-m", "setup"
      unnest.first.should eq(2)
      expect_untouched
    end
  end

  it "changes nothing if the branch exists" do
    with_shard do
      git "branch", "refactor/unnest"
      status, output = unnest
      status.should eq(2)
      output.should contain("already exists")
      expect_untouched
    end
  end

  it "refuses files that Git ignores" do
    with_shard do
      File.write(".git/info/exclude", "b.cr\n")
      File.write("src/b.cr", NESTED)
      unnest.first.should eq(2)
      expect_untouched
      File.read("src/b.cr").should eq(NESTED)
    end
  end

  it "needs the dependencies" do
    with_shard do
      File.write("shard.yml", "name: a\nversion: 0.1.0\ndependencies:\n  b:\n    github: a/b\n")
      git "commit", "--quiet", "--amend", "-a", "-m", "setup"
      unnest.should eq({2, "unnest: dependencies are missing; run: shards install\n"})
      expect_untouched
    end
  end

  it "needs a shard in a repository" do
    with_folder do |folder|
      Dir.cd(folder) do
        unnest.should eq({2, "unnest: no shard.yml here; run it in the folder of a shard\n"})
        File.write("shard.yml", "name: a\nversion: 0.1.0\n")
        unnest.last.should contain("not a git repository")
      end
    end
  end

  it "refuses options that do not fit" do
    output = IO::Memory.new
    { {"--commit", "--check"}, {"--commit", "--diff"}, {"--branch", "x"}, {"--no-spec", "src"} }.each do |args|
      Unnest::CLI.run(args.to_a, output, output).should eq(2)
    end
  end
end
