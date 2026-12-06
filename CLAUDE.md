# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

**maplab** (Schneider et al., RA-L 2018; this checkout is the **maplab 2.0** master branch) is a C++ research framework for visual-inertial mapping and localization: an online front-end (**ROVIOLI** = ROVIO EKF odometry + maplab feature tracking + map builder + optional localization) produces a **VI map** (pose graph of vertices with IMU edges, keyframes, landmarks), which is then processed offline in the **maplab console** (bundle adjustment, loop closure, sparsification, multi-session merge, dense reconstruction, export). maplab 2.0 adds maplab_node (multi-sensor online mapping) and maplab_server_node (multi-robot).

Targets **Ubuntu 18.04 + ROS Melodic** (also 20.04/Noetic), catkin_tools workspace, C++14.

## Layout

```
applications/   rovioli (VIO + map builder, app/rovioli-app.cc), maplab-console (+ batch_runner),
                maplab-console-full (console with all plugins), maplab-node, maplab-server-node
algorithms/     map-optimization (ceres BA), loopclosure, landmark-triangulation, feature-tracking,
                online-map-builders, map-sparsification, dense-reconstruction, vi-map-data-import-export, ...
console-plugins/ console commands: vi-map-basic (load/save/ms), map-optimization (optvi/relax),
                loop-closure (lc), landmark-manipulation (rtl/itl), data-import-export (ettc/csv_export), ...
map-structure/  vi-map, posegraph, sensors, localization-summary-map
aslam_cv2/      camera models, frames, detectors/matchers, geometric vision
common/, backend/, visualization/, interfaces/, tools/ (csv-export, resource-importer, maplab-test-data)
dependencies/   git submodules: 3rdparty/*_catkin wrappers (ceres, glog, gflags, protobuf 2.6.1, eigen 3.3.4,
                suitesparse, opengv, yaml-cpp, ...) and internal/ (maplab_rovio, ethzasl_brisk, voxblox, minkindr, ...)
deploy/         upstream Docker recipe (Ubuntu 18.04 + Melodic): build_docker.sh (zsh, rsync into docker_ctx)
```

Submodule URLs are SSH (`git@github.com:`); clone them over https:
`git -c url."https://github.com/".insteadOf="git@github.com:" submodule update --init --recursive`.
Several `*_catkin` packages download sources at build time (GitHub, gitlab eigen).

## Build / run

```bash
catkin build maplab                      # everything (heavy: ~100 packages); deploy/compile.sh
catkin build rovioli maplab_console_full # enough for VIO + offline console
rosrun rovioli rovioli --sensor_calibration_file=applications/rovioli/share/euroc-mono.yaml \
  --datasource_type=rosbag --datasource_rosbag=V1_02_medium.bag --save_map_folder=/tmp/map
rosrun maplab_console maplab_console                       # interactive: load --map_folder ..., optvi, lc, ms, save
rosrun maplab_console batch_runner --batch_control_file=x.yaml   # yaml: vi_map_folder_paths + commands
catkin build <pkg> --no-deps --catkin-make-args run_tests  # gtest unit tests
```

Sensor calibration is a single yaml (`sensors:` IMU/NCAMERA/ODOMETRY + `extrinsics:`); EuRoC examples in
`applications/rovioli/share/euroc-{mono,stereo}.yaml` and `applications/maplab-node/launch/euroc/`.
The rovioli tutorial scripts (`scripts/tutorials/tutorial_euroc`, flags `--ncamera_calibration`, `--imu_parameters_maplab`) are from maplab 1.x and outdated for 2.0.

## Docker (replication)

- `docker/Dockerfile.demo` (context = repo root, submodules checked out): Ubuntu 20.04 + Noetic (the upstream 18.04/Melodic `deploy/Dockerfile` fails at this commit: `cv::ORB::ScoreType` needs OpenCV >= 3.4, bionic has 3.2), same apt package set as `deploy/install_*.sh`, builds `rovioli maplab_console_full` with `-j8`. `docker/Dockerfile.demo.dockerignore` drops `.git`.
- `docker/fetch_euroc.sh <dir>` range-extracts EuRoC `V1_02_medium.bag` (1.25 GB) from the ETH Research Collection zip (`docker/remote_zip.py`).
- `docker/run_demo.sh` (default CMD): roscore on the port of `ROS_MASTER_URI` -> ROVIOLI on the bag -> VI map -> `batch_runner` (ms, rtl, optvi, lc, optvi, ms, ettc, save) -> `docker/eval_ate.py` (ATE vs the Vicon topic in the bag) -> `[demo] RESULT: PASS|FAIL`. Outputs in `/out`.
- `docker/run_tests.sh [pkgs]`: builds and runs gtests of a few core packages.

```bash
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab:demo .
docker/fetch_euroc.sh /path/data
docker run --rm --name osrr_maplab -e ROS_MASTER_URI=http://localhost:11422 \
  -v /path/data:/data -v /path/out:/out osrr/ethz-asl__maplab:demo
docker run --rm --name osrr_maplab_tests -e ROS_MASTER_URI=http://localhost:11422 osrr/ethz-asl__maplab:demo /usr/home/run_tests.sh
```

<!-- osrr-prebuilt-image -->
- Prebuilt image (instead of building): the fork's GitHub Actions workflow (`.github/workflows/osrr-docker.yml`)
  builds this Dockerfile on every push to `osrr-replication` and publishes it as a public package (linux/amd64):
  `docker pull ghcr.io/opensourceroboticsrepos/ethz-asl__maplab:demo`
  `docker tag ghcr.io/opensourceroboticsrepos/ethz-asl__maplab:demo osrr/ethz-asl__maplab:demo`
  then use the same `docker run` command as above. The demo itself still runs locally (data/GPU as noted above).
