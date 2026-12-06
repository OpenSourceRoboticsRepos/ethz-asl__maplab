#!/bin/bash
# maplab 2.0 multi-robot demo (inside osrr/ethz-asl__maplab_ral2023:demo), headless, self-terminating.
# Reproduces the paper's EuRoC maplab-server experiment (Sec. IV-B) on a subset of sequences,
# with the upstream launch configuration (applications/maplab-server-node/launch/euroc):
#   per robot: rosbag play -> ROVIOLI (stereo ROVIO odometry, no map builder) -> maplab_node
#              (map building, BRISK, submaps every 30 s, published to the server)
#   maplab_server_node: submap processing (landmark init, lc, optvi), merging, vision-based
#              map anchoring of the robots' missions, global loop closure + optimization.
# Afterwards: merged map -> maplab console (ms, per-mission trajectory export) -> ATE vs ground truth.
# Env:
#   ROBOTS  space-separated "<slot>:<bag>" with slot in mh1..mh5 (selects the upstream calibration
#           file, all EuRoC sequences share the same sensor), default "mh4:MH_04_difficult.bag mh5:MH_05_difficult.bag"
#   DATA (/data) OUT (/out) RATE (bag playback rate, default 0.5) SETTLE_S (merged-submap count must be stable this long, 120)
#   MAX_WAIT_S (cap on the wait for the server after the robots stop, 3600)
#   ATE_MAX (PASS threshold on the mean per-mission ATE RMSE in m, default 0.3)
set -o pipefail
ROBOTS=${ROBOTS:-"mh4:MH_04_difficult.bag mh5:MH_05_difficult.bag"}
DATA=${DATA:-/data}; OUT=${OUT:-/out}; RATE=${RATE:-0.5}; SETTLE_S=${SETTLE_S:-120}; ATE_MAX=${ATE_MAX:-0.3}
PKG=$(rospack find maplab_server_node)
fail() { echo "[demo] $*"; echo "[demo] RESULT: FAIL"; exit 1; }
mkdir -p "$OUT"; rm -rf "$OUT/maplab_node" "$OUT/merged_map" "$OUT"/traj_*.csv "$OUT/ros_logs"
export ROS_LOG_DIR=$OUT/ros_logs

