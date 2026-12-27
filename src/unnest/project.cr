# src/unnest/project.cr

require "./files"
require "./index"

# :nodoc:
#
# Indexes the types that code in a file or folder can refer to.
class Unnest::Project
  private MANIFEST = "shard.yml"
  private SHARDS   = "lib"

  # Returns the types of Crystal's standard library, none if Crystal is not
  # installed.
  class_getter standard : Index do
    index = Index.new
    standard_folders.each { |folder| Files.each(folder) { |file| add(index, file) } }
    index
  end

  def initialize
    @indexes = {} of String => Index
  end

  # Returns the types that code in *path* can refer to: those of its shard and
  # the installed ones, or of its folder if it is in no shard.
  def index(path : String) : Index
    path = File.realpath(path)
    folder = File.directory?(path) ? path : File.dirname(path)
    root = root(folder)
    # Files in no shard only see their neighbors: the folder may be huge.
    key = root || path
    @indexes.put_if_absent(key) do
      index = Index.new(Project.standard)
      files = root || folder == path ? Files.all(key) : Files.in(folder)
      files.concat(shards(root)) if root
      files.each { |file| Project.add(index, file) }
      index
    end
  end

  # Adds the types in *file*. Folders hold templates and broken examples too,
  # which declare nothing.
  protected def self.add(index : Index, file : String) : Nil
    index.add(File.read(file))
  rescue IO::Error | Error
  end

  private def self.standard_folders : Array(String)
    output = IO::Memory.new
    status = Process.run("crystal", {"env", "CRYSTAL_PATH"}, output: output)
    return [] of String unless status.success?
    output.to_s.chomp.split(Process::PATH_DELIMITER).select { |path| Path[path].absolute? && File.directory?(path) }
  rescue IO::Error
    [] of String
  end

  private def root(folder : String) : String?
    [Path[folder], *Path[folder].parents.reverse].find { |path| File.file?(path / MANIFEST) }.try(&.to_s)
  end

  # Returns the files of the shards installed in *root*. Shards with a local
  # path are symbolic links.
  private def shards(root : String) : Array(String)
    folder = File.join(root, SHARDS)
    return [] of String unless File.directory?(folder)
    Dir.children(folder).sort!.flat_map do |name|
      source = File.join(folder, name, "src")
      File.directory?(source) ? Files.all(source) : [] of String
    end
  end
end
