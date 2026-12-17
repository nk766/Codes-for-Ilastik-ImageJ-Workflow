# =============================================================================
# BRB-D-26-01803 – Revision
# Abbildungen und Statistik für Manuskript und Supplement
#
#   Figure 1   Übersicht (Schema, IF-Bild, Probability Map mit Zoom)
#   Figure 8   Penumbra vs. kontralateraler Kortex, pro Tier (alle 93 Schnitte)
#   Figure 9   Validierung gegen drei verblindete Rater (Rater-Kit)
#   Figure S2  Schwelle x Mindestgröße (F1, Recall, Count Bias)
#   Figure S1  nur, wenn data/macro_vs_manual.csv vorhanden ist (siehe Abschnitt 7)
#
# Dazu Tabellen (CSV) mit allen Zahlen aus Text, Tabellen und Supplement und
# eine Textdatei mit der Zusammenfassung (output/Statistik_Zusammenfassung.txt).
#
# Benutzung: in RStudio öffnen, Pfade in Abschnitt 0 prüfen, "Source" klicken.
# Laufzeit: etwa 1–3 Minuten (die objektbasierte Auswertung in Abschnitt 4
# rechnet 10 Crops x 6 Schwellen x 6 Mindestgrößen).
# =============================================================================


# ---- 0. Pfade -----------------------------------------------------------------
# Projektordner (enthält dieses Skript, data/ und output/)
PROJECT <- "/Users/noahkruck/Downloads/methoden_paper-5/Revision_R"

PATHS <- list(
  # All_Data-Tabelle des Kolokalisations-Makros (letzter Export, alle 93 Bildsätze)
  all_data      = "/Users/noahkruck/Desktop/Forschung_NCH/IL4/IL4_InputOutput/ComprehensiveResultsIba1CD86/20241014_12-02-42_All_Data.csv",
  # Ordner mit allen zeitgestempelten All_Data-Exporten (nur die Dateinamen werden gelesen)
  timing_dir    = "/Users/noahkruck/Desktop/Forschung_NCH/IL4/IL4_InputOutput/ComprehensiveResultsIba1CD86",
  # Rater-Kit: key-Ordner (crops.csv, objects_T1/T2.csv, masks/, methods/)
  key           = "/Volumes/Untitled/RaterKit/RaterKit/key",
  # Rater-Kit: T3-Crops (C01.tif ... C10.tif, Kanal 1 = Iba1, Kanal 2 = DAPI)
  t3_images     = "/Volumes/Untitled/RaterKit/RaterKit/rater/T3",
  # Antworten der Rater (LH_T1.csv, LH_T3_points.csv, ...)
  rater_results = file.path(PROJECT, "data", "rater_results"),
  # Bilder aus dem Manuskriptordner (Schema.png, RGB.png, prob.png, zoom.png, 2ROIs.png, ...)
  paper         = "/Users/noahkruck/Downloads/methoden_paper-5",
  # Ausgabe
  out           = file.path(PROJECT, "output")
)

# Einstellungen der Auswertung (wie im Rater-Kit und im Manuskript)
SET <- list(
  rois        = c(contra = "KontralateralerKortex", penumbra = "Penumbra2"),
  radius      = 13,                      # Abgleich von Klicks in px (~5 µm)
  edge        = 10,                      # Randzone der Crops in px, wird ignoriert
  tol         = 10,                      # Klick zählt für ein Objekt bis 10 px Abstand
  min_raters  = 2,                       # Referenzzelle / Mehrheit ab 2 von 3 Ratern
  thresholds  = c(20, 40, 60, 80, 100, 120),
  sizes       = c(10, 35, 70, 140, 210, 350),
  pub_thresh  = 100,                     # veröffentlichte Iba1-Schwelle
  example_size = 140,                    # Mindestgröße für Abb. 9a/b/d
  px_per_um   = 2.643,
  max_gap_min = 10                      # Intervalle > 10 min = Pausen
)

# Pixelgrößen der Abbildungen (µm pro Bildpixel) für die Maßstabsbalken.
# Alle Bilder stammen aus den 60 %-Exporten (2.643 px/µm = 0.378 µm/px). Die ROIs sind 4320 x 2052 px groß;
# daraus folgt die Skalierung der Bildschirmfotos (2ROIs.png: ROI-Rechteck 250.7 px lang; PenumbraIba1*.png:
# 1446 x 692 bzw. 1452 x 686 px für die ganze ROI). Abb. 4–7 und die T3-Crops sind in voller 60 %-Auflösung.
UM_PX <- c(native = 1 / 2.643, rois_png = (4320 / 2.643) / 250.7, penumbra_png = (1 / 2.643) / mean(c(1446 / 4320, 692 / 2052, 1452 / 4320, 686 / 2052)),
           fig1_png = (4320 / 2.643) / 250.7 / 1.20)   # RGB.png/prob.png: derselbe Schnitt wie 2ROIs.png, 1.20-fach größer (Kreuzkorrelation)


