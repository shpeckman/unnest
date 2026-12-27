# src/unnest.cr

require "./unnest/index"
require "./unnest/rewriter"

# Rewrites types nested in modules to types named by their full path.
module Unnest
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}

  # Raised when a source cannot be rewritten.
  class Error < Exception
  end

  # A module that stays because *type*, a name in it or a part of its own, may
  # mean something else outside.
  record Kept, line : Int32, name : String, type : String, problem : Index::Problem do
    def to_s(io : IO) : Nil
      io << "module " << name << " stays: "
      case problem
      in .unknown?   then io << type << " is not declared anywhere"
      in .ambiguous? then io << "a macro or an unknown type may declare " << type
      in .private?   then io << type << " is private"
      in .inherited? then io << type << " may mean a type from an included module or a superclass"
      end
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
  # Yields the modules that stay only because of a name in them.
  def self.rewrite(source : String, index : Index = Index.new.add(source), & : Kept ->) : String
    rewriter = Rewriter.new(source, index)
    rewritten = rewriter.rewrite
    rewriter.kept.each { |kept| yield kept }
    rewritten
  end
end
