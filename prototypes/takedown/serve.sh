#!/bin/sh
# Puts the page and the shared rules in one temporary folder and serves it.
here=$(cd "$(dirname "$0")" && pwd); out=$(mktemp -d)
cp "$here"/*.html "$here"/*.css "$here"/*.js "$here"/../../scripts/breach/engine.mjs "$here"/../../scripts/breach/takedown.mjs "$out"
cd "$out" && python3 -m http.server 8080
