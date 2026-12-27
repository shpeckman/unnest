# src/main.cr

require "./unnest/cli"

exit Unnest::CLI.run(ARGV, STDOUT, STDERR)
