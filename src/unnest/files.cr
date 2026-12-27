# src/unnest/files.cr

# :nodoc:
#
# Finds Crystal files.
module Unnest::Files
  private EXTENSION = ".cr"

  # Yields *path* if it is a file, otherwise the Crystal files in the folder and
  # the folders below it, without hidden ones and installed shards.
  def self.each(path : String, &block : String ->) : Nil
    File.directory?(path) ? walk(path, &block) : block.call(path)
  end

  # Returns the files that `.each` yields.
  def self.all(path : String) : Array(String)
    files = [] of String
    each(path) { |file| files << file }
    files
  end

  # Returns the Crystal files in *folder*, without those in folders below it.
  def self.in(folder : String) : Array(String)
    names = Dir.children(folder).select!(&.ends_with?(EXTENSION)).sort!
    names.map { |name| File.join(folder, name) }.select! { |path| File.file?(path) }
  end

  private def self.walk(folder : String, &block : String ->) : Nil
    names = Dir.children(folder).sort!
    shard = names.includes?("shard.yml")
    names.each do |name|
      next if name.starts_with?('.') || (shard && name == "lib")
      path = File.join(folder, name)
      info = File.info?(path, follow_symlinks: false) || next
      if info.directory?
        walk(path, &block)
      elsif info.file? && name.ends_with?(EXTENSION)
        block.call(path)
      end
    end
  end
end
