---
venue: RAL
year: 2023
repo: ethz-asl__maplab
url: https://github.com/ethz-asl/maplab
commit: 0b4868e
paper: maplab 2.0 – A Modular and Multi-Modal Mapping Framework
languages: C++, Python (tools)
ros: ROS 1 Noetic (upstream deploy targets Melodic)
upstream_docker: "Dockerfile broken (deploy/Dockerfile, Ubuntu 18.04 + Melodic: OpenCV 3.2 lacks cv::ORB::ScoreType; see the RAL 2018 maplab log)"
replication_files: CLAUDE.md, docker/Dockerfile.demo, docker/run_server_demo.sh, docker/run_console_multisession.sh, docker/eval_multi_ate.py, docker/run_tests.sh, docker/fetch_euroc_mh.sh, docker/remote_zip.py, docker/asl_to_bag.py
base_image: osrr/ethz-asl__maplab:demo (RAL 2018 maplab replication image, ubuntu:20.04 + Noetic)
gpu_required: "no"
data: downloaded EuRoC MAV MH_04_difficult + MH_05_difficult (ASL zips 0.73 + 0.83 GB range-extracted from the ETH Research Collection machine_hall.zip, converted to bags, 3.1 GB); MH_01-03 also fetched (6.8 GB of bags) for a 5-robot attempt
demo: "maplab server multi-robot mapping (upstream EuRoC server launch setup): 2 robots (ROVIOLI stereo odometry + maplab_node submaps) stream MH_04/MH_05 to maplab_server_node, which merges, anchors and optimizes them; merged map -> console -> per-mission ATE; plus the offline console multi-session workflow (load_merge_all_submaps, sbk, aam, relax, lc, optvi) on the same robots' submaps"
run_command: docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab_ral2023:demo docker && docker/fetch_euroc_mh.sh /path/data && docker run --rm --cpus=3 --name osrr_maplab2 -e ROS_MASTER_URI=http://localhost:11587 -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab_ral2023:demo
result: partial
result_detail: "maplab server, 2 robots (MH_04+MH_05, rate 0.5): 15 submaps merged, both missions anchored (known baseframe), ATE RMSE 0.061/0.063 m per mission, 0.063 m joint in one frame (3 runs: mean 0.060/0.062/0.073 m; paper: 0.043 m mean over all 11 EuRoC sequences); console multi-session merge: 0.058/0.060 m; map_resources+depth_integration gtests 92/94 (2 death tests fail as root); 5-robot MH_01-05 run (upstream tutorial): 119 submaps streamed, 58 merged, 2 of 5 missions anchored, then the server hung in vision-based anchoring (0% CPU, all threads in futex wait)"
fixes: maplab_node + maplab_server_node built on top of the existing RAL 2018 image (catkin -j3, 14 min); EuRoC server gone -> ASL zips range-extracted from the ETH Research Collection and converted to bags (gt from state_groundtruth_estimate0); upstream EuRoC robot/server launch files regenerated with container paths, a ROBOTS subset and a lower bag playback rate for the 3-CPU limit; server shut down headless via the save_map service
image_size: 6.16 GB (0.1 GB on top of osrr/ethz-asl__maplab:demo)
build_minutes: 14
work_minutes: 150
date: "2026-12-06"
---

## Summary

