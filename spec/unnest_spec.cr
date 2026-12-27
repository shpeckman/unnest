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
    "macro calls"        => "module A\n  record B, x : Int32\nend\n",
    "aliases"            => "module A\n  alias B = Int32\nend\n",
    "superclasses"       => "module A\n  class B < C\n  end\nend\n",
    "enum base types"    => "module A\n  enum B : C\n    X\n  end\nend\n",
    "annotations"        => "module A\n  @[C]\n  class B\n  end\nend\n",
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

  it "fails on missing files and without arguments" do
    error = IO::Memory.new
    Unnest::CLI.run(["missing.cr"], error, error).should eq(2)
    Unnest::CLI.run([] of String, error, error).should eq(2)
  end
end
