#!/bin/sh
# Copies the Claude Code mod into the helper's resources, where `phoneio install` finds it.
# Usage: embed-mod.sh <mod folder> <destination folder>
set -eu

mod=$1
destination=$2

mkdir -p "$destination"
rsync -a --delete \
  --exclude '.claude-plugin/types' \
  --exclude 'tests' \
  --exclude 'tsconfig.json' \
  --exclude '.DS_Store' \
  "$mod/" "$destination/"
