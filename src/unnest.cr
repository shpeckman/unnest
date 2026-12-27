# src/unnest.cr

require "./unnest/index"
require "./unnest/reason"
require "./unnest/rewriter"

# Rewrites types nested in modules to types named by their full path.
module Unnest
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}

  # Raised when a source cannot be rewritten.
  class Error < Exception
  end

  # A reason why the module *name* stays, found at *line*. *subject* is the name
  # of what keeps it, or empty if *reason* says it all.
  record Kept, line : Int32, name : String, reason : Reason, subject : String do
    def to_s(io : IO) : Nil
      io << "module " << name << " stays: "
      reason.describe(io, subject)
    end
  end

  # Returns *source* with the types in its modules named by their full path.
  #
  # Superclasses, enum base types and annotations are looked up in *index*. By
  # default, that knows only the types in *source*.
  #
  # Modules that cannot be removed safely stay. If all stay, returns *source*
  # as it is, otherwise in the style of `crystal tool format`.
  #
  # Raises `Error` if *source* is not valid Crystal.
  #
  # ```
  # Unnest.rewrite("module A\n  struct B\n  end\nend\n") # => "struct A::B\nend\n"
  # ```
  def self.rewrite(source : String, index : Index = Index.new.add(source)) : String
    Rewriter.new(source, index).rewrite
  end

  # :ditto:
  #
  # Yields the reasons why modules with types in them stay. For a module that holds
  # other things too, these are the first of each kind.
  def self.rewrite(source : String, index : Index = Index.new.add(source), & : Kept ->) : String
    rewriter = Rewriter.new(source, index)
    rewritten = rewriter.rewrite
    rewriter.kept.each { |kept| yield kept }
    rewritten
  end
end
