# src/unnest/cli.cr

require "option_parser"
require "../unnest"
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
    check = help = version = false
    parser = OptionParser.new do |options|
      options.banner = BANNER
      options.on("-c", "--check", "List files to rewrite instead of writing them; exit with 1 if any") { check = true }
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
      index = project.index(path)
      Files.each(path) do |file|
        if rewrite(file, index, check, error)
          output.puts file
          status = Math.max(status, NESTED) if check
        end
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

  # Rewrites the file at *path*, without writing it if *check*, and returns
  # whether that changes it.
  private def self.rewrite(path : String, index : Index, check : Bool, error : IO) : Bool
    source = File.read(path)
    rewritten = Unnest.rewrite(source, index) { |kept| error.puts "unnest: #{path}:#{kept.line}: #{kept}" }
    return false if rewritten == source
    File.write(path, rewritten) unless check
    true
  end
end