# ---- launch file (same structure as euroc-maplab-server-{base-station,robots}.launch) ----
TOPICS=""; RGROUPS=""; BAGS=""
for r in $ROBOTS; do
  slot=${r%%:*}; bag=${r#*:}
  [ -s "$DATA/$bag" ] || fail "missing bag $DATA/$bag (see docker/fetch_euroc_mh.sh)"
  TOPICS="$TOPICS${TOPICS:+,}/$slot/update"; BAGS="$BAGS $slot=$bag"
  RGROUPS="$RGROUPS
  <group>
    <node pkg=\"rosbag\" type=\"play\" name=\"rosbag_$slot\" required=\"false\" args=\"$DATA/$bag -q -d 5 -r $RATE\">
      <remap from=\"/imu0\" to=\"/$slot/imu0\"/>
      <remap from=\"/cam0/image_raw\" to=\"/$slot/cam0/image_raw\"/>
      <remap from=\"/cam1/image_raw\" to=\"/$slot/cam1/image_raw\"/>
    </node>
    <include file=\"\$(find maplab_server_node)/launch/euroc/euroc-maplab-node-w-rovioli.launch\">
      <arg name=\"robot_name\" value=\"$slot\"/>
      <arg name=\"robot_calib_file\" value=\"euroc-stereo-$slot.yaml\"/>
      <arg name=\"root_map_directory\" value=\"$OUT/maplab_node\"/>
    </include>
  </group>"
done
cat > "$OUT/server.launch" <<EOL
<launch>
  <group ns="maplab_server">
    <node name="maplab_server_node" pkg="maplab_server_node" type="maplab_server_node" output="screen" clear_params="true">
      <rosparam command="load" file="$PKG/cfg/maplab_server_ros_params.yaml"/>
      <param name="maplab_server_map_update_topic" value="$TOPICS"/>
      <param name="maplab_server_merged_map_folder" value="$OUT/merged_map"/>
      <param name="num_hardware_threads" value="3"/>
    </node>
  </group>
</launch>
EOL
cat > "$OUT/robots.launch" <<EOL
<launch>$RGROUPS
</launch>
EOL

PORT=$(echo "$ROS_MASTER_URI" | sed -E 's|.*:([0-9]+).*|\1|')
roscore -p "$PORT" > "$OUT/roscore.log" 2>&1 &
RC=$!
for i in $(seq 30); do rostopic list >/dev/null 2>&1 && break; sleep 1; done
cleanup() { kill $RL $SL 2>/dev/null; sleep 3; kill -9 $RL $SL 2>/dev/null; kill $RC 2>/dev/null; }
trap cleanup EXIT

T0=$(date +%s)
echo "[demo] 1/4 maplab server + $(echo $ROBOTS | wc -w) robots (ROVIOLI + maplab_node):$BAGS, rate $RATE"
roslaunch --screen "$OUT/server.launch" > "$OUT/server.log" 2>&1 &
SL=$!
sleep 5
roslaunch --screen "$OUT/robots.launch" > "$OUT/robots.log" 2>&1 &
RL=$!
sleep 20
# wait for all bags to finish playing
while rosnode list 2>/dev/null | grep -q "/rosbag_"; do sleep 10; done
echo "[demo] bags done after $(( $(date +%s) - T0 )) s; stopping robots (maplab_node sends its last submap on shutdown)"
sleep 10
for r in $ROBOTS; do rosnode kill /${r%%:*}/maplab_node >/dev/null 2>&1; done
sleep 30
kill -INT $RL 2>/dev/null; wait $RL 2>/dev/null
echo "[demo] robots stopped after $(( $(date +%s) - T0 )) s; letting the server finish merging/optimizing"
# wait until the server is idle: no submap queued/processing, the number of merged submaps has not
# changed for SETTLE_S seconds and (almost) all submaps written by the robots are merged (cap: MAX_WAIT_S)
NSUB=$(ls -d "$OUT"/maplab_node/*/submap_* 2>/dev/null | wc -l); NROB=$(echo $ROBOTS | wc -w)
T1=$(date +%s); prev=-1; tstable=$T1
while true; do
  sleep 15
  last=$(awk '/MaplabServerNode Status/{buf=""} {buf=buf"\n"$0} END{print buf}' "$OUT/server.log")
  busy=$(echo "$last" | grep -cE "queued for|processing\.\.\.|loading\.\.\.|ready to merge|merging\.\.\.")
  merged=$(echo "$last" | grep -oE "num merged submaps: +[0-9]+" | grep -oE "[0-9]+$"); merged=${merged:-0}
  now=$(date +%s)
  [ "$merged" != "$prev" ] && { prev=$merged; tstable=$now; }
  [ "$busy" -eq 0 ] && [ $((now - tstable)) -ge "$SETTLE_S" ] && [ "$merged" -ge $((NSUB - NROB)) ] && break
  [ $((now - T1)) -ge "${MAX_WAIT_S:-3600}" ] && { echo "[demo] server still busy after ${MAX_WAIT_S:-3600} s ($merged/$NSUB submaps merged), saving anyway"; break; }
done
echo "[demo] server idle; status:"
awk '/MaplabServerNode Status/{buf=""} {buf=buf"\n"$0} END{print buf}' "$OUT/server.log" \
  | grep -E "num merged submaps|duration of last|Robot to mission|^ - mh|known baseframe" | sed 's/^/    /'
timeout 1800 rosservice call /maplab_server/save_map > /dev/null 2>&1 || echo "[demo] save_map service call failed"
for i in $(seq 60); do [ -d "$OUT/merged_map/vi_map" ] && break; sleep 2; done
kill -INT $SL 2>/dev/null; wait $SL 2>/dev/null
echo "[demo] server finished after $(( $(date +%s) - T0 )) s (host: $(uptime | sed 's/.*load/load/'))"
[ -d "$OUT/merged_map/vi_map" ] || fail "no merged map saved (see $OUT/server.log)"
grep -cE "MapMerging - merge submap" "$OUT/server.log" | sed 's/^/[demo] merged submaps (log lines): /'

echo "[demo] 2/4 maplab console on the merged map: statistics + per-mission trajectories"
cat > "$OUT/batch_info.yaml" <<EOL
vi_map_folder_paths:
  - $OUT/merged_map
commands:
  - load --map_folder=<CURRENT_VIMAP_FOLDER>
  - ms
  - print_baseframes
  - export_mission_info --mission_info_export_path=$OUT/missions.yaml
EOL
rosrun maplab_console batch_runner --batch_control_file="$OUT/batch_info.yaml" > "$OUT/console_info.log" 2>&1
grep -E "^Mission [0-9]|Vertices:|Landmarks:  |Loop-closure:|Distance travelled|T_G_M" "$OUT/console_info.log" | sed 's/^/    /'
IDS=$(grep -oE "id: [0-9a-f]+" "$OUT/missions.yaml" | awk '{print $2}')
[ -n "$IDS" ] || fail "no missions in merged map"
{ echo "vi_map_folder_paths:"; echo "  - $OUT/merged_map"; echo "commands:"; echo "  - load --map_folder=<CURRENT_VIMAP_FOLDER>"
  for id in $IDS; do echo "  - ettc --map_mission=$id --pose_export_file=$OUT/traj_$id.csv --csv_export_format=rpg"; done
} > "$OUT/batch_export.yaml"
rosrun maplab_console batch_runner --batch_control_file="$OUT/batch_export.yaml" > "$OUT/console_export.log" 2>&1

echo "[demo] 3/4 ATE of each mission (robot) vs ground truth"
BAGLIST=""; for r in $ROBOTS; do BAGLIST="$BAGLIST $DATA/${r#*:}"; done
python /usr/home/eval_multi_ate.py --out "$OUT" --ate-max "$ATE_MAX" --bags $BAGLIST | tee "$OUT/ate.txt"
grep -q "ATE_OK" "$OUT/ate.txt" || fail "ATE check failed"
echo "[demo] 4/4 total $(( $(date +%s) - T0 )) s"
echo "[demo] RESULT: PASS"
