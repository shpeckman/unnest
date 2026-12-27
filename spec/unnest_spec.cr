# spec/unnest_spec.cr

require "./spec_helper"

describe Unnest do
  it "names a type by its full path" do
    expect_rewrite <<-BEFORE, <<-AFTER
      module UTCP
        struct CallTemplate
          # ...
        end
      end

      BEFORE
      struct UTCP::CallTemplate
        # ...
      end

      AFTER
  end

  it "joins nested modules" do
    expect_rewrite "module A\n  module B\n    class C\n    end\n  end\nend\n", "class A::B::C\nend\n"
  end

  it "rewrites every type, and keeps comments, visibility and flags" do
    expect_rewrite <<-BEFORE, <<-AFTER
      # a.cr

      module A
        # First.
        class B(T)
          class Inner < B(Int32)
          end
        end

        private struct C # trailing
        end

        @[Flags]
        enum D
          X
        end

        module Helpers
          def self.x
          end
        end
        # last
      end

      BEFORE
      # a.cr

      # First.
      class A::B(T)
        class Inner < B(Int32)
        end
      end

      private struct A::C # trailing
      end

      @[Flags]
      enum A::D
        X
      end

      module A::Helpers
        def self.x
        end
      end
      # last

      AFTER
  end

  it "keeps the values of multiline literals" do
    expect_rewrite(
      "module A\n  class B\n    X = <<-T\n      é\n        b\n      T\n    Y = \"a\n      b\"\n  end\nend\n",
      "class A::B\n  X = <<-T\n      é\n        b\n      T\n  Y = \"a\n      b\"\nend\n")
  end

  it "counts columns in characters" do
    expect_rewrite "module A\n  class É; end; class B; end\nend\n", "class A::É; end\n\nclass A::B; end\n"
  end

  {
    "constants"          => "module A\n  X = 1\n\n  class B\n  end\nend\n",
    "methods"            => "module A\n  def self.x\n  end\nend\n",
    "macro calls"        => "module A\n  make B, x : Int32\nend\n",
    "unknown superclass" => "module A\n  class B < C\n  end\nend\n",
    "unknown enum base"  => "module A\n  enum B : C\n    X\n  end\nend\n",
    "unknown annotation" => "module A\n  @[C]\n  class B\n  end\nend\n",
    "global names"       => "module A\n  class ::B\n  end\nend\n",
    "type parameters"    => "module A(T)\n  class B\n  end\nend\n",
    "a doc comment"      => "# Doc.\nmodule A\n  class B\n  end\nend\n",
    "a trailing comment" => "module A # x\n  class B\n  end\nend\n",
    "nothing"            => "module A\nend\n",
  }.each do |content, source|
    it "keeps modules with #{content}" do
      expect_unchanged source
    end
  end

  it "moves types with a global superclass" do
    expect_rewrite "module A\n  class B < ::C\n  end\nend\n", "class A::B < ::C\nend\n"
  end

  it "qualifies superclasses, enum base types and annotations" do
    expect_rewrite <<-BEFORE, <<-AFTER
      class Top
      end

      module A
        alias Number = UInt8

        annotation Note
        end

        class Base(T, U)
        end

        class Item
        end

        @[Note(Item)]
        class Child(T) < Base(T, Item | Array(Item) | Top)
        end

        enum Kind : Number
          X
        end

        class Other < Top
        end
      end

      class Array(T)
      end

      BEFORE
      class Top
      end

      alias A::Number = UInt8

      annotation A::Note
      end

      class A::Base(T, U)
      end

      class A::Item
      end

      @[A::Note(Item)]
      class A::Child(T) < A::Base(T, A::Item | Array(A::Item) | Top)
      end

      enum A::Kind : A::Number
        X
      end

      class A::Other < Top
      end

      class Array(T)
      end

      AFTER
  end

  it "moves records" do
    expect_rewrite <<-BEFORE, <<-AFTER
      module A
        # A point.
        record Point, x : Int32, y : Item = Item.new do
          def twice
            x * 2
          end
        end

        private record(Item)
      end

      BEFORE
      # A point.
      record A::Point, x : Int32, y : Item = Item.new do
        def twice
          x * 2
        end
      end

      private record(A::Item)

      AFTER
  end

  it "keeps a module with a global record" do
    expect_unchanged "module A\n  record ::B\nend\n"
  end

  it "moves libraries" do
    expect_rewrite "module A\n  @[Link(\"m\")]\n  lib B\n  end\nend\n\nannotation Link\nend\n",
      "@[Link(\"m\")]\nlib A::B\nend\n\nannotation Link\nend\n"
  end

  it "takes a superclass with the name of the type from outside" do
    expect_rewrite "module A\n  class E < E\n  end\nend\n\nclass E\nend\n", "class A::E < E\nend\n\nclass E\nend\n"
  end

  it "reports modules that stay because of a name" do
    source = "module A\n  module B\n    class C < D::E\n    end\n  end\nend\n"
    kept = [] of Unnest::Kept
    Unnest.rewrite(source) { |it| kept << it }.should eq("module A::B\n  class C < D::E\n  end\nend\n")
    kept.map(&.to_s).should eq(["module A::B stays: D::E is not declared anywhere"])
    kept.first.line.should eq(3)
  end

  {
    "a part of its name is included"        => "module A::B\n  class C\n  end\nend\n\nmodule A\n  include M\nend\n\nmodule M\n  X = 1\n\n  module B\n  end\nend\n",
    "its name is included at the top level" => "module A\n  class C\n  end\nend\n\ninclude M\n\nmodule M\n  X = 1\n\n  module A\n  end\nend\n",
    "a part of a name in it is included"    => "module A\n  class B::C\n  end\nend\n\nmodule A\n  include M\nend\n\nmodule M\n  X = 1\n\n  module B\n  end\nend\n",
    "a part of its name is in a superclass" => "module A::B\n  class C\n  end\nend\n\nclass A < P\nend\n\nclass P\n  module B\n  end\nend\n",
  }.each do |reason, source|
    it "keeps a module if #{reason}" do
      kept = [] of Unnest::Kept
      Unnest.rewrite(source) { |it| kept << it }.should eq(source)
      kept.map(&.reason).select(&.name?).should eq([Unnest::Reason::Inherited])
    end
  end

  # Each is a module `A` and what is said about it.
  {
    "# Doc.\nmodule A\n  class B\n  end\nend"                   => {2, "it has a doc comment"},
    "module A(T)\n  class B\n  end\nend"                        => {1, "it has type parameters"},
    "module A # x\n  class B\n  end\nend"                       => {1, "its first or last line holds a comment or other code"},
    "module A\n  class B\n  end\n  X = 1\nend"                  => {4, "it holds the constant X"},
    "module A\n  class B\n  end\n  X : Int32 = 1\nend"          => {4, "it holds the constant X"},
    "module A\n  class B\n  end\n  private X = 1\nend"          => {4, "it holds the constant X"},
    "module A\n  class B\n  end\n  def x\n  end\nend"           => {4, "it holds the method x"},
    "module A\n  class B\n  end\n  def self.x\n  end\nend"      => {4, "it holds the method self.x"},
    "module A\n  class B\n  end\n  macro x\n  end\nend"         => {4, "it holds the macro x"},
    "module A\n  class B\n  end\n  make C\nend"                 => {4, "it calls make"},
    "module A\n  class B\n  end\n  include C\nend"              => {4, "it includes C"},
    "module A\n  class B\n  end\n  extend self\nend"            => {4, "it extends self"},
    "module A\n  class B\n  end\n  {% if true %}{% end %}\nend" => {4, "it holds macro code"},
    "module A\n  class ::B\n  end\nend"                         => {2, "it holds ::B, which is outside of it"},
    "module A\n  class A::B\n  end\nend"                        => {2, "it holds A::B, which repeats its name"},
    "module A\n  class B < C(typeof(1))\n  end\nend"            => {2, "the superclass of B takes more than type names"},
    "module A\n  class B\n  end\n  @@x = 1\nend"                => {4, "it holds code other than types"},
  }.each do |source, (line, reason)|
    it "tells that #{reason} (line #{line}): #{source.lines.last(2).first.strip}" do
      kept = [] of Unnest::Kept
      Unnest.rewrite(source) { |it| kept << it }.should eq(source)
      kept.map { |it| {it.line, it.to_s} }.should eq([{line, "module A stays: #{reason}"}])
    end
  end

  it "tells the first reason of each kind, and leaves names out" do
    source = "module A\n  X = 1\n  Y = 2\n\n  def x\n  end\n\n  class B < Missing\n  end\nend\n"
    kept = [] of Unnest::Kept
    Unnest.rewrite(source) { |it| kept << it }
    kept.map { |it| {it.reason, it.subject} }.should eq([{Unnest::Reason::Constant, "X"}, {Unnest::Reason::Method, "x"}])
  end

  it "tells nothing about modules without types" do
    source = "# Doc.\nmodule A\n  X = 1\n\n  def self.x\n  end\nend\n\nmodule B\nend\n"
    Unnest.rewrite(source) { |it| fail it.to_s }.should eq(source)
  end

  it "keeps a module with a type that repeats its name" do
    expect_unchanged "module A\n  class A::B\n  end\nend\n"
  end

  it "leaves unformatted files without nested types alone" do
    expect_unchanged "x  =  1"
    expect_unchanged ""
  end

  it "raises on invalid code" do
    expect_raises(Unnest::Error, "syntax error at 1:") { Unnest.rewrite("module") }
  end
