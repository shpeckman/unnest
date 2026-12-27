# src/unnest/commit.cr

# :nodoc:
#
# Writes changes to a shard in the current folder and commits them with Git.
# Never commits on a main branch, and never merges or pushes.
class Unnest::Commit
  private MANIFEST      = "shard.yml"
  private SPECS         = "spec"
  private FOLDERS       = {"src", SPECS}
  private MAIN_BRANCHES = {"main", "master"}
  private NEW_BRANCH    = "refactor/unnest"
  private MESSAGE       = "flatten nested types"
  private UNDO          = "undo with: git restore ."

  # Creates a commit on *branch*, which is started if it is not checked out.
  # Without it, starts one only on a main branch. Runs the specs if *specs*.
  def initialize(@branch : String?, @specs : Bool, @output : IO, @error : IO)
  end

  # Returns the folders of a shard to rewrite if the user names none.
  def self.folders : Array(String)
    FOLDERS.select { |folder| File.directory?(folder) }.to_a
  end

  # Raises `Error` unless the commit would hold nothing but the changes.
  def check : Nil
    raise Error.new("no #{MANIFEST} here; run it in the folder of a shard") unless File.file?(MANIFEST)
    changes = git("status", "--porcelain")
    raise Error.new("commit or stash your changes first:\n#{changes.chomp}") unless changes.empty?
    # Types from missing shards count as unknown, which keeps modules nested.
    raise Error.new("dependencies are missing; run: shards install") unless run("shards", {"check"}).success?
  end

  # Writes the new texts in *changes* by path, runs the specs and commits.
  # Returns whether the specs pass; if not, the changes stay uncommitted.
  #
  # Raises `Error` if Git refuses. Until the branch is started, nothing changes.
  def apply(changes : Hash(String, String)) : Bool
    git("ls-files", "--error-unmatch", paths: changes.keys)
    branch = switch
    begin
      changes.each { |path, text| File.write(path, text) }
      return false unless specs_pass?(branch)
      git("commit", "--quiet", "-m", MESSAGE, paths: changes.keys)
    rescue problem : IO::Error | Error
      raise Error.new("#{problem.message}\nthe changes are on #{branch}, uncommitted; #{UNDO}")
    end
    @output.puts "committed #{changes.size} #{changes.size == 1 ? "file" : "files"} on #{branch}; review with: git show -w"
    true
  end

  # Returns the branch to commit on, after starting it if needed.
  private def switch : String
    current = git("branch", "--show-current").chomp
    # Without a branch, the commit would be hard to find.
    main = current.empty? || MAIN_BRANCHES.includes?(current)
    target = @branch || (main ? NEW_BRANCH : current)
    git("switch", "--quiet", "-c", target) unless target == current
    target
  end

  private def specs_pass?(branch : String) : Bool
    return true unless @specs && File.directory?(SPECS)
    @output.flush
    return true if run("crystal", {"spec"}, @output, @error).success?
    @error.puts "unnest: specs fail; the changes are on #{branch}, uncommitted"
    @error.puts "review with: git diff -w; #{UNDO}"
    false
  end

  # Returns the output of `git`. Paths in *arguments* are no patterns.
  private def git(*arguments : String) : String
    git(arguments.to_a)
  end

  private def git(command : String, *options : String, paths : Array(String)) : String
    git([command, *options, "--", *paths])
  end

  private def git(arguments : Array(String)) : String
    output = IO::Memory.new
    error = IO::Memory.new
    status = run("git", ["--literal-pathspecs", *arguments], output, error)
    raise Error.new("git #{arguments.first} failed: #{error.to_s.chomp}") unless status.success?
    output.to_s
  end

  private def run(command : String, arguments : Enumerable(String), output : Process::Stdio = Process::Redirect::Close,
                  error : Process::Stdio = Process::Redirect::Close) : Process::Status
    Process.run(command, arguments, output: output, error: error)
  rescue File::NotFoundError
    raise Error.new("#{command} is not installed")
  end
end
