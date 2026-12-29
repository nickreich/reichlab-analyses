#!/usr/bin/env Rscript
# DOC
# Download this week's FluSight seasonal peak forecasts from the hub's public
# S3 mirror (via hubData) and plot them for all locations, writing one
# multi-page PDF per target (several locations per page, US first, then
# alphabetical by location name):
#   1. "peak week inc flu hosp" (pmf): a Viziflu-style timeline heatmap
#      (https://github.com/IQTLabs/Viziflu). There is one row per model,
#      listed alphabetically, and the season runs October through May along
#      the x-axis. Color shows each model's probability that the peak falls
#      in that week.
#   2. "peak inc flu hosp" (quantile): per-model 50%/95% intervals and
#      medians, with prior seasons' observed peaks as reference lines.
#
# Run from the reichlab-analyses root. No local hub checkout is needed.
#
# USAGE
#     Rscript flusight-weekly-plots/plot_peak_forecasts.R [reference_date] [locations_per_page] [output_dir]
#
# ARGUMENTS
#     reference_date:     Optional "YYYY-MM-DD" Saturday. Defaults to the Saturday
#                         of the current forecast week (today or the next Saturday).
#     locations_per_page: Optional number of locations on each page. Defaults to 4.
#     output_dir:         Optional output directory. Defaults to flusight-weekly-plots/plots.
#
# EXAMPLE
#     Rscript flusight-weekly-plots/plot_peak_forecasts.R
#     Rscript flusight-weekly-plots/plot_peak_forecasts.R 2026-10-10 6
# DOC
suppressPackageStartupMessages({
  library(hubData)
  library(dplyr)
  library(ggplot2)
})

args <- commandArgs(trailingOnly = TRUE)

# Saturday on or after today, matching the hub's reference_date convention
this_saturday <- function(today = Sys.Date()) {
  today + (6 - as.integer(format(today, "%u")) %% 7)
}

ref_date <- if (length(args) >= 1) as.Date(args[1]) else this_saturday()
per_page <- if (length(args) >= 2) as.integer(args[2]) else 4L
output_dir <- if (length(args) >= 3) args[3] else file.path("flusight-weekly-plots", "plots")
dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

peak_targets <- c("peak week inc flu hosp", "peak inc flu hosp")
page_width <- 11
page_height <- 8.5
facet_cols <- if (per_page == 1) 1 else 2

# ---- download forecasts and target data ----------------------------------
hub_path <- s3_bucket("cdcepi-flusight-forecast-hub")
hub_con <- connect_hub(hub_path, file_format = "parquet", skip_checks = TRUE)

forecasts <- hub_con |>
  filter(reference_date == ref_date, target %in% peak_targets) |>
  collect_hub()

if (nrow(forecasts) == 0) {
  stop("No peak forecasts found for reference_date ", ref_date, ".")
}

target_ts <- connect_target_timeseries(hub_path) |>
  filter(target == "wk inc flu hosp") |>
  collect() |>
  filter(as_of == max(as_of))

# location labels: US first, then alphabetical by name
loc_names <- target_ts |>
  distinct(location, location_name) |>
  right_join(distinct(forecasts, location), by = "location") |>
  mutate(location_name = coalesce(location_name, location)) |>
  arrange(location != "US", location_name)
loc_levels <- loc_names$location_name

forecasts <- forecasts |>
  left_join(loc_names, by = "location") |>
  mutate(location_name = factor(location_name, levels = loc_levels))

message(
  "Downloaded peak forecasts from ", n_distinct(forecasts$model_id),
  " models for ", length(loc_levels), " locations, reference date ", ref_date, "."
)

theme_peak <- function() {
  theme_minimal(base_size = 9) +
    theme(
      axis.text.y = element_text(color = "grey20", size = 7),
      axis.text.x = element_text(color = "grey30", size = 7),
      strip.text = element_text(face = "bold", size = 9, hjust = 0),
      panel.spacing = unit(1, "lines"),
      plot.title.position = "plot",
      plot.subtitle = element_text(color = "grey30"),
      plot.caption = element_text(color = "grey50", size = 7),
      plot.background = element_rect(fill = "white", color = NA)
    )
}

