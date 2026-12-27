# src/unnest/cli.cr

require "option_parser"
require "../unnest"
require "./diff"
require "./files"
require "./project"

# :nodoc:
module Unnest::CLI
  private BANNER = <<-TEXT
    Usage: unnest [options] file | folder ...

    Rewrites Crystal types nested in modules to types named by their full path, in place.
    Prints the path of each file it changes, and to standard error the modules that stay because of a name in them.

    TEXT

  # Exit statuses. `--check` tells files to rewrite from errors by them.
  private SUCCESS = 0
  private NESTED  = 1
  private FAILURE = 2

  # Runs the tool with the command line *args* and returns the exit status.
  def self.run(args : Array(String), output : IO, error : IO) : Int32
    check = diff = verbose = help = version = false
    parser = OptionParser.new do |options|
      options.banner = BANNER
      options.on("-c", "--check", "List files to rewrite instead of writing them; exit with 1 if any") { check = true }
      options.on("-d", "--diff", "Show the changes instead of writing them") { diff = true }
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
    if paths.empty?
      error.puts parser
      return FAILURE
    end

    status = SUCCESS
    project = Project.new
    paths.each do |path|
      Files.each(path) do |file|
        text = rewrite(file, project.index(file, path), verbose, error) || next
        if diff
          output.print Diff.unified(file, text)
        else
          File.write(file, text) unless check
          output.puts file
        end
        status = Math.max(status, NESTED) if check
      rescue failure : IO::Error | Error
        error.puts "unnest: #{file}: #{failure.message}"
        status = FAILURE
      end
    rescue problem : IO::Error
      error.puts "unnest: #{path}: #{problem.message}"
      status = FAILURE
    end
    status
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
