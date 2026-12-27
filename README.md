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

## Names

Superclasses, enum base types and annotations are looked up outside of the type, so `unnest` qualifies them:

```crystal
module UTCP
  class Child < Base
  end
end
```

becomes

```crystal
class UTCP::Child < UTCP::Base
end
```

if `Base` is in `UTCP`, and `class UTCP::Child < Base` if it is at the top level. To find out, `unnest` reads the files of
the project (the folder with `shard.yml`), the shards in its `lib` folder and the standard library of the installed
Crystal. For a file outside of a project, it reads the files in the same folder instead.

## What stays nested

A module stays as it is if it

- is empty, or holds anything but type definitions, such as constants, methods, macro calls or `include`,
- holds a type whose superclass is more than a type name, such as `typeof(...)`,
- has type parameters, a doc comment, or a comment on its first or last line.

It also stays if a name to qualify is declared nowhere, is private, or may be declared by a macro. `unnest` reports these
modules to standard error:

```
unnest: src/a.cr:1: module UTCP stays: Base is not declared anywhere
```

A macro that makes up a type name from nothing in its call is not noticed. Compile the project after rewriting it.
