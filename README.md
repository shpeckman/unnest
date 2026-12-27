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

On x86_64 Linux, this installs the latest release to `~/.local/bin/unnest`:

```sh
curl -fsSL https://github.com/shpeckman/unnest/releases/latest/download/install.sh | sh
```

To update, run it with `--force`, which replaces the installed version:

```sh
curl -fsSL https://github.com/shpeckman/unnest/releases/latest/download/install.sh | sh -s -- --force
```

To install elsewhere, add `--prefix /opt/unnest` after `sh -s --`, also when you update. The program needs glibc, PCRE2,
the Boehm GC and `libgcc_s`. It asks the installed `crystal` where the standard library is; without it, types of the
standard library count as unknown.

### From source

Needs Crystal and shards.

```sh
make                            # builds bin/unnest
make install                    # installs ~/.local/bin/unnest
make install PREFIX=/opt/unnest # installs /opt/unnest/bin/unnest
make uninstall                  # same PREFIX
```

`packager build` writes the release archives to `dist/`, made with [Packager](https://github.com/shpeckman/Packager).

## Usage

```sh
unnest src/                   # rewrites files in place and prints their paths
unnest --check src/           # lists files to rewrite; exits with 1 if any
unnest --diff src/            # shows the changes without writing them
unnest --verbose --check src/ # also tells why modules stay that hold more than types
```

`--diff` needs the `diff` program. Its output works with `git apply` and `patch -p1`. With `--check` as well, `unnest`
shows the changes and exits with 1 if there are any.

### Commit

In the folder of a shard, this does the whole job in any shell:

```sh
unnest --commit                        # flattens src and spec, runs the specs and commits
unnest --commit --branch flat src/a.cr # on a new branch flat, only this file
unnest --commit --no-spec              # does not run the specs
```

On `main` or `master`, it starts the branch `refactor/unnest` first. On any other branch, it stays there, unless you name
a new one. It never merges or pushes. It refuses to start with uncommitted changes or missing dependencies, and writes
nothing if a file cannot be rewritten. If the specs fail, it exits with 1 and leaves the changes uncommitted.

Do not run the specs of another project at the same time: Crystal builds all of them to the same temporary file.

### Details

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
Crystal. For a file outside of a project, it reads the folder you named, or the files next to the file you named.

## What stays nested

A module stays as it is if it

- is empty, or holds anything but type definitions, such as constants, methods, `include` or macro calls
  other than `record`,
- holds a type whose superclass takes more than type names, as in `class A < B(typeof(x))`,
- has type parameters, a doc comment, or a comment on its first or last line.

It also stays if a name to qualify is declared nowhere, is private, or may be declared by a macro, or if a part of its own
name may mean a type from an included module or a superclass. `unnest` reports these modules to standard error:

```
unnest: src/a.cr:2: module UTCP stays: Base is not declared anywhere
```

With `--verbose`, it also reports modules with types in them that stay for the reasons in the list above, with the first
constant, method and so on:

```
unnest: src/utcp.cr:4: module UTCP stays: it holds the constant VERSION
```

Two cases go unnoticed, so review the changes and compile the project:

- A macro call declares a type that is not among its arguments, and a type outside has the same name. The superclass is
  then the one outside, and the code still compiles.
- A type is declared after its name is used as a superclass. The name meant a type outside then, but gets qualified, which
  fails to compile.
