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

  # Why modules with types in them stay.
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
  # that can move out of it. Adds the reasons to `#kept` if not.
  private def removable?(node : Crystal::ModuleDef, namespace : Array(String)) : Bool
    names = namespace + node.name.names
    children = Syntax.children(node.body)
    # Without a type in it, there is nothing to move.
    return false unless children.any? { |child| Syntax.type?(child) }
    found = structure(node, children, names)
    found = names(children, names) if found.empty?
    @kept.concat(found)
    found.empty?
  end

  # Returns what in the module *node* has no place outside of it, the first of
  # each kind.
  private def structure(node : Crystal::ModuleDef, children : Array(Crystal::ASTNode),
                        names : Array(String)) : Array(Kept)
    found = [] of Kept
    found << kept(node, names, :documented) if node.doc
    if node.type_vars
      found << kept(node, names, :generic)
    elsif !own_lines?(node)
      found << kept(node, names, :shared_line)
    end
    children.each do |child|
      if obstacle = obstacle(child, names)
        reason, subject = obstacle
        found << kept(child, names, reason, subject)
      end
    end
    found.uniq!(&.reason)
  end

  # Returns the names in *children* that may mean something else outside of the
  # module *names*, and remembers the namespaces of the others.
  private def names(children : Array(Crystal::ASTNode), names : Array(String)) : Array(Kept)
    found = [] of Kept
    children.each do |child|
      references = references(child, names)
      if (type = references.type) && (name = inherited(type))
        found << kept(child, names, :inherited, name)
      end
      references.paths.each do |path|
        namespace = @index.locate(path.names.first, names, references.type)
        if namespace.is_a?(Reason)
          found << kept(path, names, namespace, path.names.join("::"))
        else
          @namespaces[path] = namespace
        end
      end
    end
    found.uniq! { |kept| {kept.reason, kept.subject} }
  end

  private def kept(node : Crystal::ASTNode, names : Array(String), reason : Reason, subject : String = "") : Kept
    Kept.new(node.location.not_nil!.line_number, names.join("::"), reason, subject)
  end

  # Returns the part of *type*, a full name, that may mean one that the parts
  # before it inherit. A path would then declare the type there.
  private def inherited(type : Array(String)) : String?
    type.each_with_index do |name, size|
      return name if size < type.size - 1 && @index.inherits?(name, type.first(size))
    end
  end

  private def own_lines?(node : Crystal::ModuleDef) : Bool
    first, last = node.location, node.end_location
    return false unless first && last
    HEADER.matches?(@lines[first.line_number - 1]) && @lines[last.line_number - 1].strip == "end"
  end

  # Returns why *node* cannot move out of *scope*, with the name of what is in
  # the way, or `nil` if it can.
  private def obstacle(node : Crystal::ASTNode, scope : Array(String)) : {Reason, String}?
    case node
    when Crystal::VisibilityModifier
      obstacle(node.exp, scope)
    when Crystal::Annotation
      nil
    when Crystal::ModuleDef, Crystal::Alias, Crystal::AnnotationDef, Crystal::LibDef
      type_obstacle(node.name, nil, scope)
    when Crystal::ClassDef
      type_obstacle(node.name, node.superclass, scope)
    when Crystal::EnumDef
      type_obstacle(node.name, node.base_type, scope)
    when Crystal::Assign
      constant_obstacle(node.target)
    when Crystal::TypeDeclaration
      constant_obstacle(node.var)
    when Crystal::Def
      {Reason::Method, node.receiver ? "#{node.receiver}.#{node.name}" : node.name}
    when Crystal::Macro
      {Reason::Macro, node.name}
    when Crystal::Call
      if name = Syntax.record(node)
        type_obstacle(name, nil, scope)
      else
        {Reason::Call, node.obj ? "#{node.obj}.#{node.name}" : node.name}
      end
    when Crystal::Include
      {Reason::Include, node.name.to_s}
    when Crystal::Extend
      {Reason::Extend, node.name.to_s}
    when Crystal::MacroIf, Crystal::MacroFor, Crystal::MacroExpression
      {Reason::MacroCode, ""}
    else
      {Reason::Code, ""}
    end
  end

  private def constant_obstacle(target : Crystal::ASTNode) : {Reason, String}
    target.is_a?(Crystal::Path) ? {Reason::Constant, target.names.join("::")} : {Reason::Code, ""}
  end

  private def type_obstacle(name : Crystal::Path, type : Crystal::ASTNode?, scope : Array(String)) : {Reason, String}?
    subject = name.names.join("::")
    return {Reason::Global, subject} if name.global?
    return {Reason::Repeated, subject} if Syntax.repeats?(name, scope)
    {Reason::Superclass, subject} if type && !Syntax.paths(type, [] of String, [] of Crystal::Path)
  end

  # Returns the references of *node* to qualify when it moves out of *scope*.
  private def references(node : Crystal::ASTNode, scope : Array(String)) : References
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
    when Crystal::Call
      name = Syntax.record(node)
      name ? type_references(name, nil, nil, scope) : References.new([] of Crystal::Path)
    else
      References.new([] of Crystal::Path)
    end
  end

  private def type_references(name : Crystal::Path, type : Crystal::ASTNode?, variables : Array(String)?,
                              scope : Array(String)) : References
    paths = [] of Crystal::Path
    Syntax.paths(type, variables || [] of String, paths) if type
    References.new(paths, scope + name.names)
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
    references(node, scope).paths.each { |path| qualify(path, @namespaces[path]) }
    node = node.exp if node.is_a?(Crystal::VisibilityModifier)
    case node
    when Crystal::ClassDef, Crystal::ModuleDef, Crystal::EnumDef, Crystal::Alias, Crystal::AnnotationDef, Crystal::LibDef
      qualify(node.name, scope)
    when Crystal::Call
      Syntax.record(node).try { |name| qualify(name, scope) }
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
