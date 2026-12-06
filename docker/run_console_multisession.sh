#!/bin/bash
# Second scenario of the paper's EuRoC experiment (Sec. IV-B): the per-robot maps built by the
# maplab_node instances (saved on shutdown under $OUT/maplab_node/<robot>) are merged OFFLINE in the
# maplab console (multi-session workflow of docs/pages/tutorials-maplab/basics/H_Preparing-a-multi-session-map.md):
#   load_merge_all_maps -> sbk (first mission anchors) -> aam (anchor all missions) -> relax -> lc -> optvi
# then per-mission trajectories -> ATE vs ground truth (same evaluation as the server run).
# Run after run_server_demo.sh with the same OUT/DATA/ROBOTS. Prints "[console] RESULT: PASS|FAIL".
set -o pipefail
ROBOTS=${ROBOTS:-"mh4:MH_04_difficult.bag mh5:MH_05_difficult.bag"}
DATA=${DATA:-/data}; OUT=${OUT:-/out}; ATE_MAX=${ATE_MAX:-0.3}
C=$OUT/console_ms
fail() { echo "[console] $*"; echo "[console] RESULT: FAIL"; exit 1; }
rm -rf "$C"; mkdir -p "$C/maps"
for r in $ROBOTS; do
  slot=${r%%:*}
  ls -d "$OUT/maplab_node/$slot"/submap_* >/dev/null 2>&1 || fail "no maplab_node submaps for $slot in $OUT/maplab_node/$slot"
done
PORT=$(echo "$ROS_MASTER_URI" | sed -E 's|.*:([0-9]+).*|\1|')
roscore -p "$PORT" > "$C/roscore.log" 2>&1 &
RC=$!; trap 'kill $RC 2>/dev/null' EXIT
for i in $(seq 30); do rostopic list >/dev/null 2>&1 && break; sleep 1; done
T0=$(date +%s)
for r in $ROBOTS; do
  slot=${r%%:*}
  cat > "$C/batch_$slot.yaml" <<EOL
vi_map_folder_paths:
  - $OUT/maplab_node/$slot
commands:
  - load_merge_all_submaps --maps_folder=<CURRENT_VIMAP_FOLDER> --target_map_key=$slot
  - lc
  - optvi --ba_num_iterations=20
  - save --map_folder=$C/maps/$slot --overwrite
EOL
  rosrun maplab_console batch_runner --batch_control_file="$C/batch_$slot.yaml" > "$C/console_$slot.log" 2>&1
  echo "[console] session $slot: exit $?, $(grep -oE "localized [0-9]+/[0-9]+ vertices" "$C/console_$slot.log" | tail -1)"
  [ -d "$C/maps/$slot/vi_map" ] || fail "session map $slot not saved (see $C/console_$slot.log)"
done
cat > "$C/batch.yaml" <<EOL
vi_map_folder_paths:
  - $C/maps
commands:
  - load_merge_all_maps --maps_folder=<CURRENT_VIMAP_FOLDER>
  - ms
  - sbk
  - aam
  - print_baseframes
  - relax
  - lc
  - optvi --ba_num_iterations=20
  - ms
  - export_mission_info --mission_info_export_path=$C/missions.yaml
  - save --map_folder=$C/merged --overwrite
EOL
rosrun maplab_console batch_runner --batch_control_file="$C/batch.yaml" > "$C/console_info.log" 2>&1
echo "[console] batch exit $? after $(( $(date +%s) - T0 )) s (host: $(uptime | sed 's/.*load/load/'))"
grep -E "Running command|^Mission [0-9]|Vertices:|Loop-closure:|T_G_M|localized [0-9]+/|Merged [0-9]+ landmark" "$C/console_info.log" \
  | sed -E 's/^I[0-9]+ [0-9:.]+ +[0-9]+ [^]]+\] //' | sed 's/^/    /' | tail -30
IDS=$(grep -oE "id: [0-9a-f]+" "$C/missions.yaml" 2>/dev/null | awk '{print $2}')
[ -n "$IDS" ] || fail "no missions exported"
{ echo "vi_map_folder_paths:"; echo "  - $C/merged"; echo "commands:"; echo "  - load --map_folder=<CURRENT_VIMAP_FOLDER>"
  for id in $IDS; do echo "  - ettc --map_mission=$id --pose_export_file=$C/traj_$id.csv --csv_export_format=rpg"; done
} > "$C/batch_export.yaml"
rosrun maplab_console batch_runner --batch_control_file="$C/batch_export.yaml" > "$C/console_export.log" 2>&1
BAGLIST=""; for r in $ROBOTS; do BAGLIST="$BAGLIST $DATA/${r#*:}"; done
python /usr/home/eval_multi_ate.py --out "$C" --ate-max "$ATE_MAX" --bags $BAGLIST | tee "$C/ate.txt"
grep -q "ATE_OK" "$C/ate.txt" || fail "ATE check failed"
echo "[console] RESULT: PASS"
