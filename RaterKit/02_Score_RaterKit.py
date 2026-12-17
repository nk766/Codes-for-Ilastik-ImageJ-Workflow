#!/usr/bin/env python3
"""Score the rater kit (Iba1 / CD86 validation, BRB-D-26-01803 revision).

Usage:
    python3 02_Score_RaterKit.py /path/to/RaterKit [--radius 13] [--edge 10] [--min-raters 2]

Reads RaterKit/key (written by 00_Prepare_RaterKit.ijm) and RaterKit/rater/results (written by 01_Rate.ijm).
Writes tables and a summary to RaterKit/key/scores/.

All distances are in pixels. 13 px is about 5 um at 2.643 px/um.
Needs: numpy, pandas, scipy, pillow  (pip install numpy pandas scipy pillow)
"""
import argparse
import itertools
from pathlib import Path

import numpy as np
import pandas as pd
from PIL import Image
from scipy.optimize import linear_sum_assignment
from scipy import ndimage as ndi

T1_SHORT = {
    "One cell": "one cell",
    "Fragment of a cell": "fragment",
    "Several cells merged": "merged",
    "No cell": "no cell",
    "Cannot tell": "cannot tell",
}
T2_SHORT = {"CD86-positive": "positive", "CD86-negative": "negative", "Cannot tell": "cannot tell"}


def shorten(ans, table):
    for k, v in table.items():
        if str(ans).startswith(k):
            return v
    return str(ans)


# ---------------------------------------------------------------- agreement statistics
def fleiss_kappa(df):
    """df: items x raters, categorical labels, no missing values."""
    cats = sorted(pd.unique(df.values.ravel()))
    n = df.shape[1]
    if n < 2 or len(df) == 0:
        return np.nan
    counts = np.stack([(df.values == c).sum(axis=1) for c in cats], axis=1)
    p_j = counts.sum(axis=0) / counts.sum()
    P_i = ((counts * (counts - 1)).sum(axis=1)) / (n * (n - 1))
    P_bar, P_e = P_i.mean(), (p_j ** 2).sum()
    return np.nan if P_e == 1 else (P_bar - P_e) / (1 - P_e)


def cohen_kappa(a, b):
    a, b = np.asarray(a), np.asarray(b)
    cats = sorted(set(a) | set(b))
    if len(a) == 0:
        return np.nan
    po = (a == b).mean()
    pe = sum((a == c).mean() * (b == c).mean() for c in cats)
    return np.nan if pe == 1 else (po - pe) / (1 - pe)


def majority(row, min_votes):
    vc = row.value_counts()
    if len(vc) and vc.iloc[0] >= min_votes and (len(vc) == 1 or vc.iloc[0] > vc.iloc[1]):
        return vc.index[0]
    return "no majority"


# ---------------------------------------------------------------- point matching
def match(a, b, r):
    """Optimal one-to-one matching of point sets a, b (n x 2) within radius r. Returns list of (i, j)."""
    if len(a) == 0 or len(b) == 0:
        return []
    d = np.linalg.norm(a[:, None, :] - b[None, :, :], axis=2)
    cost = np.where(d <= r, d, 1e6)
    ri, ci = linear_sum_assignment(cost)
    return [(i, j) for i, j in zip(ri, ci) if d[i, j] <= r]


def prf(n_tp, n_det, n_gt):
    p = n_tp / n_det if n_det else np.nan
    rc = n_tp / n_gt if n_gt else np.nan
    f = 2 * n_tp / (n_det + n_gt) if (n_det + n_gt) else np.nan
    return p, rc, f


def inside(pts, size, edge):
    if len(pts) == 0:
        return pts
    m = (pts[:, 0] >= edge) & (pts[:, 1] >= edge) & (pts[:, 0] < size - edge) & (pts[:, 1] < size - edge)
    return pts[m]


