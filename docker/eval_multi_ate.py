#!/usr/bin/env python3
"""ATE of every mission of the maplab-server merged map against the EuRoC ground truth.

Trajectories: <out>/traj_<missionid>.csv (rpg format: t x y z qx qy qz qw, poses T_G_I in the
merged map's global frame). Each mission is matched to the bag whose ground truth overlaps it in
time. Ground truth: <bag stem>_gt.csv (EuRoC state_groundtruth_estimate0) if present,
otherwise /leica/position (Machine Hall) or /vicon/firefly_sbx/firefly_sbx (Vicon rooms).
Reports, per mission, ATE RMSE after SE3 (and Sim3) Umeyama alignment (position only) and, for all
missions together, the ATE after ONE common SE3 alignment (only meaningful if the ground truths share
a frame, e.g. the Leica frame of the Machine Hall sequences): this measures the multi-robot
consistency of the merged map. Also checks that all missions are anchored (T_G_M known).
"""
import argparse, glob, os, re, sys
import numpy as np
import rosbag

GT_TOPICS = ['/leica/position', '/vicon/firefly_sbx/firefly_sbx']


def read_gt(bag):
    csv = bag[:-4] + '_gt.csv'
    if os.path.exists(csv):  # EuRoC ASL state_groundtruth_estimate0 (IMU frame), t in ns
        d = np.loadtxt(csv, delimiter=',', comments='#')
        return os.path.basename(csv), d[:, 0] * 1e-9, d[:, 1:4]
    t, p = [], []
    with rosbag.Bag(bag) as b:
        topics = b.get_type_and_topic_info().topics
        topic = next(x for x in GT_TOPICS if x in topics)
        for _, m, _ in b.read_messages(topics=[topic]):
            t.append(m.header.stamp.to_sec())
            if hasattr(m, 'point'):
                p.append([m.point.x, m.point.y, m.point.z])
            else:
                tr = m.transform.translation
                p.append([tr.x, tr.y, tr.z])
    return topic, np.array(t), np.array(p)


def umeyama(src, dst, scale=False):
    mu_s, mu_d = src.mean(0), dst.mean(0)
    xs, xd = src - mu_s, dst - mu_d
    U, D, Vt = np.linalg.svd(xd.T @ xs / len(src))
    S = np.eye(3)
    if np.linalg.det(U) * np.linalg.det(Vt) < 0:
        S[2, 2] = -1
    R = U @ S @ Vt
    s = np.trace(np.diag(D) @ S) / xs.var(0).sum() if scale else 1.0
    return s, R, mu_d - s * R @ mu_s


def rmse(src, dst, s, R, t):
    e = dst - (s * (R @ src.T).T + t)
    return float(np.sqrt((e ** 2).sum(1).mean())), float(np.linalg.norm(e, axis=1).max())


def associate(te, tg, max_dt=0.02):
    idx = np.clip(np.searchsorted(tg, te), 1, len(tg) - 1)
    left = tg[idx - 1]; right = tg[idx]
    idx = np.where(np.abs(te - left) < np.abs(te - right), idx - 1, idx)
    ok = np.abs(tg[idx] - te) < max_dt
    return ok, idx


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--bags', nargs='+', required=True)
    ap.add_argument('--ate-max', type=float, default=0.3)
    a = ap.parse_args()
    gts = {}
    for bag in a.bags:
        topic, t, p = read_gt(bag)
        gts[os.path.basename(bag)] = (t, p)
        print('[ate] %-22s ground truth %s: %d samples, %.1f s' % (os.path.basename(bag), topic, len(t), t[-1] - t[0]))
    trajs = sorted(glob.glob(os.path.join(a.out, 'traj_*.csv')))
    known = {}
    info = os.path.join(a.out, 'console_info.log')
    if os.path.exists(info):
        mid = None
        for line in open(info):
            m = re.match(r'^Mission \d+:\s+([0-9a-f]+)', line.strip())
            if m: mid = m.group(1)
            m = re.search(r'T_G_M\s+(\w+)', line)
            if m and mid: known[mid] = m.group(1)
    ok_all = True; per = []; all_e, all_g = [], []
    for f in trajs:
        mid = os.path.basename(f)[5:-4]
        d = np.loadtxt(f, comments='#')
        if d.ndim != 2 or len(d) < 10:
            print('[ate] mission %s: too few poses' % mid[:8]); ok_all = False; continue
        best = None
        for name, (tg, pg) in gts.items():
            ov = min(d[-1, 0], tg[-1]) - max(d[0, 0], tg[0])
            if best is None or ov > best[0]:
                best = (ov, name)
        if best[0] <= 0:
            print('[ate] mission %s: no ground truth overlaps' % mid[:8]); ok_all = False; continue
        tg, pg = gts[best[1]]
        ok, idx = associate(d[:, 0], tg)
        pe, pgm = d[ok, 1:4], pg[idx[ok]]
        s, R, t = umeyama(pe, pgm)
        r, mx = rmse(pe, pgm, s, R, t)
        s7, R7, t7 = umeyama(pe, pgm, scale=True)
        r7, _ = rmse(pe, pgm, s7, R7, t7)
        path = np.linalg.norm(np.diff(pe, axis=0), axis=1).sum()
        st = known.get(mid, '?')
        print('[ate] mission %s <- %-22s %4d poses (%4d matched), path %6.1f m, ATE RMSE SE3 %.3f m (max %.3f), Sim3 %.3f m (scale %.3f), T_G_M %s'
              % (mid[:8], best[1], len(d), ok.sum(), path, r, mx, r7, s7, st))
        per.append(r); all_e.append(pe); all_g.append(pgm)
        if st != 'known':
            ok_all = False
    if not per:
        print('[ate] no trajectories'); sys.exit(1)
    mean = float(np.mean(per))
    print('[ate] missions: %d, mean per-mission ATE RMSE (SE3) %.3f m  [paper, all 11 EuRoC sequences on the server: 0.043 m average]' % (len(per), mean))
    if len(all_e) > 1:
        E, G = np.vstack(all_e), np.vstack(all_g)
        s, R, t = umeyama(E, G)
        r, mx = rmse(E, G, s, R, t)
        print('[ate] joint (one SE3 for all missions of the merged map): ATE RMSE %.3f m (max %.3f)' % (r, mx))
    if ok_all and mean < a.ate_max:
        print('ATE_OK')
    else:
        print('ATE_FAIL (all anchored: %s, mean %.3f m, threshold %.2f m)' % (ok_all, mean, a.ate_max))


if __name__ == '__main__':
    main()
