#!/bin/zsh
# scenario.sh <name> <binary: old|new> <fixture env (space separated)> <steps> [extra args]
# Runs one scripted scenario against disposable TabFixture windows: the Debug build of this checkout
# ("new"), or a Debug build of another revision in DerivedData/Multisway-Old ("old"). Quit the installed
# Multisway first; never run two copies at once. Output goes to $sp/runs.
sp=${MULTISWAY_SCRATCH:-$TMPDIR/multisway-runs}
mkdir -p $sp/runs
[[ -x $sp/fixture/TabFixture ]] || { mkdir -p $sp/fixture && xcrun swiftc -swift-version 5 "${0:A:h}/main.swift" -o $sp/fixture/TabFixture; }
name=$1; which=$2; fenv=$3; steps=$4; shift 4
if [[ $which == old ]]; then bin=~/Library/Developer/Xcode/DerivedData/Multisway-Old/Build/Products/Debug/Multisway.app/Contents/MacOS/Multisway
else bin=~/Library/Developer/Xcode/DerivedData/Multisway-Local/Build/Products/Debug/Multisway.app/Contents/MacOS/Multisway; fi
pkill -f $sp/fixture/TabFixture; sleep 0.4
pgrep -x Multisway >/dev/null && { echo "a Multisway is running; stop"; exit 1; }
env ${=fenv} $sp/fixture/TabFixture > /dev/null 2>$sp/runs/$name-$which.fix &
sleep 1.5; p1=$(pgrep -f $sp/fixture/TabFixture | head -1)
cd ~ && timeout 55 $bin -MultiswayDebugCommands "$steps" -MultiswayDebugPID $p1 -MultiswayDebugNoPersist YES -stackStyle tabBar "$@" > $sp/runs/$name-$which.txt 2>&1
echo "exit $? ($name $which)"
pkill -f $sp/fixture/TabFixture
grep -E "^(CMD|FRAME|PANEL|SEAM|PRESS|DIVIDER)" $sp/runs/$name-$which.txt | grep -v "CMD.*snaptitle" | sed -E 's/ pid=[0-9]+//'
