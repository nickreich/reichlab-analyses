# Summarise the 2025/26 nowcast retrospective scores for the nowcasting slides.
#
# Reads the per-forecast WIS scores of the nowcast comparison models
# (4 base models x {no nowcast, scale, scale x state}, 28 reference dates) and
# writes two small tables of WIS relative to the same model without a nowcast:
#   - by base model, horizon and scale (count, log)
#   - by reference date, counts, pooled over the 4 base models
#
# Input: scores.parquet from the forecast-sandbox-2025-2026 repository
#   (analysis/nowcast-retro/, made by score_nowcast_models.R there), expected as
#   a sibling checkout of this repository. Not fetched: it is not published.
#
# Usage (from the repo root): Rscript nowcasting-slides/prep_nowcast_summary.R
#
# Dependencies: arrow, dplyr, readr

library(arrow)
library(dplyr)
library(readr)

scores_path <- "../forecast-sandbox-2025-2026/analysis/nowcast-retro/scores.parquet"
out_dir <- "nowcasting-slides/data"

scores <- read_parquet(scores_path) |>
  mutate(variant = as.character(variant), base = as.character(base))

by_horizon <- scores |>
  group_by(scale, base, variant, horizon) |>
  summarise(wis = mean(wis), .groups = "drop") |>
  group_by(scale, base, horizon) |>
  mutate(rel_wis = wis / wis[variant == "no nowcast"]) |>
  ungroup()

by_date <- scores |>
  filter(scale == "count") |>
  group_by(variant, reference_date) |>
  summarise(wis = sum(wis), .groups = "drop") |>
  group_by(reference_date) |>
  mutate(rel_wis = wis / wis[variant == "no nowcast"]) |>
  ungroup()

write_csv(by_horizon, file.path(out_dir, "nowcast_rel_wis_by_horizon.csv"))
write_csv(by_date, file.path(out_dir, "nowcast_rel_wis_by_date.csv"))