def consensus(points_by_rater, r, min_raters):
    """Union of pairwise optimal matches; a cluster that holds points of >= min_raters raters is one reference cell."""
    raters = list(points_by_rater)
    nodes = [(rt, i) for rt in raters for i in range(len(points_by_rater[rt]))]
    parent = {n: n for n in nodes}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for ra, rb in itertools.combinations(raters, 2):
        for i, j in match(points_by_rater[ra], points_by_rater[rb], r):
            parent[find((ra, i))] = find((rb, j))
    clusters = {}
    for n in nodes:
        clusters.setdefault(find(n), []).append(n)
    out = []
    for members in clusters.values():
        if len({m[0] for m in members}) >= min_raters:
            out.append(np.mean([points_by_rater[m[0]][m[1]] for m in members], axis=0))
    return np.array(out).reshape(-1, 2)


# ---------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("kit")
    ap.add_argument("--radius", type=float, default=13, help="match radius in px (default 13 = ~5 um)")
    ap.add_argument("--edge", type=float, default=10, help="ignore points within this many px of the crop border")
    ap.add_argument("--min-raters", type=int, default=2, help="raters needed for a reference cell / majority")
    ap.add_argument("--thresholds", default="20,40,60,80,100,120",
                    help="Iba1 probability thresholds (0-255) for the object-based T3 scoring; needs key/masks/<crop>_Iba1prob.tif")
    ap.add_argument("--tol", type=float, default=10, help="a click counts for an object if it lies within this many px of it")
    ap.add_argument("--sizes", default="10,35,70,140,210,350",
                    help="minimum object sizes (px) to test for cc and ws, comma-separated (1 px = 0.143 um2)")
    a = ap.parse_args()

    kit = Path(a.kit)
    key, res = kit / "key", kit / "rater" / "results"
    out = key / "scores"
    out.mkdir(exist_ok=True)
    lines = [f"# Rater kit scores\n\nmatch radius {a.radius:g} px, edge margin {a.edge:g} px, "
             f"reference = at least {a.min_raters} raters\n"]

    # ---------------- T1 object audit
    t1 = load(res, "T1")
    if t1 is not None:
        t1["label"] = t1["answer"].map(lambda s: shorten(s, T1_SHORT))
        wide = t1.pivot_table(index="code", columns="rater", values="label", aggfunc="first")
        full = wide.dropna()
        key1 = pd.read_csv(key / "objects_T1.csv")
        wide["majority"] = full.apply(lambda r: majority(r, a.min_raters), axis=1)
        wide = wide.join(key1.set_index("code")[["section", "region", "area_px"]])
        wide.to_csv(out / "T1_objects.csv")
        lines.append("## T1 object audit\n")
        lines.append(f"{len(full)} objects rated by all {full.shape[1]} raters; Fleiss' kappa {fleiss_kappa(full):.2f}")
        lines.append(pairwise_kappa(full))
        tab = pd.crosstab(wide["region"], wide["majority"], margins=True)
        pct = (pd.crosstab(wide["region"], wide["majority"], normalize="index", margins=True) * 100).round(1)
        lines.append("\nMajority label, counts:\n\n" + md(tab))
        lines.append("\nMajority label, % of objects:\n\n" + md(pct))
        sizes = wide.groupby("majority")["area_px"].describe()[["count", "25%", "50%", "75%"]]
        lines.append("\nObject area (px) by majority label (useful to set a size filter):\n\n" + md(sizes.round(0)))

    # ---------------- T2 CD86 call
    t2 = load(res, "T2")
    if t2 is not None:
        t2["label"] = t2["answer"].map(lambda s: shorten(s, T2_SHORT))
        wide = t2.pivot_table(index="code", columns="rater", values="label", aggfunc="first")
        full = wide.dropna()
        key2 = pd.read_csv(key / "objects_T2.csv").set_index("code")
        wide["majority"] = full.apply(lambda r: majority(r, a.min_raters), axis=1)
        wide = wide.join(key2[["section", "region", "area_px", "overlap_px", "overlap_fraction"]])
        wide.to_csv(out / "T2_objects.csv")
        lines.append("\n## T2 CD86 call\n")
        lines.append(f"{len(full)} objects rated by all {full.shape[1]} raters; Fleiss' kappa {fleiss_kappa(full):.2f}")
        lines.append(pairwise_kappa(full))
        ref = wide[wide["majority"].isin(["positive", "negative"])]
        rows = []
        for name, thr in [("any pixel overlap (> 0)", 0.0), ("overlap fraction >= 0.10", 0.10),
                          ("overlap fraction >= 0.25", 0.25), ("overlap fraction >= 0.50", 0.50)]:
            pred = np.where(ref["overlap_fraction"] > thr if thr == 0 else ref["overlap_fraction"] >= thr, "positive", "negative")
            truth = ref["majority"].values
            tp = ((pred == "positive") & (truth == "positive")).sum()
            tn = ((pred == "negative") & (truth == "negative")).sum()
            sens = tp / (truth == "positive").sum() if (truth == "positive").any() else np.nan
            spec = tn / (truth == "negative").sum() if (truth == "negative").any() else np.nan
            rows.append([name, len(ref), round(sens, 2), round(spec, 2), round(cohen_kappa(pred, truth), 2)])
        lines.append("\nPixel-overlap rule vs raters' majority call (objects with a clear majority):\n\n" +
                     md(pd.DataFrame(rows, columns=["rule", "n", "sensitivity", "specificity", "kappa"]), index=False))

    # ---------------- T3 cell clicking and counting methods
    p3 = sorted(res.glob("*_T3_points.csv"))
    if p3:
        crops = pd.read_csv(key / "crops.csv").set_index("code")
        pts = {f.name.split("_T3_points")[0]: pd.read_csv(f) for f in p3}
        done = {r: set(pd.read_csv(res / f"{r}_T3.csv")["code"]) for r in pts if (res / f"{r}_T3.csv").exists()}
        raters = sorted(done)
        crop_codes = [c for c in crops.index if all(c in done[r] for r in raters)]
        base_methods = sorted(p.name for p in (key / "methods").iterdir() if p.is_dir())
        sizes = [int(x) for x in a.sizes.split(",") if x.strip()]
        # cc and ws are re-scored at each minimum size by filtering their objects on Area (no re-segmentation needed)
        methods = []
        for m in base_methods:
            if m in ("cc", "ws"):
                methods += [f"{m}>={n}px" for n in sizes]
            else:
                methods.append(m)
        per_crop, rater_rows = [], []
        tot = {m: [0, 0, 0] for m in methods}
        human = {r: [0, 0, 0] for r in raters}
        pair_f1 = []
        for c in crop_codes:
            size = crops.loc[c, "size"]
            by_r = {r: inside(pts[r].loc[pts[r]["code"] == c, ["x", "y"]].to_numpy(float), size, a.edge) for r in raters}
            ref = consensus(by_r, a.radius, a.min_raters)
            row = {"code": c, "section": crops.loc[c, "section"], "region": crops.loc[c, "region"], "reference": len(ref)}
            for r in raters:
                row[f"n_{r}"] = len(by_r[r])
                others = {o: by_r[o] for o in raters if o != r}
                ref_o = consensus(others, a.radius, min(a.min_raters, len(others))) if others else ref
                tp = len(match(by_r[r], ref_o, a.radius))
                human[r] = [human[r][0] + tp, human[r][1] + len(by_r[r]), human[r][2] + len(ref_o)]
            for ra, rb in itertools.combinations(raters, 2):
                tp = len(match(by_r[ra], by_r[rb], a.radius))
                pair_f1.append(prf(tp, len(by_r[ra]), len(by_r[rb]))[2])
            for m in methods:
                mname, minsz = (m.split(">=")[0], int(m.split(">=")[1][:-2])) if ">=" in m else (m, 0)
                f = key / "methods" / mname / f"{c}.csv"
                det = inside(read_xy(f, minsz), size, a.edge) if f.exists() else np.empty((0, 2))
                tp = len(match(det, ref, a.radius))
                tot[m] = [tot[m][0] + tp, tot[m][1] + len(det), tot[m][2] + len(ref)]
                row[f"{m}_count"] = len(det)
                row[f"{m}_F1"] = round(prf(tp, len(det), len(ref))[2], 3)
            per_crop.append(row)
        pc = pd.DataFrame(per_crop)
        pc.to_csv(out / "T3_crops.csv", index=False)
        lines.append("\n## T3 cell clicking\n")
        lines.append(f"{len(crop_codes)} crops clicked by all of {', '.join(raters)}; "
                     f"{int(pc['reference'].sum())} reference cells.")
        if pair_f1:
            lines.append(f"Agreement between raters (pairwise F1): mean {np.nanmean(pair_f1):.2f}, "
                         f"range {np.nanmin(pair_f1):.2f} to {np.nanmax(pair_f1):.2f}.")
        rows = []
        for r in raters:
            p, rc, f1 = prf(*human[r])
            rows.append([f"rater {r} (vs. the others)", human[r][1], human[r][2], p, rc, f1, np.nan])
        for m in methods:
            p, rc, f1 = prf(*tot[m])
            bias = 100 * (pc[f"{m}_count"] - pc["reference"]) / pc["reference"].replace(0, np.nan)
            rows.append([m, tot[m][1], tot[m][2], p, rc, f1, np.nanmean(bias)])
        tab = pd.DataFrame(rows, columns=["method", "detections", "reference cells", "precision", "recall", "F1",
                                          "mean count bias %"]).round(2)
        lines.append("\nPooled over crops (cc = connected components as published, scored at each minimum size; ws = + watershed; "
                     "otsu = Otsu on raw Iba1, no ilastik; add more methods as key/methods/<name>/<crop>.csv):\n\n"
                     + md(tab, index=False))
        ba = []
        for m in methods:
            d = pc[f"{m}_count"] - pc["reference"]
            ba.append([m, d.mean(), d.mean() - 1.96 * d.std(ddof=1), d.mean() + 1.96 * d.std(ddof=1)])
        lines.append("\nCount agreement per crop, Bland-Altman (detections minus reference):\n\n" +
                     md(pd.DataFrame(ba, columns=["method", "bias", "lower LoA", "upper LoA"]).round(1), index=False))

        # ---- object-based scoring of the published pipeline: an object is correct if a reference cell lies on it
        thr_list = [int(x) for x in a.thresholds.split(",") if x.strip()]
        ref_by_crop = {}
        for c in crop_codes:
            size = crops.loc[c, "size"]
            by_r = {r: inside(pts[r].loc[pts[r]["code"] == c, ["x", "y"]].to_numpy(float), size, a.edge) for r in raters}
            ref_by_crop[c] = consensus(by_r, a.radius, a.min_raters)
        grid = []
        for c in crop_codes:
            pf, mf = key / "masks" / f"{c}_Iba1prob.tif", key / "masks" / f"{c}_Iba1mask.tif"
            if pf.exists():
                prob = np.array(Image.open(pf)); masks = {t: prob >= t for t in thr_list}
            elif mf.exists():
                masks = {"published": np.array(Image.open(mf)) > 0}
            else:
                continue
            for t, m in masks.items():
                for n in sizes:
                    r = object_eval(m, ref_by_crop[c], n, a.tol, a.edge)
                    r.update(crop=c, region=crops.loc[c, "region"], threshold=t, min_px=n)
                    grid.append(r)
        if grid:
            G = pd.DataFrame(grid)
            G.to_csv(out / "T3_object_based.csv", index=False)
            S = G.groupby(["threshold", "min_px"]).apply(summ_obj).reset_index()
            best = S.sort_values("F1", ascending=False).iloc[0]
            lines.append("\n### Object-based scoring of the published pipeline\n")
            lines.append(f"An object counts as correct if a reference cell lies on it or within {a.tol:g} px; an object holding k reference cells counts once (k-1 merged cells are missed). "
                         "Threshold 'published' means the saved mask (probability crops not available).\n")
            lines.append(md(S, index=False))
            lines.append(f"\nBest F1: threshold {best['threshold']}, minimum size {int(best['min_px'])} px "
                         f"(F1 {best['F1']}, precision {best['precision']}, recall {best['recall']}, count bias {best['count_bias_pct']} %).")
            R = G.groupby(["region", "threshold", "min_px"]).apply(summ_obj).reset_index()
            lines.append("\nBy region:\n\n" + md(R, index=False))

    (out / "summary.md").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    print(f"\nWritten to {out}")


