# src/unnest/cli.cr

require "option_parser"
require "../unnest"
require "./commit"
require "./diff"
require "./files"
require "./project"

# :nodoc:
module Unnest::CLI
  private BANNER = <<-TEXT
    Usage: unnest [options] file | folder ...

    Rewrites Crystal types nested in modules to types named by their full path, in place.
    Prints the path of each file it changes, and to standard error the modules that stay because of a name in them.

    With --commit, rewrites the shard in the current folder, by default src and spec, runs its specs and commits the
    result. On main or master, starts a branch first. Never merges or pushes.

    TEXT

  # Exit statuses. `--check` tells files to rewrite from errors by them, and
  # `--commit` failing specs.
  private SUCCESS    = 0
  private NESTED     = 1
  private SPECS_FAIL = 1
  private FAILURE    = 2

  # Runs the tool with the command line *args* and returns the exit status.
  def self.run(args : Array(String), output : IO, error : IO) : Int32
    check = diff = commit = verbose = help = version = false
    specs = true
    branch = nil
    parser = OptionParser.new do |options|
      options.banner = BANNER
      options.on("-c", "--check", "List files to rewrite instead of writing them; exit with 1 if any") { check = true }
      options.on("-d", "--diff", "Show the changes instead of writing them") { diff = true }
      options.on("--commit", "Run the specs and commit the changes, on a new branch if on main") { commit = true }
      options.on("--branch NAME", "With --commit: start the branch NAME, not refactor/unnest") { |name| branch = name }
      options.on("--no-spec", "With --commit: do not run the specs") { specs = false }
      options.on("-v", "--verbose", "Also tell why modules stay that hold more than types") { verbose = true }
      options.on("--version", "Show the version") { version = true }
      options.on("-h", "--help", "Show this help") { help = true }
    end

    paths = args.dup
    begin
      parser.parse(paths)
    rescue problem : OptionParser::Exception
      error.puts "unnest: #{problem.message}"
      error.puts parser
      return FAILURE
    end
    if help
      output.puts parser
      return SUCCESS
    end
    if version
      output.puts "unnest #{VERSION}"
      return SUCCESS
    end
    if commit ? check || diff : branch || !specs
      error.puts "unnest: #{commit ? "--commit does not go with --check or --diff" : "--branch and --no-spec need --commit"}"
      return FAILURE
    end
    return self.commit(paths, Commit.new(branch, specs, output, error), verbose, output, error) if commit
    if paths.empty?
      error.puts parser
      return FAILURE
    end

    changed = false
    success = each_change(paths, verbose, error) do |file, text|
      if diff
        output.print Diff.unified(file, text)
      else
        File.write(file, text) unless check
        output.puts file
      end
      changed = true
    end
    return FAILURE unless success
    check && changed ? NESTED : SUCCESS
  end

  # Rewrites and commits *paths*, or nothing if one of them fails.
  private def self.commit(paths : Array(String), commit : Commit, verbose : Bool, output : IO, error : IO) : Int32
    commit.check
    paths = Commit.folders if paths.empty?
    raise Error.new("no src or spec folder; name the files") if paths.empty?

    changes = {} of String => String
    success = each_change(paths, verbose, error) { |file, text| changes[Path[file].normalize.to_s] = text }
    return FAILURE unless success
    if changes.empty?
      output.puts "nothing to flatten"
      return SUCCESS
    end
    commit.apply(changes) ? SUCCESS : SPECS_FAIL
  rescue problem : Error
    error.puts "unnest: #{problem.message}"
    FAILURE
  end

  # Calls *block* with the path and new text of each file in *paths* to change.
  # Reports errors and returns whether there are none.
  private def self.each_change(paths : Array(String), verbose : Bool, error : IO,
                               &block : String, String ->) : Bool
    success = true
    project = Project.new
    paths.each do |path|
      Files.each(path) do |file|
        text = rewrite(file, project.index(file, path), verbose, error)
        block.call(file, text) if text
      rescue failure : IO::Error | Error
        error.puts "unnest: #{file}: #{failure.message}"
        success = false
      end
    rescue problem : IO::Error
      error.puts "unnest: #{path}: #{problem.message}"
      success = false
    end
    success
  end

  # Returns the new text of the file at *path*, or `nil` if it stays the same.
  # Reports modules that stay because of a name, and all others if *verbose*.
  private def self.rewrite(path : String, index : Index, verbose : Bool, error : IO) : String?
    source = File.read(path)
    rewritten = Unnest.rewrite(source, index) do |kept|
      error.puts "unnest: #{path}:#{kept.line}: #{kept}" if verbose || kept.reason.name?
    end
    rewritten unless rewritten == source
  end
end
