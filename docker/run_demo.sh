#!/bin/bash
# Headless maplab demo (inside osrr/ethz-asl__maplab:demo):
#  1. ROVIOLI (ROVIO VIO + maplab map builder) on the EuRoC bag (cam0 + imu0) -> VI map
#  2. maplab console batch runner: map_stats, retriangulate, VI bundle adjustment (optvi),
#     loop closure (lc), optvi again, map_stats, trajectory export, save
#  3. ATE of the ROVIOLI and the optimized trajectory vs. the Vicon ground truth in the bag
# Env: BAG (default /data/V1_02_medium.bag), OUT (default /out), RATE (playback rate, default 1.0),
#      ATE_MAX (PASS threshold on optimized ATE RMSE in m, default 0.5)
set -o pipefail
BAG=${BAG:-/data/V1_02_medium.bag}
OUT=${OUT:-/out}
RATE=${RATE:-1.0}
ATE_MAX=${ATE_MAX:-0.5}
SHARE=/usr/home/ws/src/maplab/applications/rovioli/share
mkdir -p "$OUT"
rm -rf "$OUT/map" "$OUT/map_opt" "$OUT"/*.csv
fail() { echo "[demo] $*"; echo "[demo] RESULT: FAIL"; exit 1; }
[ -s "$BAG" ] || fail "bag not found: $BAG (run docker/fetch_euroc.sh <dir> on the host and mount it at /data)"

PORT=$(echo "$ROS_MASTER_URI" | sed -E 's|.*:([0-9]+).*|\1|')
roscore -p "$PORT" > "$OUT/roscore.log" 2>&1 &
RC=$!
trap 'kill $RC 2>/dev/null' EXIT
for i in $(seq 30); do rostopic list >/dev/null 2>&1 && break; sleep 1; done

echo "[demo] 1/3 ROVIOLI on $(basename "$BAG") (rate $RATE)"
T0=$(date +%s)
rosrun rovioli rovioli \
  --alsologtostderr=1 --v=1 \
  --sensor_calibration_file="$SHARE/euroc-mono.yaml" \
  --datasource_type=rosbag --datasource_rosbag="$BAG" \
  --vio_rosbag_realtime_playback_rate="$RATE" \
  --save_map_folder="$OUT/map" --overwrite_existing_map=true \
  --optimize_map_to_localization_map=false \
  --map_builder_save_image_as_resources=false \
  --rovio_enable_frame_visualization=false \
  --publish_debug_markers=false \
  > "$OUT/rovioli.log" 2>&1
RV=$?
echo "[demo] rovioli exit $RV after $(( $(date +%s) - T0 )) s"
grep -E "Saving map|saved|Map stats|error|Error|FATAL" "$OUT/rovioli.log" | tail -5
[ -d "$OUT/map/vi_map" ] || fail "no VI map written (see $OUT/rovioli.log)"

echo "[demo] 2/3 maplab console batch: optvi + loop closure"
cat > "$OUT/batch.yaml" <<EOF
vi_map_folder_paths:
  - $OUT/map
commands:
  - load --map_folder=<CURRENT_VIMAP_FOLDER>
  - ms
  - ettc --pose_export_file=$OUT/traj_rovioli.csv --csv_export_format=rpg
  - rtl
  - optvi --ba_num_iterations=50
  - lc
  - optvi --ba_num_iterations=50
  - ms
  - ettc --pose_export_file=$OUT/traj_optimized.csv --csv_export_format=rpg
  - save --map_folder=$OUT/map_opt --overwrite
EOF
T0=$(date +%s)
rosrun maplab_console batch_runner --batch_control_file="$OUT/batch.yaml" > "$OUT/console.log" 2>&1
BR=$?
echo "[demo] batch_runner exit $BR after $(( $(date +%s) - T0 )) s"
grep -vE "^\s*$" "$OUT/console.log" | grep -E "Running command|^\s+Binary|- Vertices|- Distance|- Loop-closure edges|localized [0-9]+/|Merged [0-9]+ landmark" \
  | sed -E 's/^I[0-9]+ [0-9:.]+ +[0-9]+ [^]]+\] //'
grep -E "outlier-rejection-solver.h:57\] +(0|50) " "$OUT/console.log" | awk '{print "  BA iter "$5": cost "$6}'
[ -s "$OUT/traj_optimized.csv" ] || fail "no optimized trajectory exported (see $OUT/console.log)"

echo "[demo] 3/3 ATE vs Vicon ground truth"
python /usr/home/eval_ate.py "$BAG" "$OUT" "$ATE_MAX" | tee "$OUT/ate.txt"
grep -q "ATE_OK" "$OUT/ate.txt" || fail "ATE check failed"
echo "[demo] RESULT: PASS"