# ---- 1. Pakete ------------------------------------------------------------------
pkgs <- c("ggplot2", "patchwork", "dplyr", "tidyr", "png", "tiff", "jpeg", "clue", "ragg", "scales")
missing <- pkgs[!vapply(pkgs, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) install.packages(missing)
# ggplot2 ab 4.0 braucht patchwork ab 1.3.2
if (utils::packageVersion("ggplot2") >= "4.0.0" && utils::packageVersion("patchwork") < "1.3.2")
  install.packages("patchwork")
suppressPackageStartupMessages({
  library(ggplot2); library(patchwork); library(dplyr); library(tidyr)
})

dir.create(PATHS$out, showWarnings = FALSE, recursive = TRUE)
dir.create(file.path(PATHS$out, "tables"), showWarnings = FALSE)

COL <- c(blue = "#257de0", orange = "#f47230", aqua = "#00b894", yellow = "#f2a600",
         magenta = "#ee7fac", grey = "#bdbdbd", dark = "#222222")

theme_paper <- function(base = 8) {
  theme_classic(base_size = base) +
    theme(axis.line = element_line(linewidth = 0.3), axis.ticks = element_line(linewidth = 0.3),
          plot.title = element_text(size = base, hjust = 0),
          plot.tag = element_text(size = base + 3, face = "bold"),
          legend.key.size = unit(3, "mm"), legend.text = element_text(size = base - 1.5),
          strip.background = element_blank(), strip.text = element_text(size = base - 0.5))
}

legend_inside <- function(xy) {
  if (utils::packageVersion("ggplot2") >= "3.5.0") theme(legend.position = "inside", legend.position.inside = xy)
  else theme(legend.position = xy)
}

save_fig <- function(p, name, w_mm, h_mm) {
  f <- file.path(PATHS$out, name)
  ggsave(paste0(f, ".png"), p, width = w_mm, height = h_mm, units = "mm", dpi = 300,
         device = ragg::agg_png, bg = "white")
  ggsave(paste0(f, ".tif"), p, width = w_mm, height = h_mm, units = "mm", dpi = 600,
         device = ragg::agg_tiff, compression = "lzw", bg = "white")
  message("gespeichert: ", f, ".png / .tif")
}

LOG <- character()
say <- function(...) { txt <- paste0(...); LOG <<- c(LOG, txt); message(txt) }
write_tab <- function(df, name) write.csv(df, file.path(PATHS$out, "tables", name), row.names = FALSE)
fmt_p <- function(p) ifelse(p < 0.01, sprintf("p = %.4f", p), sprintf("p = %.2f", p))

read_tif <- function(...) suppressWarnings(tiff::readTIFF(...))   # ImageJ-Tags erzeugen harmlose Warnungen

read_img <- function(f) {
  x <- switch(tolower(tools::file_ext(f)),
              png = png::readPNG(f), jpg = jpeg::readJPEG(f), jpeg = jpeg::readJPEG(f),
              stop("Format nicht unterstützt: ", f))
  if (length(dim(x)) == 2) x <- array(rep(x, 3), c(dim(x), 3))
  if (dim(x)[3] == 4) x <- x[, , 1:3]
  x
}

# Bild als ggplot-Panel; Pixel (0-basiert) liegen bei x = Spalte, y = (Höhe - 1) - Zeile
img_panel <- function(img, title = NULL) {
  h <- dim(img)[1]; w <- dim(img)[2]
  ggplot() +
    annotation_raster(img, xmin = -0.5, xmax = w - 0.5, ymin = -0.5, ymax = h - 0.5) +
    coord_fixed(xlim = c(-0.5, w - 0.5), ylim = c(-0.5, h - 0.5), expand = FALSE) +
    labs(title = title) + theme_void(base_size = 8) +
    theme(plot.title = element_text(size = 7.5, hjust = 0, margin = margin(b = 2)),
          plot.tag = element_text(size = 11, face = "bold"))
}


# Maßstabsbalken unten rechts (Bildkoordinaten wie in img_panel)
scalebar <- function(img, um_per_px, len_um, col = "white", label = NULL, size = 2.3, left = FALSE) {
  h <- dim(img)[1]; w0 <- dim(img)[2]; L <- len_um / um_per_px
  # links: Balken an den linken Rand spiegeln (x -> Breite des Balkenbereichs)
  w <- if (left) 2 * 0.04 * min(w0, h) + max(L, 0.11 * w0) + 0.04 * min(w0, h) / 3 else w0
  m <- 0.04 * min(w, h); th <- max(0.012 * h, 1.5)
  if (is.null(label)) label <- if (len_um >= 1000) paste(len_um / 1000, "mm") else paste(len_um, "\u00b5m")
  bg <- if (col == "white") "black" else "white"
  list(annotate("rect", xmin = w - 2 * m - max(L, 0.11 * w), xmax = w - m / 3, ymin = m / 3, ymax = m + th + 0.11 * h,
                fill = bg, alpha = 0.55, colour = NA),
       annotate("rect", xmin = w - m - L, xmax = w - m, ymin = m, ymax = m + th, fill = col, colour = NA),
       annotate("text", x = w - m, y = m + th + 0.025 * h, label = label, colour = col, size = size, hjust = 1, vjust = 0))
}

# ---- 2. Figure 8: Penumbra vs. kontralateraler Kortex ----------------------------
raw <- read.csv(PATHS$all_data, check.names = FALSE, stringsAsFactors = FALSE)
ad <- raw |>
  transmute(section   = sub("_AF488.*$", "", .data[["Image1"]]),
            roi       = sub("^.*:", "", .data[["Image5"]]),
            iba1_count = .data[["Count1"]],
            iba1_area  = .data[["%Area1"]],
            overlap_area = .data[["%Area4"]]) |>
  mutate(animal = sub("^([^_]+_[^_]+).*$", "\\1", section),
         group  = sub("_.*$", "", section),
         condition = case_when(grepl("^Sham", group) ~ "Sham",
                               grepl("^07d", group)  ~ "TBI 7 d",
                               grepl("^28d", group)  ~ "TBI 28 d"),
         condition = factor(condition, c("Sham", "TBI 7 d", "TBI 28 d")))

say("== Datensatz ==")
say(sprintf("%d Zeilen, %d Schnitte, %d Tiere", nrow(ad), n_distinct(ad$section), n_distinct(ad$animal)))
tab_n <- ad |> distinct(animal, group, condition, section) |> count(group, condition, animal, name = "sections")
say(paste(capture.output(print(as.data.frame(count(tab_n, group, name = "animals")))), collapse = "\n"))
say(paste("Tiere mit != 3 Schnitten:", paste(tab_n$animal[tab_n$sections != 3], tab_n$sections[tab_n$sections != 3], collapse = ", ")))

animal_means <- ad |>
  filter(roi %in% SET$rois) |>
  mutate(region = factor(ifelse(roi == SET$rois["penumbra"], "Penumbra", "Contra"), c("Contra", "Penumbra"))) |>
  group_by(condition, group, animal, region) |>
  summarise(n_sections = n(), across(c(iba1_area, overlap_area, iba1_count), mean), .groups = "drop")
write_tab(animal_means, "Fig8_animal_means.csv")

paired_stats <- function(metric) {
  animal_means |>
    select(condition, animal, region, value = all_of(metric)) |>
    pivot_wider(names_from = region, values_from = value) |>
    group_by(condition) |>
    summarise(n_animals = n(),
              median_contra = median(Contra), median_penumbra = median(Penumbra),
              median_ratio = median(Penumbra / Contra),        # Median der Quotienten pro Tier (Abstract)
              ratio_of_medians = median(Penumbra) / median(Contra),
              V = unname(suppressWarnings(wilcox.test(Penumbra, Contra, paired = TRUE))$statistic),
              p = suppressWarnings(wilcox.test(Penumbra, Contra, paired = TRUE))$p.value,   # Zählwerte: Bindungen -> Normalapproximation
              .groups = "drop") |>
    mutate(metric = metric, .before = 1)
}
stats8 <- bind_rows(paired_stats("iba1_area"), paired_stats("overlap_area"), paired_stats("iba1_count"))
write_tab(stats8, "Fig8_wilcoxon.csv")
say("\n== Figure 8: Wilcoxon signed-rank, gepaart pro Tier (zweiseitig) ==")
say(paste(capture.output(print(as.data.frame(mutate(stats8, across(where(is.numeric), ~ signif(.x, 4)))))), collapse = "\n"))

paired_plot <- function(metric, ylab) {
  d <- animal_means |> select(condition, animal, region, value = all_of(metric))
  med <- d |> group_by(condition, region) |> summarise(m = median(value), .groups = "drop")
  pl <- stats8 |> filter(metric == !!metric) |>
    mutate(lab = fmt_p(p), strip = sprintf("%s\n(n = %d)", condition, n_animals),
           strip = factor(strip, strip[order(condition)]))
  d <- d |> left_join(select(pl, condition, strip), by = "condition")
  med <- med |> left_join(select(pl, condition, strip), by = "condition")
  ggplot(d, aes(region, value)) +
    geom_line(aes(group = animal), colour = "#9c9c9c", linewidth = 0.3) +
    geom_point(aes(fill = region), shape = 21, colour = "white", stroke = 0.3, size = 1.8) +
    geom_errorbar(data = med, aes(y = m, ymin = m, ymax = m), width = 0.45, linewidth = 0.6, colour = COL["dark"]) +
    geom_text(data = pl, aes(x = 1.5, y = 30, label = lab), size = 2.3, inherit.aes = FALSE) +
    facet_wrap(~ strip, nrow = 1) +
    scale_fill_manual(values = c(Contra = unname(COL["blue"]), Penumbra = unname(COL["orange"])), guide = "none") +
    scale_y_log10(limits = c(0.008, 40), breaks = c(0.01, 0.1, 1, 10), labels = c("0.01", "0.1", "1", "10")) +
    labs(x = NULL, y = ylab) +
    theme_paper() +
    theme(axis.text.x = element_text(angle = 35, hjust = 1, size = 6.5), panel.spacing = unit(2, "mm"))
}

ia <- read_img(file.path(PATHS$paper, "2ROIs.png"))
ib <- read_img(file.path(PATHS$paper, "PenumbraIba1Raw.png"))
ic <- read_img(file.path(PATHS$paper, "PenumbraIba1mask.png"))
fa <- img_panel(ia, "ROI placement") + scalebar(ia, UM_PX["rois_png"], 1000)
fb <- img_panel(ib, "Penumbra ROI, raw Iba1 channel") + scalebar(ib, UM_PX["penumbra_png"], 200)
fc <- img_panel(ic, "Same ROI, Iba1 mask") + scalebar(ic, UM_PX["penumbra_png"], 200, col = "black")
fd <- paired_plot("iba1_area", expression(Iba1^"+"~"area (% of ROI)"))
fe <- paired_plot("overlap_area", "Iba1/CD86 overlap area (% of ROI)")

ar8 <- sapply(list(fa, fb, fc), function(p) { b <- ggplot_build(p)$layout$panel_params[[1]]; diff(b$x.range) / diff(b$y.range) })
top8 <- (fa | fb | fc) + plot_layout(widths = ar8)
bottom8 <- (fd | plot_spacer() | fe) + plot_layout(widths = c(1, 0.06, 1))
fig8 <- (top8 / bottom8) + plot_layout(heights = c(0.40, 1)) +
  plot_annotation(tag_levels = "a")
save_fig(fig8, "Figure8", 180, 150)


# ---- 3. Rater-Kit: Einlesen, Kappa, T1 und T2 ------------------------------------
read_task <- function(task) {
  fs <- list.files(PATHS$rater_results, pattern = paste0("_", task, "\\.csv$"), full.names = TRUE)
  bind_rows(lapply(fs, function(f) {
    d <- read.csv(f, stringsAsFactors = FALSE)
    d$rater <- sub(paste0("_", task, "\\.csv$"), "", basename(f)); d
  }))
}
shorten <- function(x, map) {
  out <- x
  for (k in names(map)) out[startsWith(x, k)] <- map[[k]]
  out
}
T1_MAP <- c("One cell" = "one cell", "Fragment of a cell" = "fragment", "Several cells merged" = "merged",
            "No cell" = "no cell", "Cannot tell" = "cannot tell")
T2_MAP <- c("CD86-positive" = "positive", "CD86-negative" = "negative", "Cannot tell" = "cannot tell")

fleiss_kappa <- function(m) {                      # m: Items x Rater (Zeichen)
  cats <- sort(unique(as.vector(m))); n <- ncol(m)
  cnt <- sapply(cats, function(c) rowSums(m == c))
  pj <- colSums(cnt) / sum(cnt)
  Pi <- rowSums(cnt * (cnt - 1)) / (n * (n - 1))
  Pe <- sum(pj^2)
  (mean(Pi) - Pe) / (1 - Pe)
}
cohen_kappa <- function(a, b) {
  cats <- union(a, b)
  po <- mean(a == b); pe <- sum(sapply(cats, function(c) mean(a == c) * mean(b == c)))
  (po - pe) / (1 - pe)
}
majority <- function(v, min_votes = SET$min_raters) {
  tb <- sort(table(v), decreasing = TRUE)
  if (tb[1] >= min_votes && (length(tb) == 1 || tb[1] > tb[2])) names(tb)[1] else "no majority"
}
rate_wide <- function(task, map) {
  d <- read_task(task)
  d$label <- shorten(d$answer, map)
  w <- d |> select(code, rater, label) |> distinct(code, rater, .keep_all = TRUE) |>
    pivot_wider(names_from = rater, values_from = label)
  raters <- setdiff(names(w), "code")
  w <- w[complete.cases(w[raters]), ]
  w$majority <- apply(as.matrix(w[raters]), 1, majority)
  list(w = w, raters = raters)
}
pairwise_kappas <- function(w, raters) {
  cb <- combn(raters, 2)
  setNames(apply(cb, 2, function(p) cohen_kappa(w[[p[1]]], w[[p[2]]])), apply(cb, 2, paste, collapse = "-"))
}

# T1 Objekt-Audit
r1 <- rate_wide("T1", T1_MAP)
obj1 <- read.csv(file.path(PATHS$key, "objects_T1.csv"), stringsAsFactors = FALSE)
t1 <- left_join(r1$w, obj1[c("code", "section", "region", "area_px")], by = "code")
write_tab(t1, "T1_objects.csv")
k1 <- fleiss_kappa(as.matrix(t1[r1$raters])); pk1 <- pairwise_kappas(t1, r1$raters)
say("\n== T1 Objekt-Audit ==")
say(sprintf("%d Objekte, Fleiss' kappa %.2f; paarweise Cohen: %s", nrow(t1), k1,
            paste(sprintf("%s %.2f", names(pk1), pk1), collapse = ", ")))
t1_by_region <- t1 |> count(region, majority) |> group_by(region) |> mutate(pct = round(100 * n / sum(n), 1)) |> ungroup()
t1_all <- t1 |> count(majority) |> mutate(pct = round(100 * n / sum(n), 1))
write_tab(bind_rows(t1_by_region, mutate(t1_all, region = "All")), "TableS1_T1_majority.csv")
say(paste(capture.output(print(as.data.frame(t1_all))), collapse = "\n"))
t1_area <- t1 |> group_by(majority) |>
  summarise(n = n(), q25 = quantile(area_px, 0.25), median = median(area_px), q75 = quantile(area_px, 0.75))
write_tab(t1_area, "TableS2_T1_area_by_label.csv")
say(paste(capture.output(print(as.data.frame(t1_area))), collapse = "\n"))
big <- t1 |> filter(area_px >= SET$example_size)
say(sprintf("Objekte >= %d px: %d; davon one cell %.0f%%; one cell behalten: %d von %d",
            SET$example_size, nrow(big), 100 * mean(big$majority == "one cell"),
            sum(big$majority == "one cell"), sum(t1$majority == "one cell")))
t1_sizes <- lapply(SET$sizes, function(s) {
  b <- t1 |> filter(area_px >= s)
  data.frame(min_px = s, objects = nrow(b), pct_one_cell = round(100 * mean(b$majority == "one cell"), 1),
             one_cell_kept = sum(b$majority == "one cell"), one_cell_total = sum(t1$majority == "one cell"))
}) |> bind_rows()
write_tab(t1_sizes, "T1_by_min_size.csv")

# T2 CD86-Entscheidung
r2 <- rate_wide("T2", T2_MAP)
obj2 <- read.csv(file.path(PATHS$key, "objects_T2.csv"), stringsAsFactors = FALSE)
t2 <- left_join(r2$w, obj2[c("code", "section", "region", "area_px", "overlap_px", "overlap_fraction")], by = "code")
write_tab(t2, "T2_objects.csv")
k2 <- fleiss_kappa(as.matrix(t2[r2$raters])); pk2 <- pairwise_kappas(t2, r2$raters)
say("\n== T2 CD86-Entscheidung ==")
say(sprintf("%d Objekte, Fleiss' kappa %.2f; paarweise Cohen: %s", nrow(t2), k2,
            paste(sprintf("%s %.2f", names(pk2), pk2), collapse = ", ")))
ref2 <- t2 |> filter(majority %in% c("positive", "negative"))
rules <- data.frame(rule = c("Any overlap", ">= 10%", ">= 25%", ">= 50%"), thr = c(0, 0.10, 0.25, 0.50))
t2_rules <- bind_rows(lapply(seq_len(nrow(rules)), function(i) {
  thr <- rules$thr[i]
  pred <- ifelse(if (thr == 0) ref2$overlap_fraction > 0 else ref2$overlap_fraction >= thr, "positive", "negative")
  tr <- ref2$majority
  data.frame(rule = rules$rule[i], n = nrow(ref2),
             sensitivity = sum(pred == "positive" & tr == "positive") / sum(tr == "positive"),
             specificity = sum(pred == "negative" & tr == "negative") / sum(tr == "negative"),
             kappa = cohen_kappa(pred, tr))
}))
write_tab(t2_rules, "TableS3_T2_rules.csv")
say(paste(capture.output(print(mutate(t2_rules, across(where(is.numeric), ~ round(.x, 2))))), collapse = "\n"))


# ---- 4. Rater-Kit: T3 Zellen-Klicken ---------------------------------------------
# Optimale 1:1-Zuordnung zweier Punktmengen innerhalb des Radius r (Hungarian, clue)
match_pts <- function(a, b, r = SET$radius) {
  if (!nrow(a) || !nrow(b)) return(matrix(integer(), 0, 2))
  d <- sqrt(outer(a[, 1], b[, 1], "-")^2 + outer(a[, 2], b[, 2], "-")^2)
  cost <- ifelse(d <= r, d, 1e6)
  if (nrow(cost) <= ncol(cost)) {
    asg <- as.integer(clue::solve_LSAP(cost)); pr <- cbind(seq_len(nrow(cost)), asg)
  } else {
    asg <- as.integer(clue::solve_LSAP(t(cost))); pr <- cbind(asg, seq_len(ncol(cost)))
  }
  pr[d[pr] <= r, , drop = FALSE]
}
inside <- function(p, size, edge = SET$edge) {
  p[p[, 1] >= edge & p[, 2] >= edge & p[, 1] < size - edge & p[, 2] < size - edge, , drop = FALSE]
}
# Referenzzellen: Cluster aus paarweisen Zuordnungen mit Punkten von >= min_raters Ratern
consensus <- function(by_r, r = SET$radius, min_raters = SET$min_raters) {
  rid <- rep(names(by_r), sapply(by_r, nrow))
  P <- do.call(rbind, by_r); if (is.null(P) || !nrow(P)) return(matrix(numeric(), 0, 2))
  off <- cumsum(c(0, sapply(by_r, nrow)))[seq_along(by_r)]; names(off) <- names(by_r)
  parent <- seq_len(nrow(P))
  find <- function(x) { while (parent[x] != x) { parent[x] <<- parent[parent[x]]; x <- parent[x] }; x }
  for (pp in combn(names(by_r), 2, simplify = FALSE)) {
    m <- match_pts(by_r[[pp[1]]], by_r[[pp[2]]], r)
    for (k in seq_len(nrow(m))) parent[find(off[pp[1]] + m[k, 1])] <- find(off[pp[2]] + m[k, 2])
  }
  root <- sapply(seq_len(nrow(P)), find)
  out <- lapply(split(seq_len(nrow(P)), root), function(ix)
    if (length(unique(rid[ix])) >= min_raters) colMeans(P[ix, , drop = FALSE]) else NULL)
  out <- do.call(rbind, out[!sapply(out, is.null)])
  if (is.null(out)) matrix(numeric(), 0, 2) else unname(out)
}
f1_score <- function(tp, n_det, n_ref) if (n_det + n_ref) 2 * tp / (n_det + n_ref) else NA

# 8er-Nachbarschaft, Zusammenhangskomponenten (Label-Propagation, ohne Zusatzpakete)
label8 <- function(m) {
  H <- nrow(m); W <- ncol(m); idx <- which(m)
  lab <- matrix(0L, H, W); if (!length(idx)) return(lab)
  lab[idx] <- idx; BIG <- .Machine$integer.max
  repeat {
    P <- matrix(BIG, H + 2, W + 2); P[2:(H + 1), 2:(W + 1)] <- ifelse(m, lab, BIG)
    mn <- lab
    for (dy in -1:1) for (dx in -1:1) if (dy != 0 || dx != 0)
      mn <- pmin(mn, P[(2 + dy):(H + 1 + dy), (2 + dx):(W + 1 + dx)])
    mn[!m] <- 0L
    for (j in 1:4) mn[idx] <- mn[mn[idx]]          # Pointer Jumping beschleunigt die Konvergenz
    if (identical(mn, lab)) break
    lab <- mn
  }
  lab[idx] <- match(lab[idx], sort(unique(lab[idx])))
  lab
}

# Objektbasierte Bewertung: Objekt korrekt, wenn eine Referenzzelle darauf oder <= tol px daneben liegt
object_eval <- function(mask, p, minsz, tol = SET$tol, edge = SET$edge) {
  H <- nrow(mask); W <- ncol(mask)
  lab <- label8(mask)
  if (any(lab > 0)) {
    sz <- tabulate(lab[lab > 0]); small <- which(sz < minsz)
    lab[lab %in% small] <- 0L
  }
  fg <- which(lab > 0); fr <- (fg - 1) %% H; fc <- (fg - 1) %/% H      # 0-basierte Zeile/Spalte
  hit <- integer(nrow(p))
  for (k in seq_len(nrow(p))) {
    yy <- min(max(round(p[k, 2]), 0), H - 1); xx <- min(max(round(p[k, 1]), 0), W - 1)
    if (!length(fg)) break
    d2 <- (fr - yy)^2 + (fc - xx)^2; j <- which.min(d2)
    if (sqrt(d2[j]) <= tol) hit[k] <- lab[fg[j]]
  }
  ids <- sort(unique(lab[fg]))
  if (length(ids)) {
    # Schwerpunkt in ImageJ-Koordinaten (Pixelmitte = Index + 0.5), wie die Fiji-Tabellen der Methoden
    cy <- tapply(fr, lab[fg], mean) + 0.5; cx <- tapply(fc, lab[fg], mean) + 0.5
    ok <- cy >= edge & cy < H - edge & cx >= edge & cx < W - edge
    ids <- as.integer(names(cy))[ok]
  }
  cp <- table(factor(hit[hit > 0], levels = ids))
  tp <- sum(cp >= 1); merged <- sum(pmax(0, cp - 1))
  data.frame(cells = nrow(p), objects = length(ids), TP = tp, FP = length(ids) - tp,
             FN = sum(hit == 0) + merged, merged = merged)
}
summ_obj <- function(g) {
  tp <- sum(g$TP); fp <- sum(g$FP); fn <- sum(g$FN); cells <- sum(g$cells); obj <- sum(g$objects)
  pr <- tp / (tp + fp); rc <- (cells - fn) / cells
  data.frame(cells = cells, objects = obj, merged = sum(g$merged), precision = pr, recall = rc,
             F1 = 2 * pr * rc / (pr + rc), count_bias_pct = 100 * (obj - cells) / cells)
}

crops <- read.csv(file.path(PATHS$key, "crops.csv"), stringsAsFactors = FALSE)
pts_files <- list.files(PATHS$rater_results, pattern = "_T3_points\\.csv$", full.names = TRUE)
pts <- setNames(lapply(pts_files, read.csv), sub("_T3_points\\.csv$", "", basename(pts_files)))
raters3 <- sort(names(pts))
clicks <- function(r, code, size) inside(as.matrix(pts[[r]][pts[[r]]$code == code, c("x", "y")]), size)

say("\n== T3 Zellen-Klicken ==")
ref_by_crop <- list(); per_crop <- list(); pair_f1 <- c()
human <- setNames(lapply(raters3, function(r) c(tp = 0, det = 0, ref = 0)), raters3)
methods_dir <- file.path(PATHS$key, "methods")
base_methods <- if (dir.exists(methods_dir)) sort(list.dirs(methods_dir, full.names = FALSE, recursive = FALSE)) else character()
methods <- unlist(lapply(base_methods, function(m) if (m %in% c("cc", "ws")) paste0(m, ">=", SET$sizes, "px") else m))
tot <- setNames(lapply(methods, function(m) c(tp = 0, det = 0, ref = 0)), methods)
read_xy <- function(f, min_area = 0) {
  d <- read.csv(f, check.names = FALSE)
  if (nrow(d) && min_area > 0 && "Area" %in% names(d)) d <- d[d$Area >= min_area, ]
  as.matrix(d[, c("X", "Y")])
}
for (i in seq_len(nrow(crops))) {
  cc <- crops$code[i]; size <- crops$size[i]
  by_r <- setNames(lapply(raters3, clicks, code = cc, size = size), raters3)
  ref <- consensus(by_r); ref_by_crop[[cc]] <- ref
  row <- data.frame(code = cc, section = crops$section[i], region = crops$region[i], reference = nrow(ref))
  for (r in raters3) {
    row[[paste0("n_", r)]] <- nrow(by_r[[r]])
    ref_o <- consensus(by_r[setdiff(raters3, r)], min_raters = min(SET$min_raters, length(raters3) - 1))
    human[[r]] <- human[[r]] + c(nrow(match_pts(by_r[[r]], ref_o)), nrow(by_r[[r]]), nrow(ref_o))
  }
  for (pp in combn(raters3, 2, simplify = FALSE))
    pair_f1 <- c(pair_f1, f1_score(nrow(match_pts(by_r[[pp[1]]], by_r[[pp[2]]])), nrow(by_r[[pp[1]]]), nrow(by_r[[pp[2]]])))
  for (m in methods) {
    mname <- sub(">=.*$", "", m); minsz <- if (grepl(">=", m)) as.numeric(sub("^.*>=([0-9]+)px$", "\\1", m)) else 0
    f <- file.path(methods_dir, mname, paste0(cc, ".csv"))
    det <- if (file.exists(f)) inside(read_xy(f, minsz), size) else matrix(numeric(), 0, 2)
    tp <- nrow(match_pts(det, ref))
    tot[[m]] <- tot[[m]] + c(tp, nrow(det), nrow(ref))
    row[[paste0(m, "_count")]] <- nrow(det)
  }
  per_crop[[cc]] <- row
}
pc <- bind_rows(per_crop)
write_tab(pc, "TableS5_T3_per_crop.csv")
say(sprintf("%d Crops, %d Referenzzellen; paarweises F1 der Rater: Mittel %.2f, Spanne %.2f bis %.2f",
            nrow(pc), sum(pc$reference), mean(pair_f1, na.rm = TRUE), min(pair_f1, na.rm = TRUE), max(pair_f1, na.rm = TRUE)))

centroid_tab <- bind_rows(
  lapply(raters3, function(r) { h <- human[[r]]
    data.frame(method = paste("rater", r, "vs. others"), detections = h[["det"]], reference = h[["ref"]],
               precision = h[["tp"]] / h[["det"]], recall = h[["tp"]] / h[["ref"]], F1 = f1_score(h[["tp"]], h[["det"]], h[["ref"]]),
               count_bias_pct = NA, BA_mean = NA, BA_lower = NA, BA_upper = NA) }),
  lapply(methods, function(m) { h <- tot[[m]]; d <- pc[[paste0(m, "_count")]] - pc$reference
    data.frame(method = m, detections = h[["det"]], reference = h[["ref"]],
               precision = h[["tp"]] / h[["det"]], recall = h[["tp"]] / h[["ref"]], F1 = f1_score(h[["tp"]], h[["det"]], h[["ref"]]),
               count_bias_pct = 100 * (h[["det"]] - h[["ref"]]) / h[["ref"]],          # gepoolt, wie im Text
               BA_mean = mean(d), BA_lower = mean(d) - 1.96 * sd(d), BA_upper = mean(d) + 1.96 * sd(d)) }))
write_tab(centroid_tab, "TableS6_T3_centroid_methods.csv")
say("Zentroid-basierter Vergleich (Tabelle S6):")
say(paste(capture.output(print(mutate(centroid_tab, across(where(is.numeric), ~ round(.x, 2))))), collapse = "\n"))

# Objektbasiertes Gitter Schwelle x Mindestgröße
grid <- list()
for (i in seq_len(nrow(crops))) {
  cc <- crops$code[i]
  prob <- read_tif(file.path(PATHS$key, "masks", paste0(cc, "_Iba1prob.tif")), as.is = TRUE)
  for (t in SET$thresholds) {
    mk <- prob >= t
    for (s in SET$sizes)
      grid[[length(grid) + 1]] <- cbind(object_eval(mk, ref_by_crop[[cc]], s),
                                        crop = cc, region = crops$region[i], threshold = t, min_px = s)
  }
}
grid <- bind_rows(grid)
write_tab(grid, "T3_object_based_per_crop.csv")
G <- grid |> group_by(threshold, min_px) |> group_modify(~ summ_obj(.x)) |> ungroup()
GR <- grid |> group_by(region, threshold, min_px) |> group_modify(~ summ_obj(.x)) |> ungroup()
write_tab(G, "FigS2_T3_object_based_grid.csv")
write_tab(GR, "TableS4_T3_object_based_by_region.csv")
say(sprintf("\nObjektbasiert, Schwelle %d:", SET$pub_thresh))
say(paste(capture.output(print(as.data.frame(mutate(filter(G, threshold == SET$pub_thresh), across(precision:count_bias_pct, ~ round(.x, 2)))))), collapse = "\n"))
best <- G[which.max(G$F1), ]
say(sprintf("Bestes F1: Schwelle %d, %d px, F1 %.2f", best$threshold, best$min_px, best$F1))
r10 <- filter(G, min_px == 10)
say(sprintf("Recall bei 10 px über alle Schwellen: %.2f bis %.2f", min(r10$recall), max(r10$recall)))
say(sprintf("F1 bei Schwelle %d für 70–350 px: %.2f bis %.2f", SET$pub_thresh,
            min(G$F1[G$threshold == SET$pub_thresh & G$min_px >= 70]), max(G$F1[G$threshold == SET$pub_thresh & G$min_px >= 70])))
say("Nach Region (Schwelle 100):")
say(paste(capture.output(print(as.data.frame(mutate(filter(GR, threshold == SET$pub_thresh), across(precision:count_bias_pct, ~ round(.x, 2)))))), collapse = "\n"))


# ---- 5. Figure 9: Validierung ---------------------------------------------------
reg_name <- c(KontralateralerKortex = "Contralateral cortex", Penumbra2 = "Penumbra")
stretch <- function(x, hp) { lo <- quantile(x, 0.5); hi <- quantile(x, hp / 100); pmin(pmax((x - lo) / (hi - lo + 1e-9), 0), 1) }

crop_panel <- function(cc, title) {
  ch <- read_tif(file.path(PATHS$t3_images, paste0(cc, ".tif")), all = TRUE, as.is = TRUE)
  g <- stretch(ch[[1]], 99.5); b <- stretch(ch[[2]], 99.9) * 0.8
  H <- nrow(g); W <- ncol(g)
  rgbimg <- array(c(matrix(0, H, W), g, b), c(H, W, 3))
  mask <- read_tif(file.path(PATHS$key, "masks", paste0(cc, "_Iba1mask.tif")), as.is = TRUE) > 0
  lab <- label8(mask); sz <- tabulate(lab[lab > 0])
  big <- matrix(lab > 0 & (lab %in% which(sz >= SET$example_size)), H, W)
  small <- mask & !big
  grid_df <- function(m) data.frame(x = rep(0:(W - 1), each = H), y = rep((H - 1):0, times = W), z = as.numeric(m))
  ref <- ref_by_crop[[cc]]
  img_panel(rgbimg, title) +
    geom_contour(data = grid_df(small), aes(x, y, z = z), breaks = 0.5, colour = "white", linewidth = 0.15, alpha = 0.8) +
    geom_contour(data = grid_df(big), aes(x, y, z = z), breaks = 0.5, colour = COL["magenta"], linewidth = 0.3) +
    geom_point(data = data.frame(x = ref[, 1], y = (H - 1) - ref[, 2]), aes(x, y),
               shape = 21, size = 2.6, stroke = 0.45, colour = COL["yellow"], fill = NA)
}
p9a1 <- crop_panel("C02", "Penumbra (crop C02)") + scalebar(array(0, c(400, 400, 3)), UM_PX["native"], 50) + labs(tag = "a")
p9a2 <- crop_panel("C01", "Contralateral cortex (crop C01)") + scalebar(array(0, c(400, 400, 3)), UM_PX["native"], 50)

cats <- c("one cell", "fragment", "merged", "no cell", "unclear")
b_df <- bind_rows(
  t1 |> mutate(set = sprintf("All objects\n≥ 10 px (n = %d)", nrow(t1))),
  big |> mutate(set = sprintf("Objects\n≥ %d px (n = %d)", SET$example_size, nrow(big)))) |>
  mutate(lab = ifelse(majority %in% c("no majority", "cannot tell"), "unclear", majority),
         lab = factor(lab, cats)) |>
  count(set, lab) |> group_by(set) |> mutate(pct = 100 * n / sum(n)) |> ungroup() |>
  mutate(set = factor(set, rev(unique(set))))
p9b <- ggplot(b_df, aes(pct, set, fill = lab)) +
  geom_col(width = 0.55, colour = "white", linewidth = 0.3, position = position_stack(reverse = TRUE)) +
  geom_text(aes(label = ifelse(pct >= 10, sprintf("%.0f%%", pct), "")), position = position_stack(vjust = 0.5, reverse = TRUE),
            size = 2.3, colour = ifelse(b_df$lab %in% c("one cell", "fragment"), "white", "#222222")) +
  scale_fill_manual(values = c("one cell" = unname(COL["blue"]), fragment = unname(COL["orange"]), merged = unname(COL["aqua"]),
                               "no cell" = unname(COL["yellow"]), unclear = unname(COL["grey"])), drop = FALSE, name = NULL) +
  scale_x_continuous(expand = c(0, 0), limits = c(0, 100.5)) +
  labs(x = "Objects (% by raters' majority label)", y = NULL, tag = "b") +
  guides(fill = guide_legend(nrow = 1)) +
  theme_paper() + theme(legend.position = "top", legend.justification = "left",
                        legend.text = element_text(size = 5.8), legend.key.size = unit(2.5, "mm"))

c_df <- G |> filter(threshold == SET$pub_thresh) |> select(min_px, Precision = precision, Recall = recall, F1) |>
  pivot_longer(-min_px) |> mutate(name = factor(name, c("Precision", "Recall", "F1")), xs = match(min_px, SET$sizes))
p9c <- ggplot(c_df, aes(xs, value, colour = name, group = name)) +
  annotate("rect", xmin = -Inf, xmax = Inf, ymin = min(pair_f1), ymax = max(pair_f1), fill = "#dddddd", alpha = 0.5) +
  geom_hline(yintercept = mean(pair_f1), linetype = "dashed", linewidth = 0.3, colour = "#777777") +
  annotate("text", x = 0.7, y = mean(pair_f1) + 0.035, hjust = 0, size = 2.1, colour = "#555555",
           label = sprintf("raters vs. each other (F1 %.2f)", mean(pair_f1))) +
  geom_line(aes(linewidth = name)) + geom_point(size = 1.2) +
  scale_colour_manual(values = c(Precision = unname(COL["blue"]), Recall = unname(COL["orange"]), F1 = unname(COL["dark"])), name = NULL) +
  scale_linewidth_manual(values = c(Precision = 0.4, Recall = 0.4, F1 = 0.6), guide = "none") +
  scale_x_continuous(breaks = seq_along(SET$sizes), labels = SET$sizes) +
  scale_y_continuous(limits = c(0, 1)) +
  labs(x = "Minimum object size (px)", y = "Score", tag = "c") +
  theme_paper() + theme(legend.position = "top", legend.justification = "left")

reg100 <- GR |> filter(threshold == SET$pub_thresh)
d_df <- bind_rows(
  reg100 |> filter(min_px == 10) |> transmute(region, what = "Reference cells (raters)", n = cells),
  reg100 |> filter(min_px == SET$example_size) |> transmute(region, what = sprintf("Objects ≥ %d px", SET$example_size), n = objects),
  reg100 |> filter(min_px == 10) |> transmute(region, what = "Objects ≥ 10 px", n = objects)) |>
  mutate(region = factor(reg_name[region], c("Contralateral cortex", "Penumbra")), what = factor(what, unique(what)))
ratio_ref <- with(filter(d_df, what == "Reference cells (raters)"), n[region == "Penumbra"] / n[region == "Contralateral cortex"])
ratio_obj <- with(filter(d_df, what == levels(d_df$what)[2]), n[region == "Penumbra"] / n[region == "Contralateral cortex"])
p9d <- ggplot(d_df, aes(region, n, fill = what)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.75) +
  annotate("text", x = 0.5, y = max(d_df$n) * 0.62, hjust = 0, vjust = 1, size = 2.2,
           label = sprintf("Penumbra/cortex ratio:\nreference cells %.1f×\nobjects ≥ %d px %.1f×", ratio_ref, SET$example_size, ratio_obj)) +
  scale_fill_manual(values = c("#555555", unname(COL["magenta"]), "#c9a2b5"), name = NULL) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.05))) +
  labs(x = NULL, y = "Count in 5 crops", tag = "d") +
  theme_paper() + legend_inside(c(0.3, 0.9))

