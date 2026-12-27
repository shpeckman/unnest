# spec/index_spec.cr

require "./spec_helper"

private UNKNOWN   = Unnest::Index::Problem::Unknown
private AMBIGUOUS = Unnest::Index::Problem::Ambiguous
private PRIVATE   = Unnest::Index::Problem::Private

describe Unnest::Index do
  # Each finds the name `X` in the scope `A::B`.
  {
    {"the scope", "module A::B; class X; end; end; class X; end", ["A", "B"]},
    {"the scope around it", "module A; class X; end; end; class X; end", ["A"]},
    {"the top level", "class X; end", [] of String},
    {"nothing", "class Y; end", UNKNOWN},
    {"an included module", "module M; class X; end; end; module A::B; include M; end; class X; end", ["M"]},
    {"a module that an included one includes",
     "module M; class X; end; end; module N; include M; end; module A::B; include N; end", ["M"]},
    {"the superclass of the scope", "class P; class X; end; end; module A; class B < P; end; end; class X; end", ["P"]},
    {"an unknown included module", "module A::B; include M; end; class X; end", AMBIGUOUS},
    {"an included alias", "module M; end; alias L = M; module A::B; include L; end; class X; end", AMBIGUOUS},
    {"modules that include each other",
     "module M; include N; end; module N; include M; end; module A::B; include M; end; class X; end", [] of String},
    {"a private type", "module A; private class X; end; end; class X; end", PRIVATE},
    {"a private type at the top level", "private class X; end", [] of String},
    {"a record", "module A; record X, y : Int32; end; class X; end", ["A"]},
    {"an argument of a macro", "module A; make X; end; class X; end", AMBIGUOUS},
    {"an argument at the top level", "describe A do; end; class X; end", [] of String},
    {"a macro condition", "{% if flag?(:a) %} module A; class X; end; end {% else %} class X; end {% end %}", ["A"]},
    {"a macro loop", "module A; {% for a in [1] %} class X; {{a}}; end {% end %}; end; class X; end", AMBIGUOUS},
    {"names made by a macro", "module A; {% for a in [1] %} class {{a}}; end {% end %}; end; class X; end", AMBIGUOUS},
    {"names joined by a macro", "module A; {% for a in [1] %} class Y{{a}}; end {% end %}; end; class X; end", AMBIGUOUS},
    {"a module opened by a macro", "{% for a in [1] %} module A; {{a}}; end {% end %}; class X; end", AMBIGUOUS},
  }.each do |place, source, expected|
    it "finds names in #{place}" do
      Unnest::Index.new.add(source).locate("X", ["A", "B"]).should eq(expected)
    end
  end

  it "finds the scope by its own name" do
    Unnest::Index.new.add("module A::B; end; class B; end").locate("B", ["A", "B"]).should eq(["A"])
  end

  it "reads a name that repeats the scope as the scope" do
    Unnest::Index.new.add("module A; class A::X; end; end").locate("X", ["A"]).should eq(["A"])
  end

  it "leaves out the type being defined" do
    index = Unnest::Index.new.add("module A; class X; end; end; class X; end")
    index.locate("X", ["A"], except: ["A", "X"]).should eq([] of String)
  end

  it "combines its types with those of the base" do
    base = Unnest::Index.new.add("module M; class X; end; end; module A; class Y; end; end")
    index = Unnest::Index.new(base).add("module A; include M; end")
    index.locate("X", ["A"]).should eq(["M"])
    index.locate("Y", ["A"]).should eq(["A"])
  end
end
