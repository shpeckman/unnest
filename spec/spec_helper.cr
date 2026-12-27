# spec/spec_helper.cr

require "spec"
require "file_utils"
require "../src/unnest/cli"

# Expects *source* to be rewritten as *expected*, and *expected* to stay as it is.
def expect_rewrite(source : String, expected : String, file = __FILE__, line = __LINE__) : Nil
  Unnest.rewrite(source).should eq(expected), file: file, line: line
  Unnest.rewrite(expected).should eq(expected), file: file, line: line
end

# Expects *source* to stay as it is.
def expect_unchanged(source : String, file = __FILE__, line = __LINE__) : Nil
  Unnest.rewrite(source).should eq(source), file: file, line: line
end

# Yields a new folder that is deleted afterwards.
def with_folder(&) : Nil
  folder = File.tempname("unnest")
  Dir.mkdir(folder)
  begin
    yield folder
  ensure
    FileUtils.rm_rf(folder)
  end
end