e_lab <- c("Any\noverlap", "≥ 10%", "≥ 25%", "≥ 50%")
e_df <- t2_rules |> mutate(rule = factor(e_lab, e_lab))
p9e <- ggplot(e_df, aes(rule)) +
  geom_col(aes(y = sensitivity, fill = "Sensitivity"), position = position_nudge(x = -0.2), width = 0.36) +
  geom_col(aes(y = specificity, fill = "Specificity"), position = position_nudge(x = 0.2), width = 0.36) +
  geom_line(aes(y = kappa, group = 1, colour = "κ vs. raters' majority"), linewidth = 0.4) +
  geom_point(aes(y = kappa, colour = "κ vs. raters' majority"), shape = 18, size = 2) +
  scale_fill_manual(values = c(Sensitivity = unname(COL["blue"]), Specificity = unname(COL["orange"])), name = NULL) +
  scale_colour_manual(values = unname(COL["dark"]), name = NULL) +
  scale_y_continuous(limits = c(0, 1.05), expand = c(0, 0)) +
  labs(x = expression("CD86 call by overlap per Iba1"^"+"~"object"), y = "Score", tag = "e") +
  theme_paper() + theme(legend.position = "top", legend.box = "horizontal")

fig9 <- (p9a1 | p9a2) / (p9b | p9c) / (p9d | p9e) + plot_layout(heights = c(1.45, 1, 1))
save_fig(fig9, "Figure9", 180, 210)


