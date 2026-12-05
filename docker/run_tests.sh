#!/bin/bash
# Build and run the gtest unit tests of a few core maplab packages (inside the demo image).
# Usage: run_tests.sh [pkg ...]   (default: maplab_common aslam_cv_cameras vi_map)
PKGS=${*:-maplab_common aslam_cv_cameras vi_map}
cd /usr/home/ws
PORT=$(echo "$ROS_MASTER_URI" | sed -E 's|.*:([0-9]+).*|\1|')
roscore -p "$PORT" > /tmp/roscore.log 2>&1 &
catkin build --no-status --no-deps -j8 $PKGS --catkin-make-args tests > /tmp/tests_build.log 2>&1 \
  || { tail -40 /tmp/tests_build.log; echo "[tests] RESULT: FAIL (build)"; exit 1; }
catkin build --no-status --no-deps -j8 $PKGS --catkin-make-args run_tests > /tmp/tests_run.log 2>&1
for p in $PKGS; do
  echo "[tests] $p: $(catkin_test_results build/$p | tail -1)"
done
catkin_test_results build | tail -1
catkin_test_results build >/dev/null && echo "[tests] RESULT: PASS" || echo "[tests] RESULT: FAIL"
