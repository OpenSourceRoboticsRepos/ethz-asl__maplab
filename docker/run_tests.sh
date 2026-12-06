#!/bin/bash
# Build and run the gtest unit tests of a few core maplab packages (inside the demo image).
# Usage: run_tests.sh [pkg ...]   (default: map_resources depth_integration: the 2.0 resource system incl. point-cloud/LiDAR resources and point-cloud integration)
PKGS=${*:-map_resources depth_integration}
cd /usr/home/ws
PORT=$(echo "$ROS_MASTER_URI" | sed -E 's|.*:([0-9]+).*|\1|')
roscore -p "$PORT" > /tmp/roscore.log 2>&1 &
catkin build --no-status --no-deps -j3 $PKGS --catkin-make-args tests > /tmp/tests_build.log 2>&1 \
  || { tail -40 /tmp/tests_build.log; echo "[tests] RESULT: FAIL (build)"; exit 1; }
catkin build --no-status --no-deps -j3 $PKGS --catkin-make-args run_tests > /tmp/tests_run.log 2>&1
catkin_test_results --verbose build 2>/dev/null | grep -E -A6 "^ *- |failure message|<failure" | head -40
for p in $PKGS; do
  echo "[tests] $p: $(catkin_test_results build/$p | tail -1)"
done
catkin_test_results build | tail -1
catkin_test_results build >/dev/null && echo "[tests] RESULT: PASS" || echo "[tests] RESULT: FAIL"
