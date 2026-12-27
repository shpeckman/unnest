# src/unnest/rewriter.cr

require "compiler/crystal/syntax"
require "compiler/crystal/tools/formatter"

# :nodoc:
#
# Rewrites one source file. Edits the text at the locations of the AST nodes, so
# that comments and literals survive.
class Unnest::Rewriter
  # A module line that holds nothing else, such as a comment or a type.
  private HEADER = /\A\s*module\s+[^\s;#(]+\s*\z/

  # The annotation that the compiler finds from every scope.
  private GLOBAL_ANNOTATION = "Flags"

  # Text to insert before a character of a line. Both count from 0.
  private record Insertion, line : Int32, column : Int32, text : String

  def initialize(@source : String)
    @lines = [] of String
    @removed = Set(Int32).new
    @insertions = [] of Insertion
  end

  def rewrite : String
    raise Error.new("not valid UTF-8") unless @source.valid_encoding?
    @lines = @source.lines(chomp: false)
    expected = children(parse(@source)).flat_map do |node|
      node.is_a?(Crystal::ModuleDef) && removable?(node) ? flatten(node, [] of String) : [node]
    end
    return @source if @removed.empty?

    edited = apply
    raise Error.new("rewriting would change the code") unless children(parse(edited)) == expected
    Crystal.format(edited)
  rescue problem : Crystal::SyntaxException
    raise Error.new("syntax error at #{problem.line_number}:#{problem.column_number}: #{problem.message}")
  end

  private def parse(source : String) : Crystal::ASTNode
    parser = Crystal::Parser.new(source)
    parser.wants_doc = true
    parser.parse
  end

  private def children(node : Crystal::ASTNode) : Array(Crystal::ASTNode)
    case node
    when Crystal::Expressions then node.expressions
    when Crystal::Nop         then [] of Crystal::ASTNode
    else                           [node] of Crystal::ASTNode
    end
  end

  # Returns whether *node* only serves as the namespace of types that can move
  # out of it.
  private def removable?(node : Crystal::ModuleDef) : Bool
    return false if node.type_vars || node.doc || !own_lines?(node)
    nodes = children(node.body)
    !nodes.empty? && nodes.all? { |child| movable?(child) }
  end

  private def own_lines?(node : Crystal::ModuleDef) : Bool
    first, last = node.location, node.end_location
    return false unless first && last
    HEADER.matches?(@lines[first.line_number - 1]) && @lines[last.line_number - 1].strip == "end"
  end

  # Superclasses, enum base types and annotations are looked up outside of the
  # type, so moving it can change what they refer to.
  private def movable?(node : Crystal::ASTNode) : Bool
    case node
    when Crystal::VisibilityModifier then movable?(node.exp)
    when Crystal::Annotation         then node.path.single?(GLOBAL_ANNOTATION)
    when Crystal::ModuleDef          then !node.name.global?
    when Crystal::ClassDef           then !node.name.global? && fixed?(node.superclass)
    when Crystal::EnumDef            then !node.name.global? && fixed?(node.base_type)
    else                                  false
    end
  end

  # Returns whether *type* means the same in every scope.
  private def fixed?(type : Crystal::ASTNode?) : Bool
    type.nil? || (type.is_a?(Crystal::Path) && type.global?)
  end

  # Records the edits that remove *node*, and returns the nodes that replace it.
  private def flatten(node : Crystal::ModuleDef, namespace : Array(String)) : Array(Crystal::ASTNode)
    names = namespace + node.name.names
    @removed << node.location.not_nil!.line_number - 1
    @removed << node.end_location.not_nil!.line_number - 1
    children(node.body).flat_map do |child|
      if child.is_a?(Crystal::ModuleDef) && removable?(child)
        flatten(child, names)
      else
        qualify(child, names)
        [child]
      end
    end
  end

  private def qualify(node : Crystal::ASTNode, names : Array(String)) : Nil
    case node
    when Crystal::VisibilityModifier
      qualify(node.exp, names)
    when Crystal::ClassDef, Crystal::ModuleDef, Crystal::EnumDef
      location = node.name.location.not_nil!
      @insertions << Insertion.new(location.line_number - 1, location.column_number - 1, "#{names.join("::")}::")
      node.name = Crystal::Path.new(names + node.name.names)
    end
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