# ---- 6. Figure S2: Schwelle x Mindestgröße -----------------------------------------
heat <- function(var, title, limits, pal, fmt) {
  d <- G |> mutate(v = .data[[var]], xs = factor(min_px), ys = factor(threshold))
  ggplot(d, aes(xs, ys, fill = v)) + geom_tile(colour = "white", linewidth = 0.3) +
    geom_text(aes(label = sprintf(fmt, v)), size = 1.9,
              colour = ifelse(if (var == "count_bias_pct") abs(d$v) > 140 else d$v > 0.42, "white", "#222222")) +
    annotate("rect", xmin = 0.5, xmax = length(SET$sizes) + 0.5,
             ymin = which(SET$thresholds == SET$pub_thresh) - 0.5, ymax = which(SET$thresholds == SET$pub_thresh) + 0.5,
             fill = NA, colour = COL["orange"], linewidth = 0.5) +
    scale_fill_gradientn(colours = pal, limits = limits, oob = scales::squish, guide = "none") +
    labs(title = title, x = "Minimum object size (px)", y = "Probability threshold (0–255)") +
    theme_paper(7) + theme(axis.line = element_blank())
}
seq_pal <- c("#eaf2fc", "#9cc4f1", "#257de0", "#11427f")
div_pal <- c("#11427f", "#9cc4f1", "#f4f4f4", "#f7b08e", "#a8341a")
figS2 <- (heat("F1", "F1", c(0, 0.6), seq_pal, "%.2f") + labs(tag = "a")) |
  (heat("recall", "Recall", c(0, 0.6), seq_pal, "%.2f") + labs(y = NULL, tag = "b")) |
  (heat("count_bias_pct", "Count bias (%)", c(-200, 200), div_pal, "%.0f") + labs(y = NULL, tag = "c"))
