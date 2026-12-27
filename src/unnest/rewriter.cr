# src/unnest/rewriter.cr

require "compiler/crystal/tools/formatter"
require "./index"
require "./syntax"

# :nodoc:
#
# Rewrites one source file. Edits the text at the locations of the AST nodes, so
# that comments and literals survive.
class Unnest::Rewriter
  # A module line that holds nothing else, such as a comment or a type.
  private HEADER = /\A\s*module\s+[^\s;#(]+\s*\z/

  # The annotations that the compiler finds from every scope.
  private GLOBAL_ANNOTATIONS = {"Flags", "Primitive"}

  # Text to insert before a character of a line. Both count from 0.
  private record Insertion, line : Int32, column : Int32, text : String

  # Paths that are looked up outside of the type that they belong to. *type* is
  # the full name of the type, or `nil` for an annotation.
  private record References, paths : Array(Crystal::Path), type : Array(String)? = nil

  # Modules that only stay because of a name in them.
  getter kept = [] of Kept

  def initialize(@source : String, @index : Index)
    @lines = [] of String
    @removed = Set(Int32).new
    @insertions = [] of Insertion
    # Namespaces of the paths to qualify.
    @namespaces = {} of Crystal::Path => Array(String)
    @namespaces.compare_by_identity
  end

  def rewrite : String
    nodes = Syntax.children(Syntax.parse(@source, doc: true))
    @lines = @source.lines(chomp: false)
    expected = nodes.flat_map do |node|
      node.is_a?(Crystal::ModuleDef) && removable?(node, [] of String) ? flatten(node, [] of String) : [node]
    end
    return @source if @removed.empty?

    edited = apply
    unless Syntax.children(Syntax.parse(edited)) == expected
      raise Error.new("rewriting would change the code")
    end
    format(edited)
  end

  private def format(source : String) : String
    Crystal.format(source)
  rescue problem
    # The formatter raises plain exceptions on code that it cannot handle.
    raise Error.new("Crystal's formatter failed: #{problem.message}")
  end

  # Returns whether *node* in *namespace* only serves as the namespace of types
  # that can move out of it.
  private def removable?(node : Crystal::ModuleDef, namespace : Array(String)) : Bool
    return false if node.type_vars || node.doc || !own_lines?(node)
    names = namespace + node.name.names
    nodes = Syntax.children(node.body)
    return false if nodes.empty?
    references = nodes.map { |child| references(child, names) || return false }
    references.each do |reference|
      reference.type.try { |type| return false unless declarable?(type, names, node) }
      reference.paths.each { |path| return false unless locate(path, names, reference.type, node) }
    end
    true
  end

  # Returns whether a path declares the type with the full name *type*, instead
  # of one in a namespace that it inherits.
  private def declarable?(type : Array(String), scope : Array(String), node : Crystal::ModuleDef) : Bool
    type.each_with_index do |name, size|
      break if size == type.size - 1
      if @index.inherits?(name, type.first(size))
        keep(node, scope, name, Index::Problem::Inherited)
        return false
      end
    end
    true
  end

  private def keep(node : Crystal::ModuleDef, names : Array(String), type : String, problem : Index::Problem) : Nil
    @kept << Kept.new(node.location.not_nil!.line_number, names.join("::"), type, problem)
  end

  private def own_lines?(node : Crystal::ModuleDef) : Bool
    first, last = node.location, node.end_location
    return false unless first && last
    HEADER.matches?(@lines[first.line_number - 1]) && @lines[last.line_number - 1].strip == "end"
  end

  # Returns the references of *node* to qualify when it moves out of *scope*, or
  # `nil` if it cannot move.
  private def references(node : Crystal::ASTNode, scope : Array(String)) : References?
    case node
    when Crystal::VisibilityModifier
      references(node.exp, scope)
    when Crystal::Annotation
      fixed = node.path.global? || GLOBAL_ANNOTATIONS.any? { |name| node.path.single?(name) }
      References.new(fixed ? [] of Crystal::Path : [node.path])
    when Crystal::ModuleDef, Crystal::Alias, Crystal::AnnotationDef, Crystal::LibDef
      type_references(node.name, nil, nil, scope)
    when Crystal::ClassDef
      type_references(node.name, node.superclass, node.type_vars, scope)
    when Crystal::EnumDef
      type_references(node.name, node.base_type, nil, scope)
    end
  end

  private def type_references(name : Crystal::Path, type : Crystal::ASTNode?, variables : Array(String)?,
                              scope : Array(String)) : References?
    return if name.global? || Syntax.repeats?(name, scope)
    paths = [] of Crystal::Path
    return if type && !Syntax.paths(type, variables || [] of String, paths)
    References.new(paths, scope + name.names)
  end

  # Finds the namespace of *path* in *scope*. Reports *node* as kept if that
  # fails.
  private def locate(path : Crystal::Path, scope : Array(String), type : Array(String)?,
                     node : Crystal::ModuleDef) : Bool
    found = @index.locate(path.names.first, scope, type)
    if found.is_a?(Index::Problem)
      keep(node, scope, path.names.join("::"), found)
      return false
    end
    @namespaces[path] = found
    true
  end

  # Records the edits that remove *node*, and returns the nodes that replace it.
  private def flatten(node : Crystal::ModuleDef, namespace : Array(String)) : Array(Crystal::ASTNode)
    names = namespace + node.name.names
    @removed << node.location.not_nil!.line_number - 1
    @removed << node.end_location.not_nil!.line_number - 1
    Syntax.children(node.body).flat_map do |child|
      if child.is_a?(Crystal::ModuleDef) && removable?(child, names)
        flatten(child, names)
      else
        move(child, names)
        [child]
      end
    end
  end

  private def move(node : Crystal::ASTNode, scope : Array(String)) : Nil
    references(node, scope).try &.paths.each { |path| qualify(path, @namespaces[path]) }
    node = node.exp if node.is_a?(Crystal::VisibilityModifier)
    case node
    when Crystal::ClassDef, Crystal::ModuleDef, Crystal::EnumDef, Crystal::Alias, Crystal::AnnotationDef, Crystal::LibDef
      qualify(node.name, scope)
    end
  end

  private def qualify(path : Crystal::Path, namespace : Array(String)) : Nil
    return if namespace.empty?
    location = path.location.not_nil!
    text = "#{namespace.join("::")}::"
    @insertions << Insertion.new(location.line_number - 1, location.column_number - 1, text)
    path.names = namespace + path.names
  end

  private def apply : String
    # From right to left, so that the columns stay valid.
    @insertions.sort_by! { |insertion| {insertion.line, -insertion.column} }
    @insertions.each do |insertion|
      @lines[insertion.line] = @lines[insertion.line].insert(insertion.column, insertion.text)
    end
    String.build(@source.bytesize) do |text|
      @lines.each_with_index { |line, index| text << line unless @removed.includes?(index) }
    end
  end
end
