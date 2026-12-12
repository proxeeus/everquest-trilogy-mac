#!/bin/bash
# Write every change made in daisy/ to patches/daisy-eq.patch, new files included
cd "$(dirname "$0")/../daisy" && git add -N . && git diff > ../patches/daisy-eq.patch && git diff --stat | tail -1