save_fig(figS2, "FigureS2", 180, 68)


# ---- 7. Figure 1 und optional Figure S1 ---------------------------------------------
schema <- read_img(file.path(PATHS$paper, "Schema.png"))
rgbimg <- read_img(file.path(PATHS$paper, "RGB.png"))
prob   <- read_img(file.path(PATHS$paper, "prob.png"))
zoom   <- read_img(file.path(PATHS$paper, "zoom.png"))
ph <- dim(prob)[1]; pw <- dim(prob)[2]; u <- pw / 100          # Koordinaten wie im LaTeX-overpic (Prozent der Breite)
p1c <- img_panel(prob) +
  annotate("rect", xmin = 52 * u, xmax = 60 * u, ymin = 64 * u, ymax = 72 * u, fill = NA, colour = "black", linewidth = 0.3) +
  annotation_raster(zoom, xmin = 62 * u, xmax = 97 * u, ymin = 5 * u, ymax = 38 * u) +
  annotate("rect", xmin = 62 * u, xmax = 97 * u, ymin = 5 * u, ymax = 38 * u, fill = NA, colour = "black", linewidth = 0.3)
ar <- c(dim(schema)[2] / dim(schema)[1], dim(rgbimg)[2] / dim(rgbimg)[1], pw / ph)
fig1 <- (img_panel(schema) + labs(tag = "a")) + (img_panel(rgbimg) + scalebar(rgbimg, UM_PX["fig1_png"], 1000) + labs(tag = "b")) +
  (p1c + scalebar(prob, UM_PX["fig1_png"], 1000, col = "black", left = TRUE) + labs(tag = "c")) +
  plot_layout(widths = ar)
