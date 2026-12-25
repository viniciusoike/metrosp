# ci_validate.R
# -----------------------------------------------------------------------------
# Compare a rebuilt batch with the published one. Runs in the scheduled refresh,
# on data pull requests and before every publication, after tar_make() has
# rebuilt the datasets and staged data-raw/cache/.
#
#   Rscript data-raw/ci/ci_validate.R
#
# Downloads the previously published batch from the `data-latest` release,
# compares it against the fresh build, writes the markdown report that becomes
# the PR body and the run summary, and exits non-zero if any blocking check
# failed. METROSP_ALLOW_REMOVALS=true lets an approved removal of published rows
# or a new dataset through; it is an input of data-refresh.yaml and
# data-publish.yaml.
#
# Structural + schema checks already ran inside the graph (values_ok and
# schema_ok targets);
# what happens here is everything that needs the baseline.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(dplyr)
  library(sf)
  library(stringr)
})

targets::tar_source("data-raw/R")

REPORT_PATH <- here::here("data-raw/outputs/validation-report.md")
BASELINE_TAG <- "data-latest"

# --- Fetch the previously published batch ------------------------------------

baseline_dir <- file.path(tempdir(), "metrosp-baseline")
dir.create(baseline_dir, showWarnings = FALSE, recursive = TRUE)

# NULL only for a confirmed first publication. Any failure to reach or load an
# existing baseline aborts here, before the report is written, so a broken
# download cannot pass as a run with nothing to compare against.
baseline <- fetch_baseline(BASELINE_TAG, baseline_dir)

if (is.null(baseline)) {
  cli::cli_alert_warning(
    "Baseline-dependent checks (shrinkage, coverage regression, retroactive
     drift, magnitude outliers) are skipped."
  )
} else {
  cli::cli_alert_success("Baseline loaded: {length(baseline)} dataset{?s}.")
}

# --- Validate ----------------------------------------------------------------

datasets <- targets::tar_read(datasets)
dim_station <- targets::tar_read(dim_station)
dim_station_alias <- targets::tar_read(dim_station_alias)
result <- validate_refresh(
  datasets,
  baseline,
  dim_station = dim_station,
  dim_station_alias = dim_station_alias,
  allow_removals = Sys.getenv("METROSP_ALLOW_REMOVALS") == "true"
)

# A partial refresh (e.g. Dataverse unreachable) is recorded by the workflow so
# the PR says which source is stale rather than silently implying both moved.
partial <- Sys.getenv("METROSP_PARTIAL_REFRESH", unset = "")
report <- result$report
if (nzchar(partial)) {
  report <- paste0(
    report,
    "\n### ⚠️ Partial refresh\n\n",
    partial,
    "\n"
  )
}

writeLines(report, REPORT_PATH)
cli::cli_alert_info("Report written to {.path {REPORT_PATH}}.")
cat("\n", report, "\n", sep = "")

summary_path <- Sys.getenv("GITHUB_STEP_SUMMARY")
if (nzchar(summary_path)) {
  write(report, summary_path, append = TRUE)
}

if (!result$ok) {
  cli::cli_abort("Validation failed; refusing to publish.")
}