# write one page per chunk of `per_page` locations to a single PDF
write_pages <- function(data, plot_fn, file) {
  locs <- intersect(loc_levels, as.character(unique(data$location_name)))
  pages <- split(locs, ceiling(seq_along(locs) / per_page))
  pdf(file, width = page_width, height = page_height)
  on.exit(dev.off())
  for (i in seq_along(pages)) {
    page_data <- filter(data, location_name %in% pages[[i]])
    print(plot_fn(page_data, page = i, n_pages = length(pages)))
  }
  message("Saved ", file, " (", length(pages), " pages)")
}

page_label <- function(page, n_pages) paste0("Page ", page, " of ", n_pages, ". ")

# ---- peak week: Viziflu-style timeline heatmap ---------------------------
peak_week <- forecasts |>
  filter(target == "peak week inc flu hosp", output_type == "pmf") |>
  mutate(week = as.Date(output_type_id)) |>
  select(location_name, model_id, week, value)

if (nrow(peak_week) > 0) {
  # reversed so the alphabetical list reads top to bottom
  peak_week <- peak_week |>
    mutate(model_id = factor(model_id, levels = rev(sort(unique(model_id)))))

  # each model's single most likely peak week, per location
  modal_week <- peak_week |>
    group_by(location_name, model_id) |>
    slice_max(value, n = 1, with_ties = FALSE) |>
    ungroup()

  # median peak week: first week where cumulative probability reaches 50%
  # (normalized in case a submitted pmf does not sum exactly to 1)
  median_week <- peak_week |>
    arrange(location_name, model_id, week) |>
    group_by(location_name, model_id) |>
    mutate(cum_prob = cumsum(value) / sum(value)) |>
    filter(cum_prob >= 0.5) |>
    slice_min(week, n = 1, with_ties = FALSE) |>
    ungroup()

  season_weeks <- range(peak_week$week)
  month_breaks <- seq(
    as.Date(format(season_weeks[1], "%Y-%m-01")),
    season_weeks[2] + 7,
    by = "month"
  )
  # shared color scale so shading is comparable across pages
  max_prob <- max(peak_week$value, na.rm = TRUE)

  plot_peak_week <- function(d, page, n_pages) {
    d_modal <- semi_join(modal_week, d, by = c("location_name", "model_id"))
    d_median <- semi_join(median_week, d, by = c("location_name", "model_id"))
    # each tile spans the epiweek (Sun-Sat) ending on the Saturday `week`
    ggplot(d, aes(x = week - 3, y = model_id, fill = value)) +
      geom_tile(width = 7, height = 0.85, color = "white", linewidth = 0.3) +
      # median diamond drawn under the mode circle, so a shared week shows both
      geom_point(
        data = d_median, shape = 23, size = 2.6, stroke = 0.4,
        fill = "#f28e2b", color = "white"
      ) +
      geom_point(
        data = d_modal, shape = 21, size = 1.2, stroke = 0.5,
        fill = "white", color = "#0d366b"
      ) +
      geom_vline(xintercept = ref_date - 6.5, linetype = "dashed", color = "grey40") +
      annotate(
        "text", x = ref_date - 6.5, y = Inf, label = "current week",
        hjust = -0.08, vjust = 1.3, size = 2.3, color = "grey30"
      ) +
      facet_wrap(~location_name, ncol = facet_cols, scales = "free_y", drop = TRUE) +
      scale_fill_gradientn(
        colors = c("#f4f8fe", "#cde2fb", "#86b6ef", "#3987e5", "#1c5cab", "#0d366b"),
        limits = c(0, max_prob), labels = scales::percent,
        name = "Probability of\npeak in week"
      ) +
      scale_x_date(
        breaks = month_breaks, date_labels = "%b",
        limits = c(season_weeks[1] - 8, season_weeks[2] + 2),
        expand = expansion(0)
      ) +
      scale_y_discrete(expand = expansion(add = c(0.6, 1.4))) +
      labs(
        title = "When will influenza hospitalizations peak?",
        subtitle = paste0(
          "Forecasts submitted for reference date ", format(ref_date, "%B %d, %Y"),
          ". Circle: most likely peak week. Orange diamond: median ",
          "peak week (cumulative probability reaches 50%)."
        ),
        x = NULL, y = NULL,
        caption = paste0(
          page_label(page, n_pages),
          "Source: CDC FluSight Forecast Hub. Layout after IQT Labs' Viziflu."
        )
      ) +
      theme_peak() +
      theme(panel.grid = element_blank(), legend.position = "right")
  }

  write_pages(
    peak_week, plot_peak_week,
    file.path(output_dir, paste0(ref_date, "-peak-week.pdf"))
  )
} else {
  message("No 'peak week inc flu hosp' pmf forecasts; skipping.")
}