def object_eval(mask, p, minsz, tol, edge):
    """Objects = 8-connected components >= minsz px. Reference points within tol px of an object belong to it."""
    lab, n = ndi.label(mask, structure=np.ones((3, 3)))
    if n:
        sz = ndi.sum(np.ones_like(lab), lab, index=np.arange(1, n + 1))
        keep = np.zeros(n + 1, bool); keep[1:] = sz >= minsz
        lab = np.where(keep[lab], lab, 0)
    H, W = mask.shape
    if (lab > 0).any():
        dist, (iy, ix) = ndi.distance_transform_edt(lab == 0, return_indices=True)
        nearest = lab[iy, ix]
    else:
        dist, nearest = np.full(lab.shape, np.inf), lab
    if len(p):
        yy = np.clip(p[:, 1].round().astype(int), 0, H - 1); xx = np.clip(p[:, 0].round().astype(int), 0, W - 1)
        hit = np.where(dist[yy, xx] <= tol, nearest[yy, xx], 0)
    else:
        hit = np.array([], int)
    ids = np.unique(lab[lab > 0])
    if len(ids):
        com = np.array(ndi.center_of_mass(lab > 0, lab, ids)).reshape(-1, 2) + 0.5   # ImageJ convention: pixel centre = index + 0.5
        ids = ids[(com[:, 0] >= edge) & (com[:, 0] < H - edge) & (com[:, 1] >= edge) & (com[:, 1] < W - edge)]
    cp = pd.Series(hit[hit > 0]).value_counts()
    tp = sum(1 for i in ids if cp.get(i, 0) >= 1)
    merged = int(sum(max(0, cp.get(i, 0) - 1) for i in ids))
    return dict(cells=len(p), objects=len(ids), TP=tp, FP=len(ids) - tp, FN=int((hit == 0).sum()) + merged, merged=merged)