The repository and commit are the same as the RAL 2018 maplab replication. That replication covered only the
maplab 1.0 visual-inertial pipeline (ROVIOLI + console). This replication covers the main new feature
of maplab 2.0: **collaborative multi-robot / multi-session mapping with the maplab server**. Two robots
run in one container, each with ROVIOLI odometry and a maplab_node that publishes submaps every 30 s. They
replay EuRoC Machine Hall MH_04_difficult and MH_05_difficult at half speed and stream the submaps to
`maplab_server_node`. The server processes and merges the 15 submaps. It anchors MH_05 into the frame of
MH_04 by vision alone, and it runs loop closure and optimization. The merged map has an ATE RMSE of
0.061 m and 0.063 m per mission. With **one** common alignment for both missions the ATE is 0.063 m, so the
two robots are consistently co-registered. The paper reports a 0.043 m average over all 11 EuRoC sequences.
The paper's second scenario is to process each session with the console and then merge the sessions offline.
On the same submaps it gives 0.058 m and 0.060 m (paper: same accuracy for both scenarios). Unit tests of the 2.0 resource system
(`map_resources`) and of point-cloud integration (`depth_integration`) pass 92 of 94. The 2 failures are
death tests that need a non-root user. The LiDAR experiments (HILTI 2021 with OKVIS / FAST-LIO odometry)
were not run. The full 5-robot Machine Hall run, as in the upstream tutorial, streamed all submaps, but the server hung (deadlock-like, 0% CPU) during vision-based anchoring of the last three missions.

## Repository

- maplab 2.0 master @ 0b4868e (2023-06-18). It is the same checkout as in the RAL 2018 log, with submodules cloned
  over https. The 2.0 applications are `applications/maplab-node` (sensor-agnostic online mapping
  node with submapping) and `applications/maplab-server-node` (multi-robot server). `maplab-launch/` holds
  the sensor and robot configs, including HILTI 2021/2022 and LiDAR configs. `backend/map-resources` is the
  modular resource system.
- `applications/maplab-server-node/launch/euroc/` holds the paper's EuRoC server experiment: 5 robots
  (MH_01-MH_05), each running `rosbag play` -> ROVIOLI (stereo, odometry only) -> maplab_node, and a base
  station running maplab_server_node. The wiki tutorial is `docs/pages/tutorials-maplab-server/B_Euroc_Experiment.md`.
- The paper (arXiv 2212.00654, Sec. IV-B) says: "We run all 11 sequences simultaneously in a multi-robot experiment using the
  mapping server, with ROVIO and BRISK", and both the server and the sequential console workflow give "an average RMSE (ape) of 0.043 m".
  The server took 3 min 27 s and the sequential workflow 35 min 56 s; the paper does not give the hardware for these timings. The LiDAR evaluation (Table II) uses
  the public HILTI SLAM 2021 dataset with OKVIS / FAST-LIO2 odometry (i7-8700 + RTX 2080).

## Steps

1. I read the 2018 replication: its image `osrr/ethz-asl__maplab:demo` (6.06 GB) has the workspace with
   `rovioli` and `maplab_console_full` built, but not `maplab_node` or `maplab_server_node`. I wrote
   `docker/Dockerfile.demo` FROM that image. It runs `catkin build -j3 -p 1 maplab_node maplab_server_node` and
   copies the demo scripts. The build context is `docker/`, because the sources are already in the base image.
2. The build took 13 min 38 s (host load about 11). catkin recompiled about 85 already-built packages, then built the new ones:
   `All 87 packages succeeded!` (warnings only).
3. Data: the robotics.ethz.ch EuRoC server that the maplab docs link to is gone. The ASL zips were
   range-extracted from the ETH Research Collection `machine_hall.zip` (12.7 GB) and converted to bags
   (`/imu0`, `/cam0/image_raw`, `/cam1/image_raw`) with the same `remote_zip.py`/`asl_to_bag.py` as the RAL 2018
   msckf_vio replication. MH_04/MH_05 were copied from that replication's scratch. MH_01-03 were fetched
   with `docker/fetch_euroc_mh.sh` (about 2.5 MB/s, 25 min). The ground truth is the ASL
   `state_groundtruth_estimate0` (IMU frame), stored next to each bag as `<seq>_gt.csv`.
