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
    # The shard that each folder is in.
    @roots = {} of String => String?
  end

  # Returns the types that code in *file* can refer to: those of its shard and
  # the installed ones. If it is in no shard, returns those in *path*, the folder
  # it was found in, or in the files next to it.
  def index(file : String, path : String) : Index
    folder = File.dirname(File.realpath(file))
    if root = root(folder)
      return @indexes.put_if_absent(root) { build(Files.all(root) + shards(root)) }
    end
    return @indexes.put_if_absent(folder) { build(Files.in(folder)) } unless File.directory?(path)
    # The key differs from that of the files next to a file in the same folder.
    @indexes.put_if_absent(File.join(File.realpath(path), "")) { build(Files.all(path)) }
  end

  private def build(files : Array(String)) : Index
    index = Index.new(Project.standard)
    files.each { |file| Project.add(index, file) }
    index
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
    @roots.put_if_absent(folder) do
      next folder if File.file?(File.join(folder, MANIFEST))
      parent = File.dirname(folder)
      root(parent) unless parent == folder
    end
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
