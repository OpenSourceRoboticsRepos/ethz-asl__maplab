---
venue: RAL
year: 2018
repo: ethz-asl__maplab
url: https://github.com/ethz-asl/maplab
commit: 0b4868e
paper: "Maplab: An Open Framework for Research in Visual-Inertial Mapping and Localization"
languages: C++, Python (tools)
ros: ROS 1 Noetic (upstream deploy targets Melodic)
upstream_docker: "Dockerfile broken (deploy/Dockerfile, Ubuntu 18.04 + Melodic: OpenCV 3.2 lacks cv::ORB::ScoreType used by feature_tracking at this commit; install_ros.sh also needs curl/gnupg not installed)"
replication_files: CLAUDE.md, docker/Dockerfile.demo, docker/Dockerfile.demo.dockerignore, docker/run_demo.sh, docker/eval_ate.py, docker/run_tests.sh, docker/fetch_euroc.sh, docker/remote_zip.py
base_image: ubuntu:20.04
gpu_required: "no"
data: downloaded EuRoC MAV V1_02_medium.bag (1.25 GB, range-extracted from the ETH Research Collection vicon_room1.zip)
demo: ROVIOLI (ROVIO + maplab map builder) on EuRoC V1_02_medium (cam0+imu0, headless, real-time) -> VI map -> maplab console batch_runner (ms, rtl, optvi, lc, optvi, ms, export, save) -> ATE vs Vicon ground truth
run_command: docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab:demo . && docker/fetch_euroc.sh /path/data && docker run --rm --name osrr_maplab -e ROS_MASTER_URI=http://localhost:11422 -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab:demo
result: success
result_detail: "EuRoC V1_02: VI map 852 vertices, 31.3k landmarks, 75.8 m; optvi cost 2.04e7 -> 1.69e5; lc localized 55/852 vertices, merged 602 landmark pairs; ATE RMSE 0.134 m (ROVIOLI) -> 0.092 m (optimized); gtests maplab_common/aslam_cv_cameras/vi_map 722 passed, 0 failed"
fixes: submodule SSH URLs -> https insteadOf; upstream 18.04/Melodic image fails (OpenCV 3.2 has no cv::ORB::ScoreType) -> Ubuntu 20.04 + Noetic with the deploy/install_*.sh package set translated (python3, clang-format); curl/gnupg added for the ROS key; catkin build limited to -j8 and rovioli+maplab_console_full; outdated maplab 1.x tutorial flags (--ncamera_calibration) -> --sensor_calibration_file euroc-mono.yaml; EuRoC server gone -> Research Collection range extraction
image_size: 6.1 GB
build_minutes: 18 (Noetic image; catkin step 15 min at -j8) + 12 for the failed Melodic attempt
work_minutes: 85
date: "2026-12-05"
---

## Summary