# ---- peak intensity: quantile intervals ----------------------------------
peak_size <- forecasts |>
  filter(target == "peak inc flu hosp", output_type == "quantile") |>
  mutate(q = as.numeric(output_type_id)) |>
  filter(q %in% c(0.025, 0.25, 0.5, 0.75, 0.975)) |>
  select(location_name, model_id, q, value) |>
  tidyr::pivot_wider(names_from = q, values_from = value, names_prefix = "q")

if (nrow(peak_size) > 0) {
  peak_size <- peak_size |>
    mutate(model_id = factor(model_id, levels = rev(sort(unique(model_id)))))

  # observed peaks of previous seasons (season = Aug 1 - Jul 31)
  past_peaks <- target_ts |>
    mutate(
      season_start = as.integer(format(target_end_date, "%Y")) -
        (as.integer(format(target_end_date, "%m")) < 8),
      season = paste0(season_start, "/", substr(season_start + 1, 3, 4))
    ) |>
    filter(target_end_date < ref_date - 120) |> # exclude the current season
    group_by(location_name, season, season_start) |>
    summarize(
      peak = max(observation, na.rm = TRUE),
      first_week = min(target_end_date),
      .groups = "drop"
    ) |>
    # only seasons observed from the fall onward, so the peak is not truncated
    filter(first_week <= as.Date(paste0(season_start, "-10-31"))) |>
    filter(location_name %in% loc_levels) |>
    mutate(location_name = factor(location_name, levels = loc_levels))

  # one grey per season, darker = more recent
  seasons <- sort(unique(past_peaks$season))
  season_colors <- setNames(
    grDevices::colorRampPalette(c("grey80", "grey25"))(length(seasons)),
    seasons
  )

  plot_peak_size <- function(d, page, n_pages) {
    d_past <- filter(past_peaks, location_name %in% unique(d$location_name))
    ggplot(d, aes(y = model_id)) +
      geom_vline(
        data = d_past, aes(xintercept = peak, color = season),
        linetype = "dashed", linewidth = 0.4
      ) +
      scale_color_manual(values = season_colors, name = "Observed peak,\nprior season") +
      geom_linerange(aes(xmin = q0.025, xmax = q0.975), linewidth = 1, color = "#9ec5f4") +
      geom_linerange(aes(xmin = q0.25, xmax = q0.75), linewidth = 2.2, color = "#2a78d6") +
      geom_point(aes(x = q0.5), shape = 21, size = 1.6, stroke = 0.6, fill = "white", color = "#0d366b") +
      facet_wrap(~location_name, ncol = facet_cols, scales = "free", drop = TRUE) +
      scale_x_continuous(labels = scales::comma, expand = expansion(mult = c(0.02, 0.08))) +
      scale_y_discrete(expand = expansion(add = c(0.6, 0.6))) +
      labs(
        title = "How large will the influenza hospitalization peak be?",
        subtitle = paste0(
          "Weekly admissions at the season peak, forecasts for reference date ",
          format(ref_date, "%B %d, %Y"),
          ". Median (circle), 50% (dark) and 95% (light) intervals."
        ),
        x = "Peak weekly influenza hospital admissions", y = NULL,
        caption = paste0(
          page_label(page, n_pages),
          "Dashed lines: observed peaks in previous seasons. ",
          "Source: CDC FluSight Forecast Hub."
        )
      ) +
      theme_peak() +
      theme(
        panel.grid.major.y = element_blank(),
        panel.grid.minor = element_blank(),
        panel.grid.major.x = element_line(color = "grey92")
      )
  }

  write_pages(
    peak_size, plot_peak_size,
    file.path(output_dir, paste0(ref_date, "-peak-size.pdf"))
  )
} else {
  message("No 'peak inc flu hosp' quantile forecasts; skipping.")
}