end

describe Unnest::CLI do
  it "checks and rewrites the files in a folder" do
    with_folder do |folder|
      path = File.join(folder, "a.cr")
      skipped = File.join(folder, "lib", "b.cr")
      nested = "module A\n  class B\n  end\nend\n"
      Dir.mkdir(File.dirname(skipped))
      File.write(File.join(folder, "shard.yml"), "")
      File.write(path, nested)
      File.write(skipped, nested)

      output = IO::Memory.new
      Unnest::CLI.run(["--check", folder], output, output).should eq(1)
      output.to_s.should eq("#{path}\n")
      File.read(path).should eq(nested)

      Unnest::CLI.run([folder], output, output).should eq(0)
      File.read(path).should eq("class A::B\nend\n")
      File.read(skipped).should eq(nested)
      Unnest::CLI.run(["--check", folder], output, output).should eq(0)
    end
  end

  it "shows the changes without writing them" do
    with_folder do |folder|
      path = File.join(folder, "a.cr")
      nested = "module A\n  class B\n  end\nend"
      File.write(path, nested)
      diff = <<-DIFF
        --- a#{path}
        +++ b#{path}
        @@ -1,4 +1,2 @@
        -module A
        -  class B
        -  end
        -end
        \\ No newline at end of file
        +class A::B
        +end

        DIFF

      {["--diff"] => 0, ["--diff", "--check"] => 1}.each do |options, status|
        output = IO::Memory.new
        error = IO::Memory.new
        Unnest::CLI.run([*options, folder], output, error).should eq(status)
        output.to_s.should eq(diff)
        error.to_s.should be_empty
        File.read(path).should eq(nested)
      end
    end
  end

  it "shows nothing if nothing changes" do
    with_folder do |folder|
      File.write(File.join(folder, "a.cr"), "class A::B\nend\n")
      output = IO::Memory.new
      Unnest::CLI.run(["--diff", "--check", folder], output, output).should eq(0)
      output.to_s.should be_empty
    end
  end

  it "looks names up in the project, its shards and the standard library" do
    with_folder do |folder|
      shard = File.join(folder, "shard", "src")
      Dir.mkdir_p(shard)
      File.write(File.join(shard, "a.cr"), "module A\n  class FromShard\n  end\nend\n")

      project = File.join(folder, "project")
      Dir.mkdir_p(File.join(project, "lib"))
      File.symlink(File.join(folder, "shard"), File.join(project, "lib", "shard"))
      File.write(File.join(project, "shard.yml"), "")
      File.write(File.join(project, "broken.cr"), "module")
      File.write(File.join(project, "base.cr"), "module A\n  X = 1\n\n  class Base\n  end\nend\n")
      path = File.join(project, "child.cr")
      File.write(path, <<-CODE)
        module A
          class B < Base
          end

          class C < FromShard
          end

          class D < Exception
          end
        end
        CODE

      error = IO::Memory.new
      Unnest::CLI.run([path], IO::Memory.new, error).should eq(0)
      error.to_s.should be_empty
      File.read(path).should eq(<<-CODE)
        class A::B < A::Base
        end

        class A::C < A::FromShard
        end

        class A::D < Exception
        end

        CODE
    end
  end

  it "looks names up in the shard of each file" do
    with_folder do |folder|
      {"one" => "", "two" => "module A\n  class Exception\n  end\nend\n"}.each do |name, types|
        Dir.mkdir(File.join(folder, name))
        File.write(File.join(folder, name, "shard.yml"), "")
        File.write(File.join(folder, name, "types.cr"), types)
        File.write(File.join(folder, name, "child.cr"), "module A\n  class B < Exception\n  end\nend\n")
      end
      Unnest::CLI.run([folder], IO::Memory.new, IO::Memory.new).should eq(0)
      File.read(File.join(folder, "one", "child.cr")).should eq("class A::B < Exception\nend\n")
      File.read(File.join(folder, "two", "child.cr")).should eq("class A::B < A::Exception\nend\n")
    end
  end

  it "reports modules that stay to standard error" do
    with_folder do |folder|
      path = File.join(folder, "a.cr")
      File.write(path, "module A\n  class B < Missing\n  end\nend\n")
      output = IO::Memory.new
      error = IO::Memory.new
      Unnest::CLI.run([path], output, error).should eq(0)
      output.to_s.should be_empty
      error.to_s.should eq("unnest: #{path}:2: module A stays: Missing is not declared anywhere\n")
    end
  end

  it "tells about modules that hold more than types with --verbose" do
    with_folder do |folder|
      path = File.join(folder, "a.cr")
      File.write(path, "module A\n  X = 1\n\n  class B\n  end\nend\n")
      {[] of String => "", ["--verbose"] => "unnest: #{path}:2: module A stays: it holds the constant X\n"}.each do |options, text|
        error = IO::Memory.new
        Unnest::CLI.run([*options, "--check", path], error, error).should eq(0)
        error.to_s.should eq(text)
      end
    end
  end

  it "fails on missing files and without arguments" do
    error = IO::Memory.new
    Unnest::CLI.run(["missing.cr"], error, error).should eq(2)
    Unnest::CLI.run([] of String, error, error).should eq(2)
  end
end
