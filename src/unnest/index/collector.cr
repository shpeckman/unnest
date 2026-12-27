# src/unnest/index/collector.cr

# :nodoc:
#
# Adds the types in an AST to an index, and the names that macros may declare.
struct Unnest::Index::Collector
  # A declaration in the text of a macro. The name may be made by the macro.
  private DECLARATION = /\b(?:class|struct|module|enum|alias|annotation|lib|record)\s+((?:[A-Z]\w*(?:::)?)*)(\{)?/

  # The macro of the standard library that declares a struct.
  private RECORD = "record"

  def initialize(@index : Index)
  end

  def collect(node : Crystal::ASTNode, scope : Array(String), hidden : Bool = false) : Nil
    case node
    when Crystal::Expressions
      node.expressions.each { |child| collect(child, scope) }
    when Crystal::VisibilityModifier
      collect(node.exp, scope, node.modifier.private?)
    when Crystal::ModuleDef
      collect(node.body, declare(node.name, scope, hidden))
    when Crystal::ClassDef
      names = declare(node.name, scope, hidden)
      node.superclass.try { |superclass| inherit(names, superclass, scope) }
      collect(node.body, names)
    when Crystal::Include
      inherit(scope, node.name, scope)
    when Crystal::EnumDef, Crystal::LibDef, Crystal::AnnotationDef
      declare(node.name, scope, hidden)
    when Crystal::Alias
      @index.declare(full(node.name, scope), private: hidden, alias: true)
    when Crystal::Call
      collect_call(node, scope, hidden)
    when Crystal::MacroIf, Crystal::MacroFor
      collect_macro(node, scope)
    end
  end

  # In `A`, `A::B` is the same as `B`.
  private def full(path : Crystal::Path, scope : Array(String)) : Array(String)
    return path.names if path.global?
    scope = scope[0...-1] if Syntax.repeats?(path, scope)
    scope + path.names
  end

  private def declare(path : Crystal::Path, scope : Array(String), hidden : Bool) : Array(String)
    names = full(path, scope)
    @index.declare(names, private: hidden)
    names
  end

  private def inherit(names : Array(String), type : Crystal::ASTNode, scope : Array(String)) : Nil
    type = type.name if type.is_a?(Crystal::Generic)
    type.is_a?(Crystal::Path) ? @index.inherit(names, type, scope) : @index.open(names)
  end

  # A macro called in a type may declare the names that it is given. At the top
  # level, calls such as `describe Foo` are far more common.
  private def collect_call(node : Crystal::Call, scope : Array(String), hidden : Bool) : Nil
    return if node.obj
    if node.name == RECORD && (path = node.args.first?).is_a?(Crystal::Path)
      declare(path, scope, hidden)
    elsif !scope.empty?
      node.args.each do |argument|
        @index.suspect(full(argument, scope), open: false) if argument.is_a?(Crystal::Path)
      end
    end
  end

  # Reads all branches of `{% if %}` as code. Where that fails, only names that
  # follow a keyword are known.
  private def collect_macro(node : Crystal::ASTNode, scope : Array(String)) : Nil
    if (text = text(node)) && (code = parse(text))
      return collect(code, scope)
    end

    node.to_s.scan(DECLARATION) do |match|
      names = match[1].split("::", remove_empty: true)
      if match[2]? || names.empty?
        @index.open(scope)
      else
        (1..names.size).each { |size| @index.suspect(scope + names.first(size), open: true) }
      end
    end
  end

  # Returns the code in *node*, or `nil` if a macro makes parts of it.
  private def text(node : Crystal::ASTNode) : String?
    case node
    when Crystal::Nop          then ""
    when Crystal::MacroLiteral then node.value
    when Crystal::MacroIf      then join([node.then, node.else], "\n")
    when Crystal::Expressions  then join(node.expressions, "")
    end
  end

  private def join(nodes : Array(Crystal::ASTNode), separator : String) : String?
    texts = nodes.map { |node| text(node) || return }
    texts.join(separator)
  end

  private def parse(text : String) : Crystal::ASTNode?
    Syntax.parse(text)
  rescue Error
    nil
  end
end