save_fig(fig1, "Figure1", 180, 180 / sum(ar) * 1.12)

# Abbildungen 4–7 (ROI-Ausschnitte in 60 %-Auflösung) mit Maßstabsbalken
for (f in list(c("dapi.jpg", "Figure4", "white"), c("iba1.jpg", "Figure5", "white"),
               c("cd86.jpg", "Figure6", "white"), c("Resultofiba1.jpg", "Figure7", "white"))) {
  im <- read_img(file.path(PATHS$paper, f[1]))
  bright <- mean(im) > 0.5                      # Maske mit weißem Hintergrund -> schwarzer Balken
  p <- img_panel(im) + scalebar(im, UM_PX["native"], 200, col = if (bright) "black" else f[3], size = 2.6)
  save_fig(p, f[2], 120, 120 * dim(im)[1] / dim(im)[2] + 2)
}

# Figure S1 (Makro vs. manuell): nur, wenn die Originaldaten als CSV vorliegen.
# Erwartete Spalten: roi, count_macro, count_manual, area_macro, area_manual
s1 <- file.path(PROJECT, "data", "macro_vs_manual.csv")
if (file.exists(s1)) {
  mm <- read.csv(s1)
  sc <- function(x, y, ttl, tag) ggplot(mm, aes(.data[[x]], .data[[y]], colour = roi)) +
    geom_abline(linetype = "dashed", linewidth = 0.3) + geom_point(size = 1) +
    scale_colour_manual(values = unname(COL[c("blue", "orange")]), name = "ROI") +
    labs(title = ttl, x = "manual", y = "macro", tag = tag) + coord_equal() + theme_paper()
  figS1 <- sc("count_manual", "count_macro", expression("Macro vs. manual Iba1"^"+"~"object count"), "a") |
    sc("area_manual", "area_macro", expression("Macro vs. manual Iba1"^"+"~"%area"), "b")
  save_fig(figS1, "FigureS1", 180, 85)
  say(sprintf("\nFigure S1: max. absolute Differenz Count %g, %%Area %g",
              max(abs(mm$count_macro - mm$count_manual)), max(abs(mm$area_macro - mm$area_manual))))
}


