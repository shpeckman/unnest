# src/unnest/index.cr

require "./syntax"

# The types that Crystal sources declare. Tells what a name in them refers to.
#
# ```
# index = Unnest::Index.new
# index.add("module A\n  class B\n  end\nend")
# index.locate("B", ["A"]) # => ["A"]
# ```
class Unnest::Index
  # Why the type that a name refers to cannot be named from the top level.
  enum Problem
    # No source declares the name.
    Unknown
    # Macros or unknown types may declare the name.
    Ambiguous
    # The type is private in its namespace.
    Private
    # The name may mean one that its namespace inherits.
    Inherited
  end

  # A type whose names another one inherits, as written in *scope*.
  private record Parent, path : Crystal::Path, scope : Array(String)

  # What the sources say about one full name.
  private class Entry
    getter parents = [] of Parent
    property? declared = false
    property? hidden = false
    property? synonym = false

    # Whether a macro may declare the name.
    property? possible = false

    # Whether the type may hold names that no source shows.
    property? open = false
  end

  protected getter base : Index?
  protected getter entries = {} of String => Entry

  # Creates an index that also knows the types in *base*.
  def initialize(@base : Index? = nil)
  end

  # Adds the types that *source* declares.
  #
  # Raises `Error` if *source* is not valid Crystal.
  def add(source : String) : self
    Collector.new(self).collect(Syntax.parse(source), [] of String)
    self
  end

  # Returns the namespace of the type that *name* refers to in *scope*, which is
  # empty for the top level, or why it is unusable outside of *scope*.
  #
  # Leaves out the type *except*: a type does not exist yet where its superclass
  # is looked up.
  def locate(name : String, scope : Array(String), except : Array(String)? = nil) : Array(String) | Problem
    found = find(name, scope, except, Set(String).new)
    return found if found.is_a?(Problem)
    # A private type at the top level is visible in its whole file.
    full = found + [name]
    (2..full.size).any? { |size| any?(full.first(size), &.hidden?) } ? Problem::Private : found
  end

  # Returns whether *name* may mean a type that *scope* inherits. If so,
  # `Scope::Name::Type` can declare a type there instead of in a new
  # `Scope::Name`.
  def inherits?(name : String, scope : Array(String)) : Bool
    !inherited(name, scope, nil, Set(String).new).nil?
  end

  # :nodoc:
  def declare(names : Array(String), *, private hidden : Bool = false, alias synonym : Bool = false) : Nil
    (1..names.size).each { |size| entry(names.first(size)).declared = true }
    entry = entry(names)
    entry.hidden = true if hidden
    entry.synonym = true if synonym
  end

  # :nodoc:
  def suspect(names : Array(String), *, open : Bool) : Nil
    entry = entry(names)
    entry.possible = true
    entry.open = true if open
  end

  # :nodoc:
  def open(names : Array(String)) : Nil
    entry(names).open = true
  end

  # :nodoc:
  def inherit(names : Array(String), path : Crystal::Path, scope : Array(String)) : Nil
    entry(names).parents << Parent.new(path, scope)
  end

  private def entry(names : Array(String)) : Entry
    @entries.put_if_absent(names.join("::")) { Entry.new }
  end

  private def each_entry(names : Array(String), & : Entry ->) : Nil
    key = names.join("::")
    index = self
    while index
      if entry = index.entries[key]?
        yield entry
      end
      index = index.base
    end
  end

  private def any?(names : Array(String), & : Entry -> Bool) : Bool
    each_entry(names) { |entry| return true if yield entry }
    false
  end

  # Searches in the order of the compiler: the names in the scope, the scope
  # itself, the names it inherits, then the same in the scopes around it.
  # *visited* has the types whose inherited names are being searched.
  private def find(name : String, scope : Array(String), except : Array(String)?,
                   visited : Set(String)) : Array(String) | Problem
    scope.size.downto(0) do |size|
      current = scope.first(size)
      found = member(name, current, except)
      found ||= scope[0...-1] if size == scope.size && scope.last? == name
      found ||= inherited(name, current, except, visited)
      return found if found
    end
    Problem::Unknown
  end

  private def member(name : String, scope : Array(String), except : Array(String)?) : Array(String) | Problem | Nil
    full = scope + [name]
    return if full == except
    return scope if any?(full, &.declared?)
    possible = any?(full, &.possible?)
    # Nothing is left to confuse the name with at the top level.
    return possible ? scope : nil if scope.empty?
    Problem::Ambiguous if possible || any?(scope, &.open?)
  end

  private def inherited(name : String, scope : Array(String), except : Array(String)?,
                        visited : Set(String)) : Array(String) | Problem | Nil
    return unless visited.add?(scope.join("::"))
    each_entry(scope) do |entry|
      entry.parents.reverse_each do |parent|
        type = resolve(parent, visited) || return Problem::Ambiguous
        found = member(name, type, except) || inherited(name, type, except, visited)
        return found if found
      end
    end
  end

  # Returns the full name of *parent*, or `nil` if its names are unknown.
  private def resolve(parent : Parent, visited : Set(String)) : Array(String)?
    names = parent.path.names
    namespace = parent.path.global? ? [] of String : find(names.first, parent.scope, nil, visited.dup)
    return if namespace.is_a?(Problem)
    full = namespace + names
    full if any?(full, &.declared?) && !any?(full, &.synonym?)
  end
end

require "./index/collector"
