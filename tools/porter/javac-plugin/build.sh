#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
#
# Builds the flint.jtree javac plugin and driver with the pinned Temurin javac (no Maven or Gradle).
#
#   tools/porter/javac-plugin/build.sh [JDK] [OUT]
#
# JDK defaults to ~/.flint/cache/api/temurin-jdk-21.0.13+9, OUT to .flint/jtree-plugin; the jar is OUT/jtree.jar.
# Use it as a plugin (javac -cp OUT/jtree.jar -Xplugin:"FlintJtree out=DIR root=DIR" -Xjcov ...) or through the
# driver (java -cp OUT/jtree.jar flint.jtree.Main ..., see tools/porter/jtree_corpus.py).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
jdk=${1:-$HOME/.flint/cache/api/temurin-jdk-21.0.13+9}
out=${2:-$(cd "$here/../../.." && pwd)/.flint/jtree-plugin}
"$jdk/bin/javac" -version 2>&1 | grep -q '^javac 21\.0\.13$' || { echo "error: $jdk is not javac 21.0.13" >&2; exit 2; }
rm -rf "$out/classes"
mkdir -p "$out/classes/META-INF/services"
"$jdk/bin/javac" --release 21 -Xlint:all -Werror -encoding UTF-8 -d "$out/classes" "$here"/src/flint/jtree/*.java
cp "$here/src/META-INF/services/com.sun.source.util.Plugin" "$out/classes/META-INF/services/"
rm -f "$out/jtree.jar"
# a fixed timestamp keeps the jar reproducible
"$jdk/bin/jar" --create --date=2026-01-01T00:00:00Z --file "$out/jtree.jar" -C "$out/classes" .
echo "$out/jtree.jar"
