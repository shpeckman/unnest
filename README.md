# unnest

Rewrites Crystal types nested in modules to types named by their full path:

```crystal
module UTCP
  struct CallTemplate
    # ...
  end
end
```

becomes

```crystal
struct UTCP::CallTemplate
  # ...
end
```

## Install

Needs Crystal and shards.

```sh
make install                 # installs ~/.local/bin/unnest
make install PREFIX=/opt/unnest
make uninstall               # same PREFIX
```

## Usage

```sh
unnest src/         # rewrites files in place and prints their paths
unnest --check src/ # lists files to rewrite; exits with 1 if any
```

The exit status is 2 on errors. In a folder, `unnest` skips hidden files and the `lib` folder of a shard. Files that it
rewrites also get the style of `crystal tool format`.

## What stays nested

A module stays as it is if it

- holds anything but classes, structs, modules and enums, such as constants, methods, macro calls or aliases,
- holds a type with a superclass, enum base type or annotation, which may mean another type outside of the module
  (`@[Flags]` and names that start with `::` are fine),
- has type parameters, a doc comment, or a comment on its first or last line.
