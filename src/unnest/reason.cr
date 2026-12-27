# src/unnest/reason.cr

# Why a module cannot be removed.
enum Unnest::Reason
  # A name in it is declared nowhere.
  Unknown
  # Macros or unknown types may declare a name in it.
  Ambiguous
  # A name in it refers to a type that is private in its namespace.
  Private
  # A name in it or a part of its own may mean one that a namespace inherits.
  Inherited

  # It has a doc comment.
  Documented
  # It has type parameters.
  Generic
  # Its first or last line holds more than the module.
  SharedLine
  Constant
  Method
  Macro
  Call
  Include
  Extend
  # It holds code in `{% %}` or `{{ }}`.
  MacroCode
  # It holds a type whose name starts with `::`.
  Global
  # It holds a type whose path starts with the name of the module.
  Repeated
  # It holds a type whose superclass takes code, such as `typeof(x)`.
  Superclass
  # It holds other code.
  Code

  # Returns whether the module only stays because of what a name in it means.
  # Otherwise, it holds something that has no place outside of a module.
  def name? : Bool
    self <= Inherited
  end

  # Writes the reason for a module with *subject*, the name of what keeps it.
  def describe(io : IO, subject : String) : Nil
    case self
    in .unknown?     then io << subject << " is not declared anywhere"
    in .ambiguous?   then io << "a macro or an unknown type may declare " << subject
    in .private?     then io << subject << " is private"
    in .inherited?   then io << subject << " may mean a type from an included module or a superclass"
    in .documented?  then io << "it has a doc comment"
    in .generic?     then io << "it has type parameters"
    in .shared_line? then io << "its first or last line holds a comment or other code"
    in .constant?    then io << "it holds the constant " << subject
    in .method?      then io << "it holds the method " << subject
    in .macro?       then io << "it holds the macro " << subject
    in .call?        then io << "it calls " << subject
    in .include?     then io << "it includes " << subject
    in .extend?      then io << "it extends " << subject
    in .macro_code?  then io << "it holds macro code"
    in .global?      then io << "it holds ::" << subject << ", which is outside of it"
    in .repeated?    then io << "it holds " << subject << ", which repeats its name"
    in .superclass?  then io << "the superclass of " << subject << " takes more than type names"
    in .code?        then io << "it holds code other than types"
    end
  end
end
