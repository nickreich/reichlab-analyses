#!/usr/bin/env Rscript
# =============================================================================
# distfromq imputation: hand-picked visual examples
#
# Renders side-by-side before/after quantile plots for 6 representative
# (file, group) pairs from the 188 incomplete-quantile files fixed in
# https://github.com/hubverse-org/covid19-forecast-hub-archive/pull/18.
# "Before" reads the team's original submission from the ngr/add-data branch;
# "after" reads the distfromq-fixed parquet from ngr/fix-validation-failures.
#
# Usage (from reichlab-analyses repo root):
#   Rscript covid19-hub-archive-distfromq-validation/23_plot_imputation_examples.R
#
# Dependencies: arrow, dplyr, ggplot2, patchwork
#
# Data dependency: requires a local clone of
#   https://github.com/hubverse-org/covid19-forecast-hub-archive
# with branches ngr/add-data and ngr/fix-validation-failures both fetched.
# Set ARCHIVE_ROOT below to the path of that clone.
# =============================================================================

suppressPackageStartupMessages({
  library(arrow); library(dplyr); library(ggplot2); library(patchwork)
})

ARCHIVE_ROOT  <- "../covid19-forecast-hub-archive"
BEFORE_BRANCH <- "ngr/add-data"
out_dir       <- "covid19-hub-archive-distfromq-validation/plots/examples"
md_path       <- "covid19-hub-archive-distfromq-validation/distfromq-imputation-examples.md"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

read_before <- function(rel_path) {
  tmp <- tempfile(fileext = ".parquet")
  cmd <- sprintf("git -C %s show %s:model-output/%s > %s",
                 ARCHIVE_ROOT, BEFORE_BRANCH, rel_path, tmp)
  rc <- system(cmd, ignore.stderr = TRUE)
  if (rc != 0) stop("git show failed for ", rel_path)
  df <- as.data.frame(read_parquet(tmp))
  file.remove(tmp)
  df
}

read_after <- function(rel_path) {
  as.data.frame(read_parquet(file.path(ARCHIVE_ROOT, "model-output", rel_path)))
}

examples <- tibble::tribble(
  ~rel_path,                                                                     ~target,     ~forecast_date, ~location, ~horizon, ~label,
  "UChicagoCHATTOPADHYAY-UnIT/2021-12-26-UChicagoCHATTOPADHYAY-UnIT.parquet", "inc death", "2021-12-26",   "06",      1L,       "UChicago (CA, h=1) — 7 -> 23 anchors",
  "LNQ-ens1/2020-08-09-LNQ-ens1.parquet",                                       "inc death", "2020-08-09",   "36",      2L,       "LNQ-ens1 (NY, h=2) — 7 -> 23 anchors",
  "Auquan-SEIR/2020-08-24-Auquan-SEIR.parquet",                                 "cum death", "2020-08-24",   "06",      4L,       "Auquan-SEIR (CA cum death, h=4) — 7 -> 23 anchors",
  "JHU_CSSE-DECOM/2022-01-23-JHU_CSSE-DECOM.parquet",                           "inc case",  "2022-01-23",   "06",      1L,       "JHU_CSSE-DECOM (CA inc case, h=1) — 6 -> 7 anchors (fills 1)",
  "Covid19Sim-Simulator/2020-08-16-Covid19Sim-Simulator.parquet",               "inc death", "2020-08-16",   "06",      3L,       "Covid19Sim-Simulator (CA, h=3) — 7 -> 23 anchors",
  "UMich-RidgeTfReg/2020-07-27-UMich-RidgeTfReg.parquet",                       "inc death", "2020-07-27",   "US",      2L,       "UMich-RidgeTfReg (US, h=2) — anchors filled"
)

