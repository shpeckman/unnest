# src/unnest.cr

require "./unnest/rewriter"

# Rewrites types nested in modules to types named by their full path.
module Unnest
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}

  # Raised when a source cannot be rewritten.
  class Error < Exception
  end

  # Returns *source* with the types in its modules named by their full path.
  #
  # Modules that cannot be removed safely stay. If all stay, returns *source*
  # as it is, otherwise in the style of `crystal tool format`.
  #
  # Raises `Error` if *source* is not valid Crystal.
  #
  # ```
  # Unnest.rewrite("module A\n  struct B\n  end\nend\n") # => "struct A::B\nend\n"
  # ```
  def self.rewrite(source : String) : String
    Rewriter.new(source).rewrite
  end
end
