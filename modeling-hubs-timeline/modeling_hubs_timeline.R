# ==========================================================================
# Modeling Hubs Timeline
#
# An updated, simplified version of the Vespignani & Samay timeline of
# collaborative infectious-disease forecasting challenges and hubs. It keeps
# every challenge/hub from the original figure and adds the current hubverse
# community hubs (https://hubverse.io/community/hubs.html) that were not on it,
# color-coded by pathogen, with a horizontal bar per hub spanning its active
# years (arrow = ongoing as of mid-2026).
#
# Data: modeling-hubs-timeline/data/hubs.csv. Original-figure rows use the
# spans shown in that figure. New-hub start dates were retrieved from each
# hub's GitHub repository metadata (created_at); migrated repos were corrected
# to the original hub's launch (e.g. the RSV Forecast Hub from the Hopkins
# repo). Hubs on private repos have approximate (~2024) starts, flagged with
# "*" and in the data file's start_source column. Reich Lab model-development,
# training, and sandbox hubs, and archival duplicates of hubs already shown,
# are intentionally omitted to keep the landscape view legible.
#
# Usage (from repo root):
#   Rscript modeling-hubs-timeline/modeling_hubs_timeline.R
#
# Dependencies: ggplot2
# ==========================================================================

library(ggplot2)

analysis_dir <- "modeling-hubs-timeline"
out_dir <- file.path(analysis_dir, "plots")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

hubs <- read.csv(file.path(analysis_dir, "data", "hubs.csv"),
                 stringsAsFactors = FALSE)

# -- Prep ------------------------------------------------------------------

NOW <- 2026.45  # mid-June 2026, the right edge for ongoing hubs

# Pathogen color coding (extends the original four with RSV and a category for
# multi-pathogen respiratory hubs).
pathogen_levels <- c("Influenza", "Vector-borne disease", "Ebola",
                     "COVID-19", "RSV", "Multi-respiratory")
pathogen_colors <- c(
  "Influenza"            = "#29B6C8",
  "Vector-borne disease" = "#3DA56D",
  "Ebola"                = "#4E6FB5",
  "COVID-19"             = "#EE7733",
  "RSV"                  = "#9B5DE5",
  "Multi-respiratory"    = "#E0A21B"
)
hubs$pathogen <- factor(hubs$pathogen, levels = pathogen_levels)

# Row label: hub name + team count, with "*" for approximate (private) starts.
approx <- grepl("private", hubs$start_source)
teams_txt <- ifelse(is.na(hubs$teams) | hubs$teams == "NA" | hubs$teams == "",
                    "", paste0("  (", hubs$teams, ")"))
hubs$label <- paste0(hubs$hub, teams_txt, ifelse(approx, " *", ""))

# Order rows by start date so the earliest (FluSight, 2013) sits at the bottom.
hubs <- hubs[order(hubs$start, decreasing = TRUE), ]
hubs$label <- factor(hubs$label, levels = rev(hubs$label))

# Greyed-out "break times": periods when a challenge paused, drawn over the
# colored bar (as in the original Vespignani & Samay figure). Matched to a hub
# by name so the right label/factor level is picked up.
breaks <- data.frame(
  hub    = c("FluSight", "CDC West Nile Virus Forecasting Challenge"),
  bstart = c(2020.0,     2020.5),
  bend   = c(2021.0,     2022.0),
  stringsAsFactors = FALSE
)
breaks <- merge(breaks, hubs[, c("hub", "label")], by = "hub")

# -- Plot ------------------------------------------------------------------

bar_h <- 4
p <- ggplot(hubs, aes(y = label, color = pathogen)) +
  # vintage gridlines at each year
  geom_vline(xintercept = 2013:2026, color = "grey85",
             linetype = "dotted", linewidth = 0.3) +
  # thin black outline for hubs that are current hubverse community hubs:
  # a slightly thicker black segment drawn beneath the colored bar
  geom_segment(data = hubs[hubs$in_hubverse, ],
               aes(x = start, xend = end, y = label, yend = label),
               color = "black", linewidth = bar_h + 1.2, lineend = "round",
               inherit.aes = FALSE) +
  # one thick rounded-end segment per hub, spanning its active years
  geom_segment(aes(x = start, xend = end, yend = label),
               linewidth = bar_h, lineend = "round") +
  # greyed-out break periods, drawn over the colored bar
  geom_segment(data = breaks,
               aes(x = bstart, xend = bend, y = label, yend = label),
               color = "grey80", linewidth = bar_h, lineend = "butt",
               inherit.aes = FALSE) +
  scale_color_manual(values = pathogen_colors, drop = FALSE, name = NULL) +
  scale_x_continuous(breaks = seq(2013, 2026, 1),
                     limits = c(2012.6, 2027.0),
                     expand = expansion(mult = c(0.01, 0)),
                     position = "top") +
  # force the full start-ordered level set (FluSight, 2013, at the bottom);
  # a blank top level reserves a row for the bold column header
  scale_y_discrete(limits = c(levels(hubs$label), " "), position = "right",
                   expand = expansion(add = c(0.7, 0.6))) +
  # let the header / outline key draw outside the panel
  coord_cartesian(clip = "off") +
  # bold column header above the right-hand list of hub names
  annotate("text", x = 2027.0, y = nlevels(hubs$label) + 1,
           label = "Hub name (# of models)", hjust = 0, vjust = 0.5,
           fontface = "bold", size = 3.5, color = "grey15") +
  # in-plot key explaining the black outline (placed in empty upper-left space)
  annotate("segment", x = 2013.3, xend = 2014.4, y = 24.5, yend = 24.5,
           color = "black", linewidth = bar_h + 1.2, lineend = "round") +
  annotate("segment", x = 2013.3, xend = 2014.4, y = 24.5, yend = 24.5,
           color = "grey65", linewidth = bar_h, lineend = "round") +
  annotate("text", x = 2014.65, y = 24.5,
           label = "= current hubverse.io community hub", hjust = 0,
           size = 3.4, color = "grey15") +
  guides(color = guide_legend(nrow = 1,
                              override.aes = list(linewidth = 4))) +
  labs(
    title = "Collaborative infectious-disease forecasting challenges and hubs",
    x = NULL, y = NULL,
    caption = paste(
      "Original concept: Alex Vespignani & Nicole Samay. Updated 2026-06 with hubverse.io community hubs.",
      "Bar spans active years; new-hub start dates from GitHub repository metadata. * private repo, start approximate.",
      sep = "\n")
  ) +
  theme_minimal(base_size = 12) +
  theme(
    panel.grid = element_blank(),
    axis.text.y = element_text(size = 9, hjust = 0, color = "grey15",
                               margin = margin(l = 2)),
    axis.text.x = element_text(size = 11, face = "bold", color = "grey20"),
    axis.ticks = element_blank(),
    axis.ticks.length.y = unit(0, "pt"),
    legend.position = "bottom",
    legend.text = element_text(size = 10),
    plot.title = element_text(face = "bold", size = 15),
    plot.subtitle = element_text(size = 10.5, color = "grey30",
                                 margin = margin(b = 8)),
    plot.caption = element_text(size = 8, color = "grey45", hjust = 0),
    plot.margin = margin(12, 18, 10, 12)
  )

out_file <- file.path(out_dir, "modeling-hubs-timeline.png")
ggsave(out_file, p, width = 13.33, height = 7.5, dpi = 200, bg = "white")
cat("Wrote", out_file, "\n")
cat("Hubs plotted:", nrow(hubs),
    "(", sum(hubs$on_original), "from original figure,",
    sum(!hubs$on_original), "added from hubverse )\n")
