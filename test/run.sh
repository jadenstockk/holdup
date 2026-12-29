#!/bin/bash
# Runs every suite at the same time. Each has its own service, folders and mock AI, and changes nothing real.
cd "$(dirname "$0")"; O=$(mktemp -d); N=0
for s in requests settings sessions holiday apple meter; do ./$s.sh > $O/$s 2>&1 & P="$P $!:$s"; done
for p in $P; do wait ${p%%:*} || N=1; grep -v Terminated $O/${p##*:}; done
rm -rf $O; [ $N = 0 ] && echo ALL PASSED || { echo SOME FAILED; exit 1; }