def summ_obj(g):
    tp, fp, fn, cells, obj = g.TP.sum(), g.FP.sum(), g.FN.sum(), g.cells.sum(), g.objects.sum()
    pr = tp / (tp + fp) if tp + fp else np.nan
    rc = (cells - fn) / cells if cells else np.nan
    f1 = 2 * pr * rc / (pr + rc) if (pr + rc) else 0
    return pd.Series(dict(cells=int(cells), objects=int(obj), precision=round(pr, 2), recall=round(rc, 2), F1=round(f1, 2),
                          count_bias_pct=round((obj - cells) / cells * 100) if cells else np.nan))


def md(df, index=True):
    """Markdown table without extra packages."""
    d = df.reset_index() if index else df
    cols = [str(c) for c in d.columns]
    rows = [["" if (isinstance(v, float) and np.isnan(v)) else str(v) for v in r] for r in d.itertuples(index=False)]
    return "\n".join(["| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)] + ["| " + " | ".join(r) + " |" for r in rows])


def load(res, task):
    frames = []
    for f in sorted(res.glob(f"*_{task}.csv")):
        d = pd.read_csv(f)
        if len(d):
            d["rater"] = f.name.split(f"_{task}")[0]
            frames.append(d)
    return pd.concat(frames) if frames else None


def read_xy(f, min_area=0):
    d = pd.read_csv(f)
    d.columns = [c.strip() for c in d.columns]
    if len(d) and min_area and "Area" in d.columns:
        d = d[d["Area"] >= min_area]
    return d[["X", "Y"]].to_numpy(float) if len(d) else np.empty((0, 2))


def pairwise_kappa(full):
    ks = [f"{a}-{b} {cohen_kappa(full[a], full[b]):.2f}" for a, b in itertools.combinations(full.columns, 2)]
    return "Pairwise Cohen's kappa: " + ", ".join(ks) if ks else ""


if __name__ == "__main__":
    main()
