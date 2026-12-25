# ci_publish.R
# -----------------------------------------------------------------------------
# Publish the staged batch to the rolling `data-latest` GitHub Release.
#
#   Rscript data-raw/ci/ci_publish.R
#
# Expects data-raw/cache/ to hold the .rds assets and manifest.json written by
# the release_payload target. Creates the release if it does not exist, then
# overwrites the assets in place -- the tag is a moving pointer to "current",
# and manifest.json carries the vintage.
#
# Release I/O goes through data-raw/R/publish/gh_release.R; see that file for why this
# shells out to `gh` rather than using piggyback.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages(library(dplyr))

targets::tar_source("data-raw/R")

TAG <- "data-latest"

cache <- here::here("data-raw/cache")
assets <- list.files(cache, pattern = "\\.(rds|json)$", full.names = TRUE)

if (length(assets) == 0) {
  cli::cli_abort(
    "Nothing staged in {.path {cache}}; run {.code targets::tar_make()} first."
  )
}

manifest <- read_manifest(cache)
cli::cli_alert_info(
  "Publishing {length(assets)} asset{?s} built at {manifest$built_at}
   (commit {manifest$pipeline_commit}, schema {manifest$schema_version})."
)

repo <- github_repo()

# Every batch goes to two tags. `data-latest` is the rolling pointer and is
# overwritten on every run; the dated tag lets an analysis name the month of the
# batch it used. A second publish inside the same month overwrites that month's
# tag with the more complete batch, so a dated tag is revisable, not immutable.
# read_metro_demand() re-checks dated manifests on its TTL to pick that up.
VINTAGE_TAG <- format(Sys.Date(), "data-%Y-%m")

# Publishing is create-then-upload, and for five runs the upload half failed
# while the create half succeeded, leaving a release with a body and no files.
# Nothing noticed, because the script's last word was the create. So the upload
# is now read back and the batch is only reported published once every staged
# file is attached.
publish <- function(tag, title, notes) {
  create_release(tag, title, notes, repo = repo)
  upload_release_assets(assets, tag, repo = repo)

  missing <- setdiff(basename(assets), release_asset_names(tag, repo = repo))
  if (length(missing) > 0) {
    cli::cli_abort(c(
      "Release {.val {tag}} is missing {length(missing)} uploaded asset{?s}.",
      "x" = "{.file {missing}}"
    ))
  }

  stale <- setdiff(release_asset_names(tag, repo = repo), basename(assets))
  if (length(stale) > 0) {
    delete_release_assets(stale, tag, repo = repo)
  }

  return(invisible(tag))
}

publish(
  TAG,
  "Latest data batch",
  paste(
    "Rolling release of the most recent metrosp data batch, rebuilt from",
    "the upstream sources by `data-refresh.yaml`.",
    "",
    "These assets are *not* the package's frozen datasets -- they are the",
    "current data. See `manifest.json` for the vintage, row counts, date",
    "coverage, and SHA-256 of every asset.",
    "",
    "Read these from R with `metrosp::read_metro_demand(\"<dataset>\")`,",
    "`metrosp::read_metro_service()` or `metrosp::read_metro_infrastructure()`,",
    "which check the manifest and cache the download. Each `.rds` asset",
    "also reads with `readRDS()` once downloaded.",
    sep = "\n"
  )
)

publish(
  VINTAGE_TAG,
  paste("Data batch", format(Sys.Date(), "%Y-%m")),
  paste(
    sprintf(
      "The last metrosp data batch published in %s. A later run in the same month replaces it.",
      format(Sys.Date(), "%B %Y")
    ),
    "",
    "Use this tag to name the month of the batch an analysis used while `data-latest` moves on:",
    sprintf(
      "`metrosp::read_metro_demand(\"<dataset>\", vintage = \"%s\")`.",
      format(Sys.Date(), "%Y-%m")
    ),
    sep = "\n"
  )
)
