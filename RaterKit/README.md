# Rater kit

The rater kit checks the outputs of the Ilastik–ImageJ workflow against blinded human raters on your own images. It answers three questions: what the counted objects are, how well the pixel-overlap readout predicts a cell-level call, and how many of the cells a rater would count are found by the workflow. The analysis macros of the workflow are not changed.

| File | Run by | Purpose |
|---|---|---|
| `00_Prepare_RaterKit.ijm` | the person running the study, once | samples sections, objects and image crops and builds the kit |
| `01_Rate.ijm` | each rater | shows the images in random order and records the answers |
| `02_Score_RaterKit.py` | the person running the study | agreement between raters and accuracy of the workflow output |

Requirements: Fiji (tested with ImageJ 1.54p), Python 3 with `numpy pandas scipy pillow`.

## 1. Build the kit

Fiji > Plugins > Macros > Run... > `00_Prepare_RaterKit.ijm`. The dialog asks for

- the raw parent folder (one subfolder per animal, each with the `Exported data` folder and ROI sets written by the workflow),
- the folders of the probability maps for the two markers (red channel = positive class),
- an output folder, in which `RaterKit/` is created,
- thresholds and minimum object size as used in the analysis,
- the names of the ROIs to sample from, as stored in the ROI sets,
- a random seed and a list of images to exclude (images used for classifier training should always be excluded).

One section is drawn at random from each group; the group is the part of the animal folder name before the first underscore. Display contrast is set automatically (median to 99.9th percentile of each ROI; for the clicking crops, median to 99.5th percentile of each crop), so raters do not adjust anything. The macro opens one section at a time; give Fiji enough memory for your images (Edit > Options > Memory & Threads).

```
RaterKit/
  rater/   give this folder to the raters (T1, T2, T3, results/)
  key/     keep this folder; it records where every object and crop comes from
```

## 2. Rate

Each rater runs `01_Rate.ijm`, selects the `rater` folder, enters a code (e.g. initials) and picks a task. Answers are saved after every image, so a task can be interrupted.

- **T1, object audit** (about 10 min): the outline of one workflow object on the marker and DAPI channels. Answer: one cell, fragment of a cell, several cells merged, no cell, or cannot tell.
- **T2, marker call** (about 5 min): a three-channel tile around one object. Answer: positive, negative, or cannot tell.
- **T3, cell clicking** (about 30 min): click every nucleus that lies clearly inside a marker-positive cell body, one click per cell; if unsure, do not click.

## 3. Score

```
python3 02_Score_RaterKit.py /path/to/RaterKit
```

Results are written to `RaterKit/key/scores/` (`summary.md` and CSV tables):

- Fleiss' and pairwise Cohen's κ for T1 and T2, majority labels and object area per label (useful to choose a minimum object size),
- sensitivity, specificity and κ of pixel-overlap rules against the raters' majority (T2),
- reference cells (positions marked by at least two raters), pairwise F1 between raters, and object-based precision, recall, F1 and count bias of the workflow masks for every combination of threshold and minimum size (T3).

Options: `--radius` (matching radius in px, default 13), `--tol` (distance at which a click counts for an object, default 10), `--thresholds`, `--sizes`, `--min-raters`. All distances and areas are in pixels, as in the workflow macros.

The validation data of the publication (crops, objects, masks and pseudonymised rater answers) are archived on Zenodo together with version v1.1.0 of this repository (https://doi.org/10.5281/zenodo.25340063).
