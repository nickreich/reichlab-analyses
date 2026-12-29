# Extract the Arizona 2024-12-28 under-reporting example for the nowcasting
# slides: NHSN admissions and % of hospitals reporting as published on the
# forecast date and final, plus four models' forecasts made from that release.
#
# Writes
#   data/arizona_series.csv     week, data ("as published" or "final"),
#                               admissions, pct_reporting
#   data/arizona_forecasts.csv  model_id, horizon, target_end_date and the
#                               0.025, 0.25, 0.5, 0.75 and 0.975 quantiles
#
# Input: the data-revisions analysis in the forecast-sandbox-2025-2026 repository
#   (analysis/data-revisions/data/, made by build_revision_dataset.R and
#   prep_data.R there), expected as a sibling checkout. It is the same case as
#   the "Arizona, 2024-12-28" case study in data-revisions-eda.qmd.
#
# Usage (from the repo root): Rscript nowcasting-slides/prep_underreport_example.R
#
# Dependencies: arrow, dplyr, readr

library(arrow)
library(dplyr)
library(readr)

src <- "../forecast-sandbox-2025-2026/analysis/data-revisions/data"
out_dir <- "nowcasting-slides/data"

loc <- "04"
ref <- as.Date("2024-12-28")
lo <- ref - 63
hi <- ref + 28
models <- c("UMass-flusion", "UMass-gbqr_4src", "UMass-WISAR6_fourthroot_adaptive_t", "FluSight-baseline")

published <- read_parquet(file.path(src, "revision_panel.parquet")) |>
  filter(location == loc, reference_date == ref, release_type == "wednesday", week_end >= lo) |>
  transmute(week = week_end, data = "as published", admissions, pct_reporting)
final <- read_parquet(file.path(src, "revision_dataset.parquet")) |>
  filter(location == loc, week_end >= lo, week_end <= hi) |>
  transmute(week = week_end, data = "final", admissions = admissions_final,
            pct_reporting = pct_reporting_final)
write_csv(bind_rows(published, final) |> arrange(data, week), file.path(out_dir, "arizona_series.csv"))

read_parquet(file.path(src, "quantiles.parquet")) |>
  filter(location == loc, reference_date == ref, model_id %in% models) |>
  select(model_id, horizon, target_end_date, q0.025, q0.25, q0.5, q0.75, q0.975) |>
  arrange(model_id, horizon) |>
  write_csv(file.path(out_dir, "arizona_forecasts.csv"))
