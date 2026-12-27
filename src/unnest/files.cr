# src/unnest/files.cr

# :nodoc:
#
# Finds the Crystal files that the user names.
module Unnest::Files
  # Yields *path* if it is a file, otherwise the Crystal files in the folder and
  # the folders below it, without hidden ones and installed shards.
  def self.each(path : String, &block : String ->) : Nil
    File.directory?(path) ? walk(path, &block) : block.call(path)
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
      elsif info.file? && name.ends_with?(".cr")
        block.call(path)
      end
    end
  end
end
