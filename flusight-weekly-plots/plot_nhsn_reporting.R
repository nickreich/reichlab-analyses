#!/usr/bin/env Rscript
# DOC
# Download the NHSN Weekly Hospital Respiratory Data (data.cdc.gov, mpgq-jmmr)
# and plot the number of hospitals reporting confirmed influenza admissions
# (`totalconfflunewadmhosprep`) in the most recent week, for the US and every
# FluSight location. A location is flagged when its latest count is below
# `threshold` times its "usual" count, defined as the median over the
# preceding `baseline_weeks` weeks. Writes a two-page PDF and a PNG of each page:
#   1. Latest count as a percent of usual, for every location, flagged ones
#      highlighted.
#   2. Weekly counts since August for the flagged locations.
#
# Run from the reichlab-analyses root. Expects FluSight-forecast-hub to be cloned
# in the same parent directory (for auxiliary-data/locations.csv).
#
# USAGE
#     Rscript flusight-weekly-plots/plot_nhsn_reporting.R [threshold] [baseline_weeks] [output_dir]
#
# ARGUMENTS
#     threshold:      Optional fraction of usual below which a location is
#                     flagged. Defaults to 0.9.
#     baseline_weeks: Optional number of prior weeks used for "usual".
#                     Defaults to 8.
#     output_dir:     Optional output directory. Defaults to flusight-weekly-plots/plots.
#
# EXAMPLE
#     Rscript flusight-weekly-plots/plot_nhsn_reporting.R
#     Rscript flusight-weekly-plots/plot_nhsn_reporting.R 0.95 6
# DOC
suppressPackageStartupMessages({
  library(dplyr)
  library(ggplot2)
  library(jsonlite)
})

args <- commandArgs(trailingOnly = TRUE)
threshold <- if (length(args) >= 1) as.numeric(args[1]) else 0.9
baseline_weeks <- if (length(args) >= 2) as.integer(args[2]) else 8L
output_dir <- if (length(args) >= 3) args[3] else file.path("flusight-weekly-plots", "plots")
dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

col_flag <- "#d1590f"
col_ok <- "#8a94a3"
col_ink <- "grey20"

# location names come from a FluSight-forecast-hub checkout beside this repo
locations_file <- file.path("..", "FluSight-forecast-hub", "auxiliary-data", "locations.csv")
if (!file.exists(locations_file)) {
  stop(
    "Cannot find ", locations_file, ". Run from the reichlab-analyses root, with ",
    "FluSight-forecast-hub cloned in the same parent directory."
  )
}

# ---- download -------------------------------------------------------------
start_date <- Sys.Date() - 7 * (baseline_weeks + 20)
url <- paste0(
  "https://data.cdc.gov/resource/mpgq-jmmr.json?",
  "$select=jurisdiction,weekendingdate,totalconfflunewadmhosprep,totalconfflunewadmperchosprep",
  "&$where=weekendingdate>='", start_date, "'&$limit=50000"
)
raw <- fromJSON(URLencode(url))

locs <- read.csv(locations_file) |>
  select(abbreviation, location_name)

nhsn <- raw |>
  transmute(
    abbreviation = ifelse(jurisdiction == "USA", "US", jurisdiction),
    date = as.Date(substr(weekendingdate, 1, 10)),
    n_hosp = as.numeric(totalconfflunewadmhosprep),
    pct_hosp = as.numeric(totalconfflunewadmperchosprep)
  ) |>
  inner_join(locs, by = "abbreviation") # keeps US, states, DC, PR

latest_date <- max(nhsn$date)

# ---- compare latest week with usual --------------------------------------
summary_tbl <- nhsn |>
  group_by(abbreviation, location_name) |>
  summarize(
    latest = n_hosp[date == latest_date][1],
    usual = median(n_hosp[date < latest_date & date >= latest_date - 7 * baseline_weeks]),
    pct_latest = pct_hosp[date == latest_date][1],
    .groups = "drop"
  ) |>
  mutate(
    ratio = latest / usual,
    flagged = ratio < threshold & abbreviation != "US",
    label = paste0(latest, " of ", round(usual))
  ) |>
  arrange(abbreviation != "US", ratio) # US first as a reference row

flagged <- filter(summary_tbl, flagged)
us <- filter(summary_tbl, abbreviation == "US")

message(
  "Week ending ", latest_date, ": ", nrow(flagged), " of ",
  nrow(summary_tbl) - 1, " jurisdictions below ", threshold * 100, "% of usual."
)
print(as.data.frame(select(summary_tbl, abbreviation, latest, usual, ratio, pct_latest)), row.names = FALSE)

theme_rep <- function() {
  theme_minimal(base_size = 9) +
    theme(
      axis.text = element_text(color = "grey30", size = 7),
      plot.title.position = "plot",
      plot.title = element_text(face = "bold", color = col_ink),
      plot.subtitle = element_text(color = "grey30"),
      plot.caption = element_text(color = "grey50", size = 7),
      plot.background = element_rect(fill = "white", color = NA),
      panel.grid.minor = element_blank()
    )
}

caption <- paste0(
  "\"Usual\" = median count over the ", baseline_weeks, " preceding weeks. ",
  "Source: NHSN Weekly Hospital Respiratory Data (data.cdc.gov mpgq-jmmr), ",
  "field totalconfflunewadmhosprep, downloaded ", Sys.Date(), "."
)

