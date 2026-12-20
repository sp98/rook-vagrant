# Source this from host-side helper scripts: exports every setting from
# config.yaml (see config.rb for the list) and cds to the project root so
# `vagrant` commands work from anywhere.
eval "$(ruby "$(dirname "${BASH_SOURCE[0]}")/config.rb")"
cd "$PROJECT_DIR"
