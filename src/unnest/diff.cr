# src/unnest/diff.cr

# :nodoc:
#
# Shows changes to files as `git diff` does, with the `diff` program.
module Unnest::Diff
  private COMMAND = "diff"

  # Exit status of `diff` for files that differ. Higher ones are errors.
  private DIFFERENT = 1

  # Returns the changes from the file at *path* to *text* as a unified diff.
  #
  # Raises `Error` if `diff` fails or is not installed.
  def self.unified(path : String, text : String) : String
    name = path.lchop("./")
    arguments = {"-u", "--label", File.join("a", name), "--label", File.join("b", name), "--", path, "-"}
    output = IO::Memory.new
    error = IO::Memory.new
    begin
      status = Process.run(COMMAND, arguments, input: IO::Memory.new(text), output: output, error: error)
    rescue File::NotFoundError
      raise Error.new("#{COMMAND} is not installed")
    end
    unless status.normal_exit? && status.exit_code <= DIFFERENT
      raise Error.new("#{COMMAND} failed: #{error.to_s.chomp}")
    end
    output.to_s
  end
end