4. `docker/run_server_demo.sh` writes a server launch file and a robots launch file. They have the same structure as
   `euroc-maplab-server-{base-station,robots}.launch` and include the upstream `euroc-maplab-node-w-rovioli.launch`
   and the upstream `euroc-stereo-mhN.yaml` calibrations. The merged-map folder is set to `/out`, the server gets 3 threads, and only the robots in
   `ROBOTS` are started, at playback rate `RATE`. The script then:
   - waits for the bags to finish,
   - kills the maplab_nodes, which send their last submap on shutdown,
   - waits until the server is idle,
   - calls `/maplab_server/save_map`,
   - loads the merged map in the console batch runner (`ms`, `print_baseframes`, `export_mission_info`, then `ettc --map_mission=<id>` for each mission),
   - runs `eval_multi_ate.py`: it matches each mission to its sequence by time overlap, aligns it with SE3/Sim3 Umeyama on positions, and also aligns all missions with one joint SE3.
   PASS requires every mission to be anchored (`T_G_M known`) and a mean ATE below 0.3 m.
   - Pitfall: `GROUPS` is a bash builtin array, so assigning the launch XML to it is silently dropped (renamed).
5. First run (2 robots, rate 0.5): PASS on the first try (ATE 0.059 / 0.060 m, joint 0.060 m). The second run
   with full logging is the reference result below. It used about 1.3-2.7 cores (`docker stats`).
6. `docker/run_console_multisession.sh` covers the paper's sequential alternative, on the per-robot submaps from
   the same run. Each session goes through `load_merge_all_submaps`, `lc`, `optvi` and `save`. The sessions are then merged with `load_merge_all_maps`, `sbk`, `aam`, `relax`, `lc`, `optvi`. A first
   version tried `load_merge_all_maps` directly on the robot folders. That fails because maplab_node writes
   `submap_N` folders, not a single map. PASS: 0.058 / 0.060 m.
7. `docker/run_tests.sh` (-j3) builds and runs the gtests of `map_resources` and `depth_integration`:
   84 + 10 tests. Only `ResourceLoaderTest.TestAddResourceCannotCreateFile` fails (twice), with "Death test ... failed to
   die". The test expects writing into a restricted folder to fail, but the container runs as root.
8. 5-robot run (MH_01-05, rate 0.2, upstream tutorial setup). The robots ran for 977 s and wrote 119 submaps.
   The server merged 58 of them. MH_04 and MH_05 were anchored, but MH_01/02/03 stayed `known baseframe: false`.
   From about 16:03 the merging thread stayed inside `vision based map anchoring`
   (`map_anchoring::anchorAllMissions`). At first it used about 1 core (16:08). By 16:34 the server process used 0% CPU, and all 16 of its threads
   were in `futex_wait_queue`/sleep (`/proc/<pid>/task/*/wchan`), so it hung rather than running slowly. The remaining 61 submaps
   were never appended. I stopped the container after 37 min. Not investigated further (no gdb in the image; time box).
   The first version of the idle check only looked at the submap queue. It decided "idle" too early, and the
   `save_map` call then blocked on the map lock. Fixed: the merged-submap count must now be stable and close to the
   number of submaps written, and the wait is capped by `MAX_WAIT_S`. The 5-robot result is in the notes below.

## Result