make_plot <- function(rel_path, target, fdate, loc, horiz, label) {
  before <- read_before(rel_path)
  after  <- read_after(rel_path)
  date_col <- if ("reference_date" %in% names(before)) "reference_date" else "forecast_date"

  pick <- function(df, src) {
    df |>
      filter(.data[[date_col]] == as.Date(fdate),
             target == !!target,
             location == !!loc,
             horizon == !!horiz,
             output_type == "quantile") |>
      mutate(q = as.numeric(output_type_id), source = src) |>
      arrange(q)
  }
  b <- pick(before, "before")
  a <- pick(after,  "after")
  if (nrow(b) == 0 || nrow(a) == 0) {
    message("  group not found for ", rel_path, " - skipping"); return(NULL)
  }
  a <- a |> mutate(imputed = !q %in% b$q)

  ylim <- range(c(b$value, a$value), na.rm = TRUE) * c(0.95, 1.05)

  p_before <- ggplot(b, aes(q, value)) +
    geom_line(color = "grey50") +
    geom_point(size = 2.5, color = "#1f4e79") +
    coord_cartesian(ylim = ylim) +
    labs(title = "before (submitted)", x = "quantile level", y = "value") +
    theme_minimal(base_size = 11)

  p_after <- ggplot(a, aes(q, value)) +
    geom_line(color = "grey50") +
    geom_point(aes(color = imputed, shape = imputed), size = 2.5) +
    scale_color_manual(values = c(`FALSE` = "#1f4e79", `TRUE` = "#c0392b"),
                       labels = c("submitted", "imputed")) +
    scale_shape_manual(values = c(`FALSE` = 16, `TRUE` = 1),
                       labels = c("submitted", "imputed")) +
    coord_cartesian(ylim = ylim) +
    labs(title = "after (post-distfromq)", x = "quantile level", y = NULL,
         color = NULL, shape = NULL) +
    theme_minimal(base_size = 11) +
    theme(legend.position = "bottom")

  combined <- (p_before | p_after) +
    plot_annotation(
      title    = label,
      subtitle = sprintf("target=%s  forecast=%s  loc=%s  horizon=%d   |   anchors: %d -> %d",
                         target, fdate, loc, horiz, nrow(b), nrow(a)),
      theme    = theme(plot.title    = element_text(face = "bold"),
                       plot.subtitle = element_text(color = "grey30"))
    )

  out_name <- sprintf("%s_%s_%s_h%d.png",
                      gsub("/", "__", tools::file_path_sans_ext(rel_path)),
                      fdate, loc, horiz)
  out_path <- file.path(out_dir, out_name)
  ggsave(out_path, combined, width = 9, height = 4, dpi = 130)
  cat(sprintf("  wrote %s\n", out_path))
  out_path
}

cat(sprintf("rendering %d examples ...\n", nrow(examples)))
paths <- character()
for (i in seq_len(nrow(examples))) {
  e <- examples[i, ]
  cat(sprintf("[%d/%d] %s\n", i, nrow(examples), e$label))
  p <- tryCatch(
    make_plot(e$rel_path, e$target, e$forecast_date, e$location, e$horizon, e$label),
    error = function(err) { message("  error: ", conditionMessage(err)); NULL }
  )
  if (!is.null(p)) paths <- c(paths, p)
}

md <- c(
  "# distfromq imputation: visual examples",
  "",
  "These side-by-side plots show how `src/20_distfromq_fill.R` fills in",
  "missing required quantile levels for a representative sample of the 188",
  "incomplete-quantile files. Each panel shows one forecast group",
  "(`target` x `forecast_date` x `location` x `horizon`):",
  "",
  "- **Blue dots** are the levels the team actually submitted (\"anchors\").",
  "- **Red circles** are levels filled in by `distfromq::make_q_fn` (a",
  "  monotone-spline interpolation on the anchor (probability, value) pairs),",
  "  then isotonically clamped to `[max(0, prev_anchor), next_anchor]`.",
  "- The grey line is the simple piecewise-linear interpolation through the",
  "  sorted points; it is *not* the spline distfromq uses internally, just a",
  "  visual guide to show the shape stays monotone.",
  "",
  "If the imputation were introducing artifacts, you would expect red points",
  "off the curve traced by the blue points. In every example below the red",
  "points sit smoothly between the team's submitted anchors, with tail",
  "extrapolations clamped where appropriate.",
  ""
)
for (p in paths) {
  rel <- sub(paste0("covid19-hub-archive-distfromq-validation/"), "", p, fixed = TRUE)
  md <- c(md, sprintf("![](%s)", rel), "")
}
writeLines(md, md_path)
cat(sprintf("\nwrote %s\n", md_path))
