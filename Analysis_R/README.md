# Analysis script of the publication

`Revision_Figures.R` reproduces Figures 1, 8, 9 and S2 and all statistics of the revised manuscript (Wilcoxon signed-rank tests per animal, Fleiss' and Cohen's κ, sensitivity and specificity of overlap rules, object-based precision, recall and F1, Bland–Altman, processing times).

Inputs: the `All_Data` table written by the colocalization macro, the `key` folder of the rater kit, the clicking crops (`rater/T3`), the rater answers and the images of Figures 1 and 8. The validation data are available on Zenodo. Adjust the paths in section 0 of the script and run it in R or RStudio (R ≥ 4.3; packages ggplot2, patchwork, dplyr, tidyr, png, tiff, jpeg, clue, ragg, scales; missing packages are installed on the first run).
