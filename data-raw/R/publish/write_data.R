# write_data.R
# -----------------------------------------------------------------------------
# write_all_data() is the single side-effecting writer: it persists each
# assembled object to data/<name>.rda via usethis::use_data(), replacing the
# scattered use_data() calls in the former dataset builders. Run as the terminal
# target of the graph.
# -----------------------------------------------------------------------------

.frozen_datasets <- c(
  "line_entries_monthly",
  "line_transported_monthly",
  "station_transported_monthly",
  "station_entries_daily",
  "line_service_monthly",
  "rail_lines",
  "rail_stations",
  "metro_colors",
  "calendar_spo"
)

#' Datasets to refreeze, from METROSP_FREEZE_DATASETS.
#' A comma-separated list of dataset names; unset or empty selects all nine.
#' write_all_data() validates the names.
freeze_selection <- function() {
  value <- Sys.getenv("METROSP_FREEZE_DATASETS")
  if (!nzchar(trimws(value))) {
    return(.frozen_datasets)
  }
  trimws(strsplit(value, ",", fixed = TRUE)[[1]])
}

#' Write package datasets to data/*.rda.
#' Each argument is an assembled dataset; the parameter name becomes the .rda
#' name. `datasets` selects which ones to write (all nine by default); an
#' unknown name aborts before any file is written. Returns the character
#' vector of dataset names written.
write_all_data <- function(
  line_entries_monthly,
  line_transported_monthly,
  station_transported_monthly,
  station_entries_daily,
  line_service_monthly,
  rail_lines,
  rail_stations,
  metro_colors,
  calendar_spo,
  datasets = .frozen_datasets
) {
  unknown <- setdiff(datasets, .frozen_datasets)
  if (length(datasets) == 0 || length(unknown) > 0) {
    cli::cli_abort(c(
      "Invalid dataset selection; nothing was written.",
      "x" = if (length(unknown) > 0) {
        "Unknown: {.val {unknown}}."
      } else {
        "Empty selection."
      },
      "i" = "Choose from {.val {(.frozen_datasets)}}."
    ))
  }

  # Write in the canonical order; unselected arguments are never evaluated.
  selected <- intersect(.frozen_datasets, datasets)
  for (name in selected) {
    do.call(
      usethis::use_data,
      list(as.name(name), overwrite = TRUE),
      envir = environment()
    )
  }

  selected
}
