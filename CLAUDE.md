# CLAUDE.md

This file gives guidance to Claude Code (claude.ai/code) for work in this repository.

## What this is

**maplab 2.0** (ETH Zurich ASL), the code of "maplab 2.0 – A Modular and Multi-Modal Mapping Framework"
(Cramariuc et al., RA-L 2023, DOI 10.1109/LRA.2022.3227865). It is a C++/ROS 1 (catkin) framework for
multi-session and multi-robot visual(-inertial / LiDAR) mapping. maplab 1.0 (RA-L 2018) is the `1.3` tag.
What 2.0 adds over 1.0:
- **maplab_node** (`applications/maplab-node`): a sensor-agnostic online mapping node. It takes an
  external odometry (ROVIOLI, OKVIS, FAST-LIO, ...) plus any of cameras, LiDAR, wheel odometry, GPS,
  absolute 6DoF poses and loop-closure edges, as declared in a sensor calibration yaml. It builds VI
  maps, attaches resources (images, point clouds, depth maps) and cuts and publishes **submaps**.
- **maplab_server_node** (`applications/maplab-server-node`): the collaborative server. It receives
  submaps from several robots, processes them in parallel (landmark init, loop closure, optimization),
  merges them into one global map, anchors missions by vision (or absolute constraints), adds LiDAR
  (dense-mapping) constraints, and runs global loop closure and optimization.
- A modular resource system (`map-structure/map-resources`) and new sensors (`map-structure/sensors`):
  LiDAR, point-cloud maps, external features, semantic resources.
- ROVIOLI (`applications/rovioli`) is still there as the VIO front end. The console (`maplab-console`,
  `console-plugins/`) does the offline multi-session workflows.

## Build

Ubuntu 20.04 + ROS Noetic (the docs call it "experimental"; the upstream 18.04/Melodic `deploy/Dockerfile`
does not compile at this commit because of OpenCV 3.2). Submodules use SSH URLs, so clone them over https:
`git -c url."https://github.com/".insteadOf="git@github.com:" submodule update --init --recursive`.
catkin workspace: `catkin build maplab_node maplab_server_node rovioli maplab_console_full` (about 95
packages; `dependencies/*_catkin` download ceres, glog, protobuf, ... at build time).

## Architecture (relevant to the paper)

- `applications/maplab-server-node/launch/euroc/`: the paper's EuRoC multi-robot experiment. Per robot:
  `rosbag play` -> ROVIOLI (odometry only, `rovioli_run_map_builder: false`) -> `maplab_node`
  (submap every 30 s, topic `/<robot>/update`). Base station: `maplab_server_node`
  (`cfg/maplab_server_ros_params.yaml`). Calibration files `calib/euroc-stereo-mh{1..5}.yaml` differ only
  in sensor ids and topic prefixes.
- `maplab-launch/` has configs for the LiDAR setups (hilti, lidarmace, lidarstick, alphasense); these use
  FAST-LIO / LiDAR odometry and the paper's HILTI 2021 data.
- `docs/pages/`: the wiki (tutorials for the console, server and multi-session use).

## Docker (replication)

The files are in `docker/`. This layer sits on `osrr/ethz-asl__maplab:demo`, the image of the RA-L 2018
maplab replication of the same commit (Ubuntu 20.04 + Noetic, rovioli + maplab_console_full built).
The layer adds `maplab_node` + `maplab_server_node` (`catkin build -j3`) and the demo scripts.

```bash
# base image: see /data/ecervera/OSRR/RAL/2018/repos/ethz-asl__maplab (docker/Dockerfile.demo)
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab_ral2023:demo docker
docker/fetch_euroc_mh.sh /path/data          # MH_04_difficult + MH_05_difficult bags + ground-truth csv
docker run --rm --cpus=3 --name osrr_maplab2 -e ROS_MASTER_URI=http://localhost:11587 \
  -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab_ral2023:demo
# then the offline console multi-session scenario on the per-robot maps from the same run:
docker run --rm --cpus=3 --name osrr_maplab2 -e ROS_MASTER_URI=http://localhost:11587 \
  -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab_ral2023:demo /usr/home/run_console_multisession.sh
```

- `docker/run_server_demo.sh` (default CMD) writes launch files in the same form as the upstream EuRoC
  server launch files, for the robots in `ROBOTS` (default `mh4:MH_04_difficult.bag mh5:MH_05_difficult.bag`).
  It runs the server plus the robots with the bags at `RATE` (default 0.5, for the 3-CPU limit), stops the
  robots, waits until the server is idle, saves the merged map, exports per-mission trajectories with the
  console and runs `eval_multi_ate.py`. That script reports the ATE per mission and for all missions
  together, and checks that every mission has a known baseframe. The script prints `[demo] RESULT: PASS|FAIL`.
- `docker/run_console_multisession.sh` covers the paper's sequential alternative: the console merges the
  per-robot maps (`load_merge_all_maps`, `sbk`, `aam`, `relax`, `lc`, `optvi`), then ATE as above.
- `docker/fetch_euroc_mh.sh` uses `remote_zip.py` to range-extract the sequences from the ETH Research
  Collection's `machine_hall.zip` (the old robotics.ethz.ch EuRoC server is gone). `asl_to_bag.py`
  converts them to bags.
- ROS master port 11587. CPU only.
- `docker/run_tests.sh [pkg ...]` builds and runs gtests at -j3 (default `map_resources depth_integration`:
  the resource system and point-cloud integration). Two `map_resources` death tests fail only because
  the container runs as root (`TestAddResourceCannotCreateFile` expects a write to a restricted folder to fail).
- 5 robots, as in the upstream tutorial: `-e RATE=0.2 -e ROBOTS="mh1:MH_01_easy.bag mh2:MH_02_easy.bag
  mh3:MH_03_medium.bag mh4:MH_04_difficult.bag mh5:MH_05_difficult.bag"` (fetch these three bags too).
  With 3 CPUs the server's vision-based anchoring of the last three missions takes a long time (see the replication log).