Server demo, 2 robots (host load average 15.9 at start, 10-11 at the end):
```
[demo] 1/4 maplab server + 2 robots (ROVIOLI + maplab_node): mh4=MH_04_difficult.bag mh5=MH_05_difficult.bag, rate 0.5
[demo] bags done after 243 s; stopping robots (maplab_node sends its last submap on shutdown)
[demo] robots stopped after 285 s; letting the server finish merging/optimizing
[demo] server idle; status:
       - num merged submaps:         15
    Robot to mission map:
     - mh4
    	 - 9718..0000 - known baseframe: true
     - mh5
    	 - 6a9c..0000 - known baseframe: true
[demo] server finished after 412 s (host: load average: 10.05, 11.30, 11.63)
[demo] 2/4 maplab console on the merged map: statistics + per-mission trajectories
    Mission 0:          		9718110d7ab0ee180a00000000000000	Viwls
    	 - Vertices:        	141
    	 - T_G_M            	known
    Mission 1:          		6a9c7d0d7ab0ee180a00000000000000	Viwls
    	 - Vertices:        	153
    	 - T_G_M            	known
    	Distance travelled [m]:	186.034211
[demo] 3/4 ATE of each mission (robot) vs ground truth
[ate] mission 6a9c7d0d <- MH_05_difficult.bag     153 poses ( 149 matched), path   95.6 m, ATE RMSE SE3 0.063 m (max 0.128), Sim3 0.063 m (scale 0.999), T_G_M known
[ate] mission 9718110d <- MH_04_difficult.bag     141 poses ( 138 matched), path   90.3 m, ATE RMSE SE3 0.061 m (max 0.146), Sim3 0.061 m (scale 0.999), T_G_M known
[ate] missions: 2, mean per-mission ATE RMSE (SE3) 0.062 m  [paper, all 11 EuRoC sequences on the server: 0.043 m average]
[ate] joint (one SE3 for all missions of the merged map): ATE RMSE 0.063 m (max 0.149)
ATE_OK
[demo] 4/4 total 414 s
[demo] RESULT: PASS
```

Offline console multi-session workflow on the same robots' submaps (38 s, load average 25):
```
[console] session mh4: exit 0, localized 23/141 vertices
[console] session mh5: exit 0, localized 27/153 vertices
    	 Running command (4 / 11): aam
     - localized 91/141 vertices
    	 Running command (7 / 11): lc
     - Merged 665 landmark pairs
[ate] mission 6a9c7d0d <- MH_05_difficult.bag     153 poses ( 149 matched), path   95.6 m, ATE RMSE SE3 0.060 m (max 0.122), Sim3 0.053 m (scale 0.996), T_G_M known
[ate] mission 9718110d <- MH_04_difficult.bag     141 poses ( 138 matched), path   90.2 m, ATE RMSE SE3 0.058 m (max 0.146), Sim3 0.053 m (scale 0.997), T_G_M known
[ate] missions: 2, mean per-mission ATE RMSE (SE3) 0.059 m  [paper, all 11 EuRoC sequences on the server: 0.043 m average]
[ate] joint (one SE3 for all missions of the merged map): ATE RMSE 0.059 m (max 0.149)
[console] RESULT: PASS
```

Unit tests:
```
[tests] map_resources: Summary: 84 tests, 0 errors, 2 failures, 0 skipped   (TestAddResourceCannotCreateFile death test, root in container)
[tests] depth_integration: Summary: 10 tests, 0 errors, 0 failures, 0 skipped
```

Comparison with the paper: the paper gives only the 0.043 m mean ATE (ape RMSE) over all 11 EuRoC sequences, with no
per-sequence numbers. Here MH_04/MH_05, two of the "difficult" sequences, reach 0.06 m in both the server and the console
scenario. The two scenarios agree, as the paper says they should. The extra ~2 cm is plausible: these are hard sequences, the playback is at half
speed on a loaded 3-CPU host, and the server config limits BA to 5 iterations per merge.

## How to reproduce