# ---- 8. Bearbeitungszeit aus den Zeitstempeln -------------------------------------
fs <- list.files(PATHS$timing_dir, pattern = "^[0-9]{8}_[0-9]{2}-[0-9]{2}-[0-9]{2}_All_Data\\.csv$")
ts <- sort(as.POSIXct(sub("_All_Data\\.csv$", "", fs), format = "%Y%m%d_%H-%M-%S", tz = "UTC"))
last <- as.POSIXct(sub("_All_Data\\.csv$", "", basename(PATHS$all_data)), format = "%Y%m%d_%H-%M-%S", tz = "UTC")
ts <- ts[ts <= last]                                   # nur der Hauptlauf bis zum letzten All_Data-Export
gap <- as.numeric(diff(ts), units = "mins")
g <- gap[gap <= SET$max_gap_min]
timing <- data.frame(image_sets = length(ts), intervals = length(gap), used = length(g), excluded = sum(gap > SET$max_gap_min),
                     median_min = median(g), q25 = quantile(g, 0.25), q75 = quantile(g, 0.75),
                     mean_min = mean(g), min_min = min(g), max_min = max(g), per_image_min = median(g) / 3)
write_tab(timing, "Timing.csv")
say("\n== Bearbeitungszeit ==")
say(sprintf("%d Exporte, %d Intervalle, %d genutzt (%d > %d min ausgeschlossen); Median %.2f min (IQR %.2f–%.2f; Mittel %.2f; Spanne %.2f–%.2f); %.2f min pro Kanalbild",
            timing$image_sets, timing$intervals, timing$used, timing$excluded, SET$max_gap_min, timing$median_min,
            timing$q25, timing$q75, timing$mean_min, timing$min_min, timing$max_min, timing$per_image_min))

writeLines(c(paste("Erstellt:", format(Sys.time())), paste(R.version.string), "", LOG),
           file.path(PATHS$out, "Statistik_Zusammenfassung.txt"))
message("\nFertig. Alles liegt in ", PATHS$out)