maplab 2.0 (master, the 2018 RA-L paper's framework, now in its 2.0 form) builds in Docker on Ubuntu 20.04 + ROS Noetic and runs the paper's core pipeline headless: ROVIOLI builds a visual-inertial map from EuRoC V1_02_medium, then the maplab console (batch runner) runs visual-inertial bundle adjustment and loop closure on it. The optimized map's trajectory has 0.092 m ATE RMSE against the Vicon ground truth (ROVIOLI odometry alone: 0.134 m). Unit tests of three core packages pass. The upstream `deploy/Dockerfile` (Ubuntu 18.04 + Melodic) was tried first and fails at this commit because the code needs OpenCV >= 3.4/4 (`cv::ORB::ScoreType`), while 18.04 ships OpenCV 3.2.

## Repository

- Checkout: maplab 2.0 master @ 0b4868e (2023-06-18, single squashed commit). The 2018 paper's code is the `1.3` release tag. README: Ubuntu 18.04 + Melodic; the install docs say 20.04 + Noetic is "experimental".
- ~95 catkin packages: `applications/` (rovioli, maplab-console, maplab-node, maplab-server-node), `algorithms/` (map-optimization, loopclosure, feature-tracking, ...), `console-plugins/`, `map-structure/`, `aslam_cv2/`, and 23 git submodules in `dependencies/` (`*_catkin` wrappers that download ceres, glog, gflags, protobuf 2.6.1, eigen 3.3.4, suitesparse, metis, lpsolve, yaml-cpp at build time; internal maplab_rovio, ethzasl_brisk, voxblox, minkindr, ...).
- `deploy/` holds the upstream Docker recipe (zsh `build_docker.sh` that rsyncs the repo into `deploy/docker_ctx`, `Dockerfile` FROM ubuntu:18.04, `install_{base,ros,packages}.sh`, `compile.sh` = `catkin build maplab maplab_console maplab_node maplab_server_node`).
- No deep learning; no GPU needed.

## Steps

1. Submodules were not checked out and use SSH URLs (`git@github.com:`). Cloned them over https without touching tracked files: `git -c url."https://github.com/".insteadOf="git@github.com:" submodule update --init --recursive` (all 24 OK, repo 623 MB).
2. Read the deploy recipe. `install_ros.sh` pipes `curl` into `apt-key`, but neither curl nor gnupg is installed by `install_base.sh` on `ubuntu:18.04`. `compile.sh` builds with unbounded parallelism. Wrote `docker/Dockerfile.demo` (context = repo root, `Dockerfile.demo.dockerignore` drops `.git`, `COPY --exclude=docker` so demo-script edits do not invalidate the catkin layer) that runs the upstream `deploy/install_*.sh` unchanged on ubuntu:18.04 (after adding curl/gnupg) and builds `rovioli maplab_console_full` with `catkin build -j8 -p 3 --jobserver`.
3. Build 1 (18.04 + Melodic): apt (bionic and packages.ros.org melodic) still works; 70/89 packages built, then
   ```
   feature-tracking-types.h:50:12: error: 'ScoreType' in 'class cv::ORB' does not name a type
   feature-tracking-types.cc:157:40: error: 'cv::ORB::ScoreType' has not been declared
   ```
   `opencv3_catkin` just wraps the system OpenCV (3.2 on bionic, where ORB's score types are an unnamed enum). So the upstream 18.04 image does not build at this commit. Building OpenCV >= 3.4 from source would clash with Melodic's cv_bridge (built against 3.2), so I switched to the documented "experimental" 20.04 + Noetic (OpenCV 4.2).
4. Build 2 (20.04 + Noetic): the same apt package set as the deploy scripts, translated (python-* -> python3-*, clang-format-6.0 -> clang-format, python3-catkin-tools + python3-osrf-pycommon, python-is-python3). All 90 packages built in 15 min at -j8 with only warnings. Image 6.1 GB.
5. Demo. The ROVIOLI tutorial scripts (`scripts/tutorials/tutorial_euroc`) still use maplab 1.x flags (`--ncamera_calibration`, `--imu_parameters_maplab`), which 2.0 no longer has. The 2.0 equivalent is `--sensor_calibration_file=applications/rovioli/share/euroc-mono.yaml` (IMU + cam0 + extrinsics; topics `/imu0`, `/cam0/image_raw`). Data: the old EuRoC server is gone, so I reused the V1_02_medium.bag (1.25 GB) already range-extracted from the ETH Research Collection zip for an earlier replication (hard link; `docker/fetch_euroc.sh` + `docker/remote_zip.py` reproduce it).
   `docker/run_demo.sh`: roscore on port 11422 -> `rosrun rovioli rovioli` in rosbag mode (real time, no visualization) -> `rosrun maplab_console batch_runner` with a yaml of console commands -> `docker/eval_ate.py` (python3 rosbag reads `/vicon/firefly_sbx/firefly_sbx`, nearest-timestamp association < 20 ms, SE3 and Sim3 Umeyama alignment). PASS needs an optimized-trajectory ATE RMSE < 0.5 m. It passed on the first run. The second run (with nicer log extraction) gave the same results within noise: ATE 0.134 -> 0.090 m in run 1, 0.134 -> 0.092 m in run 2.
6. Unit tests: `docker/run_tests.sh` builds and runs the gtests of `maplab_common aslam_cv_cameras vi_map` inside the image: maplab_common 284, aslam_cv_cameras 290, vi_map 148 tests, 0 errors, 0 failures (3 min, including building the tests).

## Result

```
[demo] 1/3 ROVIOLI on V1_02_medium.bag (rate 1.0)
[demo] rovioli exit 0 after 89 s
map-builder-flow.cc:131] Raw VI-map saved to: /out/map
[demo] 2/3 maplab console batch: optvi + loop closure
[demo] batch_runner exit 0 after 60 s
	 Running command (2 / 10): ms
	     Binary         	31269        (landmarks)
	     Binary         	263313       (observations)
	 - Vertices:        	852
	 - Distance:        	75.813706m
	 Running command (4 / 10): rtl
	 Running command (5 / 10): optvi --ba_num_iterations=50
	 Running command (6 / 10): lc
 - localized 55/852 vertices
 - Merged 602 landmark pairs
	 Running command (7 / 10): optvi --ba_num_iterations=50
	 Running command (8 / 10): ms
	     Binary         	30667
	 - Vertices:        	852
	 - Distance:        	75.162260m
  BA iter 0: cost 2.035583e+07
  BA iter 50: cost 1.690558e+05
  BA iter 0: cost 3.060138e+05
  BA iter 50: cost 1.749726e+05
[demo] 3/3 ATE vs Vicon ground truth
[ate] ground truth: /vicon/firefly_sbx/firefly_sbx, 9418 poses, 94.2 s
[ate] rovioli  :  852 poses (852 matched), path 73.5 m, ATE RMSE SE3 0.134 m (max 0.286), Sim3 0.133 m (scale 0.990)
[ate] optimized:  852 poses (852 matched), path 73.5 m, ATE RMSE SE3 0.092 m (max 0.144), Sim3 0.091 m (scale 0.992)
ATE_OK
[demo] RESULT: PASS
```

Unit tests:
```
[tests] maplab_common: Summary: 284 tests, 0 errors, 0 failures, 0 skipped
[tests] aslam_cv_cameras: Summary: 290 tests, 0 errors, 0 failures, 0 skipped
[tests] vi_map: Summary: 148 tests, 0 errors, 0 failures, 0 skipped
Summary: 722 tests, 0 errors, 0 failures, 0 skipped
[tests] RESULT: PASS
```

## How to reproduce

```bash
git clone --recurse-submodules -b osrr-replication https://github.com/OpenSourceRoboticsRepos/ethz-asl__maplab.git
cd ethz-asl__maplab
git -c url."https://github.com/".insteadOf="git@github.com:" submodule update --init --recursive
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab:demo .   # ~18 min (-j8; ARG JOBS)
docker/fetch_euroc.sh /path/data                       # V1_02_medium.bag, 1.25 GB, ~6 min
docker run --rm --name osrr_maplab -e ROS_MASTER_URI=http://localhost:11422 \
  -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab:demo     # ~3 min
# outputs: /out/map (raw VI map), /out/map_opt, traj_{rovioli,optimized}.csv, rovioli.log, console.log, ate.txt
docker run --rm --name osrr_maplab_tests -e ROS_MASTER_URI=http://localhost:11422 \
  osrr/ethz-asl__maplab:demo /usr/home/run_tests.sh   # gtests of maplab_common aslam_cv_cameras vi_map
```
Env options for `run_demo.sh`: `BAG`, `OUT`, `RATE` (bag playback rate), `ATE_MAX`.

## Limitations / notes

- This is maplab 2.0 (2023), not the 2018 paper release (tag 1.3). The workflow the paper describes (ROVIOLI VI map -> console optimization / loop closure) is the same, but the numbers are not directly comparable with the paper's tables.
- Ubuntu 20.04 + Noetic is the docs' "experimental" target. The README's 18.04 + Melodic target (and the upstream `deploy/Dockerfile`) does not compile at this commit (OpenCV 3.2).
- Only `rovioli` and `maplab_console_full` (plus dependencies, 90 packages) are built, not maplab_node / maplab_server_node (the upstream `compile.sh` set).
- Loop closure on a single session merges landmarks (602 pairs, 55 of 852 vertices localized) rather than adding loop-closure edges, so `Loop-closure edges: 0` is expected.
- ATE uses Vicon marker positions vs. IMU-frame vertex poses (a few cm of lever arm not compensated), position-only alignment. Monocular ROVIOLI (cam0 + imu0) as in `euroc-mono.yaml`.
- Results vary slightly from run to run (real-time playback, multithreading): optimized ATE 0.090 / 0.092 m in two runs.
- CPU only; no GPU path or need.