```bash
# 1. base image osrr/ethz-asl__maplab:demo from the RAL 2018 replication (branch osrr-replication; see RAL/2018/ethz-asl__maplab.md)
git clone --recurse-submodules -b osrr-replication https://github.com/OpenSourceRoboticsRepos/ethz-asl__maplab.git maplab-ral2018
(cd maplab-ral2018 && docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab:demo .)
# 2. this replication (branch osrr-replication-ral2023)
git clone --recurse-submodules -b osrr-replication-ral2023 https://github.com/OpenSourceRoboticsRepos/ethz-asl__maplab.git
cd ethz-asl__maplab
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/ethz-asl__maplab_ral2023:demo docker   # ~14 min at -j3
docker/fetch_euroc_mh.sh /path/data                     # MH_04_difficult + MH_05_difficult bags and _gt.csv (~1.6 GB download)
docker run --rm --cpus=3 --name osrr_maplab2 -e ROS_MASTER_URI=http://localhost:11587 \
  -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab_ral2023:demo          # ~7 min, server demo
docker run --rm --cpus=3 --name osrr_maplab2 -e ROS_MASTER_URI=http://localhost:11587 \
  -v /path/data:/data:ro -v /path/out:/out osrr/ethz-asl__maplab_ral2023:demo /usr/home/run_console_multisession.sh
docker run --rm --cpus=3 --name osrr_maplab2_tests -e ROS_MASTER_URI=http://localhost:11587 \
  osrr/ethz-asl__maplab_ral2023:demo /usr/home/run_tests.sh
```
Env options of `run_server_demo.sh`: `ROBOTS` (`slot:bag` pairs, slot mh1..mh5), `RATE` (0.5), `SETTLE_S`, `MAX_WAIT_S`, `ATE_MAX` (0.3).
Outputs: `/out/merged_map` (server map), `/out/maplab_node/<robot>/submap_N`, `traj_<mission>.csv`, `server.log`, `robots.log`, `ate.txt`,
and `/out/console_ms/` for the console scenario.

## Limitations / notes

- Only 2 of the paper's 11 EuRoC sequences, both from the Machine Hall and the same as the upstream server launch
  robots mh4/mh5, run at 0.5x real time because of the 3-CPU limit. The paper ran all 11 at once, so its
  3 min 27 s server timing cannot be compared.
- 5-robot attempt (MH_01-05 at 0.2x, the upstream tutorial): the robots and submap streaming worked (119
  submaps). The server merged 58 and anchored MH_04/MH_05 (the first robot to send a submap becomes the anchor). It then hung inside
  vision-based anchoring of MH_01/02/03: 0% CPU, all threads blocked on futexes, for more than 25 min until I stopped it. It is unclear whether this is an
  upstream concurrency bug or a side effect of the slow, CPU-limited run. This attempt is not counted in the result.
- LiDAR / multi-modal (HILTI 2021, Table II of the paper) was not run. It needs external odometry packages that are not
  in the repository (OKVIS `okvis_ros` or FAST-LIO2, per `maplab-launch/launch/hilti`) and multi-GB HILTI bags, which
  did not fit the time box. The LiDAR-related code is only exercised through the resource and point-cloud unit tests.
- The ground truth is the EuRoC `state_groundtruth_estimate0` (IMU frame), and the alignment uses positions only. The joint ATE uses one
  SE3 for both missions. This is valid because all Machine Hall ground truths share the Leica frame, so it measures the
  server's inter-robot registration.
- maplab_node per-robot maps are written as `submap_N` folders. The console scenario therefore uses `load_merge_all_submaps`
  per session.
- CPU only. The GPU was down and none is needed.
- The RAL 2018 copy's CLAUDE.md now contains only the prebuilt-image snippet. Its replication files were left untouched.
- The idle detection in `run_server_demo.sh` was tightened after the 5-robot attempt. The 2-robot reference run above used the first version (all 15 written submaps merged). I reran the final script (load average about 5): PASS, 15 submaps merged, both missions anchored, ATE 0.073/0.073 m, joint 0.073 m, 426 s in total.
- Run-to-run variation (real-time playback, multithreading): the mean server ATE was 0.060, 0.062 and 0.073 m over three 2-robot runs.
- Reviewer note (result changed from success to partial): the maplab 2.0 multi-robot server works for two robots (two EuRoC missions merged and anchored, ATE 0.06 m vs the paper's 0.043 m mean over all EuRoC sequences), and multi-session merging works in the console. However, the upstream five-robot tutorial hung in vision-based anchoring after merging 58 of 119 submaps, and the paper's multi-modal claims (LiDAR and other sensors in the map, the modular resource system beyond its unit tests) were not exercised on data, so the paper's main maplab 2.0 contributions were only partly checked.