# ---- page 1: every location, percent of usual ----------------------------
d1 <- summary_tbl |>
  mutate(
    location_name = factor(location_name, levels = rev(location_name)),
    status = case_when(
      abbreviation == "US" ~ "US total",
      flagged ~ "Below usual",
      TRUE ~ "Near usual"
    )
  )
x_min <- min(0.5, floor(min(d1$ratio, na.rm = TRUE) * 20) / 20)

p1 <- ggplot(d1, aes(x = ratio, y = location_name)) +
  annotate(
    "rect", xmin = -Inf, xmax = threshold, ymin = -Inf, ymax = Inf,
    fill = col_flag, alpha = 0.06
  ) +
  geom_vline(xintercept = 1, color = "grey60", linewidth = 0.4) +
  geom_vline(xintercept = threshold, color = col_flag, linetype = "dashed", linewidth = 0.4) +
  geom_segment(aes(x = 1, xend = ratio, yend = location_name, color = status), linewidth = 0.6) +
  geom_point(aes(color = status), size = 2) +
  geom_text(
    aes(x = pmax(ratio, 1) + 0.012, label = label),
    hjust = 0, size = 2.2, color = "grey30"
  ) +
  geom_hline(yintercept = nrow(d1) - 0.5, color = "grey80", linewidth = 0.3) +
  scale_color_manual(
    values = c("US total" = col_ink, "Below usual" = col_flag, "Near usual" = col_ok),
    name = NULL
  ) +
  scale_x_continuous(
    labels = scales::percent, limits = c(x_min, 1.17),
    breaks = seq(0.5, 1.1, by = 0.1), expand = expansion(0)
  ) +
  labs(
    title = paste0(
      "Hospitals reporting flu admissions to NHSN, week ending ",
      format(latest_date, "%B %d, %Y")
    ),
    subtitle = paste0(
      nrow(flagged), " of ", nrow(summary_tbl) - 1, " jurisdictions reported from fewer than ",
      threshold * 100, "% of their usual number of hospitals (shaded). ",
      "Nationally: ", us$latest, " of a usual ", round(us$usual), " (",
      scales::percent(us$ratio, 1), ").\nLabels give hospitals reporting this week, of the usual number."
    ),
    x = "Hospitals reporting this week, as a percent of usual", y = NULL,
    caption = caption
  ) +
  theme_rep() +
  theme(
    legend.position = "top", legend.justification = "left",
    panel.grid.major.y = element_blank(),
    axis.text.y = element_text(
      color = ifelse(rev(d1$flagged | d1$abbreviation == "US"), col_ink, "grey55"),
      face = ifelse(rev(d1$flagged | d1$abbreviation == "US"), "bold", "plain")
    )
  )

# ---- page 2: weekly time series for flagged locations --------------------
d2 <- nhsn |>
  filter(abbreviation %in% c("US", flagged$abbreviation), date >= latest_date - 7 * (baseline_weeks + 6)) |>
  left_join(select(summary_tbl, abbreviation, usual, ratio), by = "abbreviation") |>
  mutate(
    panel = paste0(location_name, " (", scales::percent(ratio, 1), ")"),
    panel = factor(panel, levels = unique(panel[order(abbreviation != "US", ratio)]))
  )
baseline_band <- d2 |>
  distinct(panel, usual) |>
  mutate(xmin = latest_date - 7 * baseline_weeks - 3, xmax = latest_date - 4)

p2 <- ggplot(d2, aes(date, n_hosp)) +
  geom_segment(
    data = baseline_band, aes(x = xmin, xend = xmax, y = usual, yend = usual),
    inherit.aes = FALSE, color = "grey60", linetype = "dashed", linewidth = 0.4
  ) +
  geom_line(color = col_ok, linewidth = 0.6) +
  geom_point(data = filter(d2, date < latest_date), color = col_ok, size = 0.8) +
  geom_point(data = filter(d2, date == latest_date), color = col_flag, size = 2) +
  facet_wrap(~panel, scales = "free_y", ncol = 6) +
  scale_y_continuous(limits = c(0, NA), expand = expansion(mult = c(0, 0.08))) +
  scale_x_date(date_labels = "%b", date_breaks = "1 month") +
  labs(
    title = "US and flagged jurisdictions: weekly number of hospitals reporting flu admissions",
    subtitle = paste0(
      "Orange point: week ending ", format(latest_date, "%B %d"),
      ". Dashed line: usual count. Percent in each title is this week's count as a percent of usual."
    ),
    x = NULL, y = "Hospitals reporting",
    caption = caption
  ) +
  theme_rep() +
  theme(strip.text = element_text(face = "bold", size = 7.5, hjust = 0))

# ---- write ----------------------------------------------------------------
stem <- file.path(output_dir, paste0(latest_date, "-nhsn-hospitals-reporting"))
h1 <- max(6, 0.14 * nrow(d1) + 1.6)
n_rows2 <- ceiling(length(unique(d2$panel)) / 6)
h2 <- max(4, 1.5 * n_rows2 + 1.2)

pdf(paste0(stem, ".pdf"), width = 11, height = max(h1, h2))
print(p1)
print(p2)
invisible(dev.off())
ggsave(paste0(stem, "-p1.png"), p1, width = 8.5, height = h1, dpi = 150)
ggsave(paste0(stem, "-p2.png"), p2, width = 11, height = h2, dpi = 150)
message("Saved ", stem, ".pdf and PNGs")
