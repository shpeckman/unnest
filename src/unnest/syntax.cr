# src/unnest/syntax.cr

require "compiler/crystal/syntax"

# :nodoc:
module Unnest::Syntax
  # The macro of the standard library that declares a struct.
  private RECORD = "record"

  # Returns the AST of *source*. Raises `Error` if it is not valid Crystal.
  def self.parse(source : String, doc : Bool = false) : Crystal::ASTNode
    raise Error.new("not valid UTF-8") unless source.valid_encoding?
    parser = Crystal::Parser.new(source)
    parser.wants_doc = doc
    parser.parse
  rescue problem : Crystal::SyntaxException
    raise Error.new("syntax error at #{problem.line_number}:#{problem.column_number}: #{problem.message}")
  end

  # Returns the expressions that *node* consists of.
  def self.children(node : Crystal::ASTNode) : Array(Crystal::ASTNode)
    case node
    when Crystal::Expressions then node.expressions
    when Crystal::Nop         then [] of Crystal::ASTNode
    else                           [node] of Crystal::ASTNode
    end
  end

  # Returns whether *node* declares a type.
  def self.type?(node : Crystal::ASTNode) : Bool
    case node
    when Crystal::VisibilityModifier then type?(node.exp)
    when Crystal::Call               then !record(node).nil?
    when Crystal::ClassDef, Crystal::ModuleDef, Crystal::EnumDef,
         Crystal::Alias, Crystal::AnnotationDef, Crystal::LibDef
      true
    else
      false
    end
  end

  # Returns the name of the struct that *call* declares with `record`, or `nil`
  # if it does something else.
  def self.record(call : Crystal::Call) : Crystal::Path?
    call.args.first?.as?(Crystal::Path) if call.name == RECORD && call.obj.nil?
  end

  # Returns whether *path* declares a type in *scope* by starting with the name
  # of *scope* itself.
  def self.repeats?(path : Crystal::Path, scope : Array(String)) : Bool
    path.names.size > 1 && path.names.first == scope.last?
  end

  # Adds the paths in *type* that depend on the scope to *found*, without the
  # type parameters *variables*. Returns whether *type* consists only of parts
  # that are known to mean the same once these paths are qualified.
  def self.paths(type : Crystal::ASTNode, variables : Array(String), found : Array(Crystal::Path)) : Bool
    case type
    when Crystal::Path
      found << type unless type.global? || variables.includes?(type.names.first)
      true
    when Crystal::Generic
      paths(type.name, variables, found) &&
        type.type_vars.all? { |argument| paths(argument, variables, found) } &&
        (type.named_args || [] of Crystal::NamedArgument).all? { |argument| paths(argument.value, variables, found) }
    when Crystal::Union
      type.types.all? { |member| paths(member, variables, found) }
    when Crystal::ProcNotation
      output = type.output
      (type.inputs || [] of Crystal::ASTNode).all? { |input| paths(input, variables, found) } &&
        (output.nil? || paths(output, variables, found))
    when Crystal::Metaclass
      paths(type.name, variables, found)
    when Crystal::Splat
      paths(type.exp, variables, found)
    when Crystal::NumberLiteral
      true
    else
      false
    end
  end
end
