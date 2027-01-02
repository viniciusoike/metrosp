# ci_status.R
# -----------------------------------------------------------------------------
# Last step of the scheduled refresh: update the tracking issue with failed
# sources and outdated lines.
#
#   Rscript data-raw/ci/ci_status.R
#
# Freshness is read from the published `data-latest` release, so it is checked
# even when the refresh failed or a refresh PR is still waiting to be merged.
# Outside GitHub Actions this only prints the problems.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages(library(dplyr))

targets::tar_source("data-raw/R")
source(checks_helper())

published <- fetch_baseline("data-latest", tempfile("metrosp-published-"))
stale <- unlist(lapply(
  names(.drift_keys),
  \(name) check_freshness(published[[name]], name)
))

problems <- refresh_problems(
  stale,
  dataverse_failed = Sys.getenv("METROSP_DATAVERSE_FAILED") == "true",
  metro_failed = Sys.getenv("METROSP_METRO_FAILED") == "true",
  metro_blocked = Sys.getenv("METROSP_METRO_BLOCKED"),
  infrastructure_failed = Sys.getenv("METROSP_INFRASTRUCTURE_FAILED") == "true",
  job_failed = Sys.getenv("JOB_STATUS") == "failure"
)

if (length(problems) == 0) {
  cli::cli_alert_success("No problems found.")
} else {
  cli::cli_alert_warning("Found {length(problems)} problem{?s}.")
  cli::cli_bullets(stats::setNames(
    cli_escape(problems),
    rep("*", length(problems))
  ))
}

if (Sys.getenv("GITHUB_ACTIONS") == "true") {
  sync_status_issue(problems, run_url = Sys.getenv("RUN_URL"))
}
