#!/usr/bin/env python
# ATE (position RMSE after SE3 / Sim3 Umeyama alignment) of maplab trajectories vs. the
# ground truth stored in a EuRoC bag (Vicon TransformStamped, or Leica PointStamped for MH_*).
# Usage: eval_ate.py <bag> <out dir with traj_*.csv (rpg format)> <max ATE [m] for PASS>
from __future__ import print_function
import sys, os
import numpy as np
import rosbag

bag_path, out, ate_max = sys.argv[1], sys.argv[2], float(sys.argv[3])

gt = []
with rosbag.Bag(bag_path) as bag:
    info = bag.get_type_and_topic_info().topics
    topic = None
    for t, v in info.items():
        if v.msg_type in ('geometry_msgs/TransformStamped', 'geometry_msgs/PointStamped'):
            topic = t
    for _, m, _ in bag.read_messages(topics=[topic]):
        s = m.header.stamp.to_sec()
        p = m.transform.translation if hasattr(m, 'transform') else m.point
        gt.append((s, p.x, p.y, p.z))
gt = np.array(gt)
print('[ate] ground truth: %s, %d poses, %.1f s' % (topic, len(gt), gt[-1, 0] - gt[0, 0]))


def umeyama(src, dst, scale):
    mu_s, mu_d = src.mean(0), dst.mean(0)
    xs, xd = src - mu_s, dst - mu_d
    U, D, Vt = np.linalg.svd(xd.T.dot(xs) / len(src))
    S = np.eye(3)
    if np.linalg.det(U) * np.linalg.det(Vt) < 0:
        S[2, 2] = -1
    R = U.dot(S).dot(Vt)
    c = np.trace(np.diag(D).dot(S)) / xs.var(0).sum() if scale else 1.0
    t = mu_d - c * R.dot(mu_s)
    return c, R, t


ok = True
for name in ('rovioli', 'optimized'):
    f = os.path.join(out, 'traj_%s.csv' % name)
    if not os.path.exists(f):
        print('[ate] %s: missing %s' % (name, f)); ok = False; continue
    est = np.loadtxt(f, comments='#')
    idx = np.searchsorted(gt[:, 0], est[:, 0])
    idx = np.clip(idx, 1, len(gt) - 1)
    prev = np.abs(gt[idx - 1, 0] - est[:, 0]) < np.abs(gt[idx, 0] - est[:, 0])
    idx = idx - prev
    keep = np.abs(gt[idx, 0] - est[:, 0]) < 0.02
    P, G = est[keep, 1:4], gt[idx[keep], 1:4]
    length = np.linalg.norm(np.diff(G, axis=0), axis=1).sum()
    res = {}
    for scale in (False, True):
        c, R, t = umeyama(P, G, scale)
        err = np.linalg.norm((c * R.dot(P.T)).T + t - G, axis=1)
        res[scale] = (np.sqrt((err ** 2).mean()), err.max(), c)
    print('[ate] %-9s: %4d poses (%d matched), path %.1f m, ATE RMSE SE3 %.3f m (max %.3f), Sim3 %.3f m (scale %.3f)'
          % (name, len(est), keep.sum(), length, res[False][0], res[False][1], res[True][0], res[True][2]))
    if name == 'optimized' and not (keep.sum() > 50 and res[False][0] < ate_max):
        ok = False
print('ATE_OK' if ok else 'ATE_BAD (threshold %.2f m)' % ate_max)
