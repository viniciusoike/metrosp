# validate_refresh.R
# -----------------------------------------------------------------------------
# Differential validation for the scheduled refresh: compare a freshly built
# batch against the previously published one and decide whether it is safe to
# publish.
#
# Structural invariants live in tests/testthat/helper-checks.R and are shared
# with the package test suite (see the note there). What is here is everything
# that needs a *baseline* and therefore cannot live in tests/: shrinkage,
# per-line coverage regressions, retroactive restatements, and magnitude
# outliers.
#
# The retroactive-drift check is the important one. METRO revises
# already-published years (the 2026-07-29 batch restated "Demanda - 2016"),
# which no structural check can see: the restated data is perfectly well-formed,
# it just disagrees with what was published last week. That is reported, never
# failed -- restatements are legitimate, they just must not pass unnoticed.
# -----------------------------------------------------------------------------

checks_helper <- function() here::here("tests/testthat/helper-checks.R")

# Gate freshly built values before staging or refreezing.
check_built_datasets <- function(datasets) {
  source(checks_helper(), local = TRUE)
  problems <- unlist(check_all_datasets(datasets), use.names = FALSE)
  if (length(problems) > 0) {
    cli::cli_abort(c(
      "Built datasets failed validation; refusing to stage or freeze.",
      stats::setNames(problems, rep("x", length(problems)))
    ))
  }
  return(invisible(TRUE))
}

# Join keys per dataset, used for the retroactive-drift comparison.
.drift_keys <- list(
  line_entries_monthly = c("date", "line_number", "metric"),
  line_transported_monthly = c("date", "line_number", "metric"),
  station_transported_monthly = c("date", "line_number", "station_id"),
  station_entries_daily = c("date", "line_number", "station_id"),
  line_service_monthly = c("date", "line_number", "metric"),
  line_infrastructure_monthly = c("date", "line_number", "metric")
)

.drift_values <- list(
  line_entries_monthly = "value",
  line_transported_monthly = "value",
  station_transported_monthly = "value",
  station_entries_daily = "value",
  line_service_monthly = "value",
  line_infrastructure_monthly = "value"
)

.first_schema_versions <- c(
  line_service_monthly = "2.1.0",
  line_infrastructure_monthly = "2.2.0"
)

# 1.x published each dataset under a different name, so the adapter has to
# rename before anything keyed on the 2.0 names can find the baseline.
.legacy_dataset_names <- c(
  passengers_entrance = "line_entries_monthly",
  passengers_transported = "line_transported_monthly",
  station_averages = "station_transported_monthly",
  station_daily = "station_entries_daily",
  lines = "rail_lines",
  stations = "rail_stations"
)

# Translate the 1.x release contract before comparing it with a 2.0 build.
# Keep this adapter through the first successful 2.0 publication; remove it
# only after data-latest itself carries the 2.0 schema.
normalize_baseline_schema <- function(datasets) {
  # Rename first. Every lookup below, and every caller, keys on the 2.0 names,
  # so renaming last leaves the loop iterating an empty intersection and the
  # whole adapter a silent no-op.
  legacy <- intersect(names(.legacy_dataset_names), names(datasets))
  names(datasets)[match(legacy, names(datasets))] <-
    unname(.legacy_dataset_names[legacy])

  # 1.x published transported counts in thousands; 2.0 counts passengers.
  if ("passengers_transported" %in% legacy) {
    datasets$line_transported_monthly$value <-
      datasets$line_transported_monthly$value * 1000
  }

  for (name in intersect(names(.drift_keys), names(datasets))) {
    dat <- datasets[[name]]

    # 2.0 drops METRO's SISTEMA row, so a 1.x baseline still carries it. Left
    # in, the intended removal reads as a 630-row shrinkage.
    if ("line_number" %in% names(dat)) {
      dat <- dat[!dat$line_number %in% 99, , drop = FALSE]
    }

    # The station transported table drops Line 5's post-handover
    # turnstile-only rows (Aug 2018+), so a 1.x baseline still carrying them
    # would read as shrinkage. Filter before comparing.
    if (
      name == "station_transported_monthly" &&
        all(c("line_number", "date") %in% names(dat))
    ) {
      dat <- dat[
        !(dat$line_number %in% 5L & dat$date >= as.Date("2018-08-01")),
        ,
        drop = FALSE
      ]
    }

    if ("metric_abb" %in% names(dat)) {
      dat$metric_name <- dat$metric
      dat$metric_name_pt <- dat$metric_pt
      dat$metric <- dat$metric_abb
      dat$metric_abb <- NULL
      dat$metric_pt <- NULL
    }
    if ("avg_passenger" %in% names(dat)) {
      names(dat)[names(dat) == "avg_passenger"] <- "value"
    }
    if ("passengers" %in% names(dat)) {
      names(dat)[names(dat) == "passengers"] <- "value"
    }
    datasets[[name]] <- dat
  }
  return(datasets)
}

add_baseline_station_ids <- function(baseline, dim_station, dim_station_alias) {
  station_members <- dim_station |>
    dplyr::select(station_member_id, station_id, station_name)

  alias_lookup <- dim_station_alias |>
    dplyr::filter(!grepl("^geosampa_", source)) |>
    dplyr::select(station_name = station_name_raw, station_member_id) |>
    dplyr::left_join(
      station_members |>
        dplyr::select(station_member_id, station_id),
      by = "station_member_id"
    ) |>
    dplyr::select(station_name, station_id)

  canonical_lookup <- station_members |>
    dplyr::select(station_name, station_id)

  station_lookup <- dplyr::bind_rows(alias_lookup, canonical_lookup) |>
    dplyr::distinct() |>
    dplyr::add_count(station_name) |>
    dplyr::filter(n == 1L) |>
    dplyr::select(-n)

  baseline <- baseline |>
    dplyr::left_join(station_lookup, by = "station_name")

  return(baseline)
}

#' Validate a rebuilt batch against the previously published one.
#'
#' @param new Named list of freshly built datasets.
#' @param baseline Named list of previously published datasets, or NULL for a
#'   confirmed first publication (differential checks are skipped, structural
#'   ones still run). Use fetch_baseline(), which never returns NULL for a
#'   release it failed to load.
#' @param magnitude_tol Relative deviation from a line's trailing 12-month
#'   median above which a month is flagged.
#' @return A list with `ok` (logical), `failures`, `warnings`, and `report`
#'   (markdown).
validate_refresh <- function(
  new,
  baseline = NULL,
  dim_station = NULL,
  dim_station_alias = NULL,
  magnitude_tol = 0.4
) {
  source(checks_helper(), local = TRUE)

  failures <- character(0)
  warnings <- character(0)
  notes <- character(0)

  # --- Structural (shared with the package test suite) -----------------------
  structural <- check_all_datasets(new)
  for (nm in names(structural)) {
    failures <- c(failures, structural[[nm]])
  }

  # --- Freshness (warn only; an irregular upstream is normal) ---------------
  for (nm in names(.drift_keys)) {
    if (!is.null(new[[nm]]) && nm != "line_infrastructure_monthly") {
      warnings <- c(warnings, check_freshness(new[[nm]], nm))
    }
  }

  if (is.null(baseline)) {
    notes <- c(
      notes,
      "No baseline: first publication; differential checks skipped."
    )
    return(validation_result(failures, warnings, notes, list()))
  }

  baseline_version <- attr(baseline, "schema_version")
  baseline <- normalize_baseline_schema(baseline)

  drift <- list()

  for (nm in names(.drift_keys)) {
    if (is.null(new[[nm]])) {
      next
    }
    # A baseline that loaded but has nothing under this name means the two
    # contracts disagree -- a rename the adapter above does not cover. Skipping
    # it quietly is how a batch reports "validation passed" having compared
    # nothing, so fail instead.
    if (is.null(baseline[[nm]])) {
      first_version <- .first_schema_versions[nm]
      if (
        length(first_version) == 1L &&
          !is.na(first_version) &&
          length(baseline_version) == 1L &&
          !is.na(baseline_version) &&
          base::package_version(baseline_version) <
            base::package_version(first_version)
      ) {
        notes <- c(
          notes,
          paste(
            sprintf("%s: first publication;", nm),
            "no earlier asset to compare"
          )
        )
        next
      }
      failures <- c(
        failures,
        sprintf(
          "%s: absent from the baseline; differential checks cannot run",
          nm
        )
      )
      next
    }
    nw <- new[[nm]]
    bl <- baseline[[nm]]

    if ("station_id" %in% names(nw) && !"station_id" %in% names(bl)) {
      if (is.null(dim_station) || is.null(dim_station_alias)) {
        failures <- c(
          failures,
          sprintf("%s: station dimensions are required for a 1.x baseline", nm)
        )
        next
      }

      bl <- add_baseline_station_ids(bl, dim_station, dim_station_alias)
      missing_names <- unique(bl$station_name[is.na(bl$station_id)])
      if (length(missing_names) > 0) {
        failures <- c(
          failures,
          sprintf(
            "%s: baseline station names do not resolve: %s",
            nm,
            paste(utils::head(missing_names, 10), collapse = ", ")
          )
        )
        next
      }
    }

    # --- Shrinkage (hard fail) ----------------------------------------------
    if (nrow(nw) < nrow(bl)) {
      failures <- c(
        failures,
        sprintf(
          "%s: row count shrank %d -> %d (%+d)",
          nm,
          nrow(bl),
          nrow(nw),
          nrow(nw) - nrow(bl)
        )
      )
    }

    # --- Per-line coverage regression (hard fail) ---------------------------
    cov_new <- line_coverage(nw)
    cov_old <- line_coverage(bl)
    for (ln in intersect(names(cov_old), names(cov_new))) {
      if (cov_new[[ln]] < cov_old[[ln]]) {
        failures <- c(
          failures,
          sprintf(
            "%s: line %s lost coverage (%s -> %s)",
            nm,
            ln,
            format(cov_old[[ln]]),
            format(cov_new[[ln]])
          )
        )
      }
    }
    lost_lines <- setdiff(names(cov_old), names(cov_new))
    if (length(lost_lines) > 0) {
      failures <- c(
        failures,
        sprintf(
          "%s: line(s) %s disappeared entirely",
          nm,
          paste(lost_lines, collapse = ", ")
        )
      )
    }

    # --- Retroactive drift (report only) ------------------------------------
    drift[[nm]] <- compare_overlap(
      nw,
      bl,
      keys = .drift_keys[[nm]],
      value = .drift_values[[nm]]
    )

    # --- Magnitude outliers (warn) ------------------------------------------
    if (nm != "line_infrastructure_monthly") {
      warnings <- c(
        warnings,
        magnitude_outliers(nw, nm, .drift_values[[nm]], magnitude_tol)
      )
    }

    # --- New rows (informational) -------------------------------------------
    added <- nrow(nw) - nrow(bl)
    if (added > 0) {
      notes <- c(notes, sprintf("%s: %+d row(s)", nm, added))
    }
  }

  validation_result(failures, warnings, notes, drift)
}

# Inner-join new against baseline on keys and count value disagreements over the
# overlapping period. Returns a list with the count and a per-year breakdown.
compare_overlap <- function(new, baseline, keys, value) {
  keys <- intersect(keys, intersect(names(new), names(baseline)))
  if (length(keys) == 0 || !value %in% names(new)) {
    return(NULL)
  }

  a <- new[, c(keys, value), drop = FALSE]
  b <- baseline[, c(keys, value), drop = FALSE]
  names(b)[names(b) == value] <- ".baseline"

  merged <- merge(a, b, by = keys, all = FALSE)
  if (nrow(merged) == 0) {
    return(NULL)
  }

  changed <- !near_enough(merged[[value]], merged$.baseline)
  n_changed <- sum(changed, na.rm = TRUE)

  if (n_changed == 0) {
    return(list(n_compared = nrow(merged), n_changed = 0L, by_year = NULL))
  }

  years <- as.integer(format(merged$date[changed], "%Y"))
  by_year <- sort(table(years), decreasing = TRUE)

  list(
    n_compared = nrow(merged),
    n_changed = n_changed,
    by_year = by_year
  )
}

# NA-aware near-equality: two NAs agree, one NA disagrees.
near_enough <- function(x, y, tol = 1e-8) {
  both_na <- is.na(x) & is.na(y)
  one_na <- xor(is.na(x), is.na(y))
  out <- rep(FALSE, length(x))
  out[both_na] <- TRUE
  ok <- !both_na & !one_na
  out[ok] <- abs(x[ok] - y[ok]) <= tol * pmax(1, abs(y[ok]))
  out
}

# Flag line-months whose value departs sharply from that line's own trailing
# 12-month median. Catches unit changes and parsing regressions that leave the
# data structurally valid but numerically absurd.
magnitude_outliers <- function(df, name, value, tol) {
  if (!all(c("date", "line_number", value) %in% names(df))) {
    return(character(0))
  }
  if ("metric" %in% names(df)) {
    df <- df[df$metric == "total", , drop = FALSE]
  }
  if (nrow(df) == 0) {
    return(character(0))
  }

  agg <- stats::aggregate(
    df[[value]],
    by = list(date = df$date, line_number = df$line_number),
    FUN = sum,
    na.rm = TRUE
  )
  names(agg)[3] <- "value"

  problems <- character(0)
  for (ln in unique(agg$line_number)) {
    sub <- agg[agg$line_number == ln, , drop = FALSE]
    sub <- sub[order(sub$date), , drop = FALSE]
    if (nrow(sub) < 13) {
      next
    }
    latest <- sub[nrow(sub), ]
    window <- sub$value[(nrow(sub) - 12):(nrow(sub) - 1)]
    med <- stats::median(window, na.rm = TRUE)
    if (is.na(med) || med == 0) {
      next
    }
    dev <- (latest$value - med) / med
    if (abs(dev) > tol) {
      problems <- c(
        problems,
        sprintf(
          "%s: line %s at %s is %+.0f%% vs its trailing 12-month median",
          name,
          ln,
          format(latest$date),
          dev * 100
        )
      )
    }
  }
  problems
}

# --- Reporting ---------------------------------------------------------------

validation_result <- function(failures, warnings, notes, drift) {
  list(
    ok = length(failures) == 0,
    failures = failures,
    warnings = warnings,
    notes = notes,
    drift = drift,
    report = render_report(failures, warnings, notes, drift)
  )
}

bullets <- function(x) {
  if (length(x) == 0) {
    return(NULL)
  }
  paste0("- ", x, collapse = "\n")
}

# The markdown here becomes the body of the refresh PR. It is written to be
# read first and skimmed fast: verdict, then what changed, then the detail.
render_report <- function(failures, warnings, notes, drift) {
  lines <- c(
    if (length(failures) == 0) {
      "## ✅ Validation passed"
    } else {
      "## ❌ Validation failed"
    },
    ""
  )

  if (length(failures) > 0) {
    lines <- c(lines, "### Blocking", "", bullets(failures), "")
  }

  changed_any <- FALSE
  drift_lines <- character(0)
  for (nm in names(drift)) {
    d <- drift[[nm]]
    if (is.null(d)) {
      next
    }
    if (d$n_changed == 0) {
      drift_lines <- c(
        drift_lines,
        sprintf(
          "- **%s**: no restatements (%d rows compared)",
          nm,
          d$n_compared
        )
      )
    } else {
      changed_any <- TRUE
      by_year <- paste(
        sprintf("%s (%d)", names(d$by_year), as.integer(d$by_year)),
        collapse = ", "
      )
      drift_lines <- c(
        drift_lines,
        sprintf(
          "- **%s**: %d of %d overlapping values changed — %s",
          nm,
          d$n_changed,
          d$n_compared,
          by_year
        )
      )
    }
  }

  if (length(drift_lines) > 0) {
    lines <- c(
      lines,
      "### Retroactive restatements",
      "",
      if (changed_any) {
        paste(
          "Upstream changed values it had already published. This is normal for",
          "METRO but worth a look before merging."
        )
      } else {
        "None — every overlapping value matches the previous release."
      },
      "",
      drift_lines,
      ""
    )
  }

  if (length(notes) > 0) {
    lines <- c(lines, "### Changes", "", bullets(notes), "")
  }

  if (length(warnings) > 0) {
    lines <- c(lines, "### Warnings", "", bullets(warnings), "")
  }

  paste(lines, collapse = "\n")
}

# --- Baseline loading --------------------------------------------------------

#' Download and load the previously published batch.
#'
#' NULL means only one thing: gh confirmed the release does not exist, so this
#' is the first publication. A release that exists but cannot be loaded aborts,
#' because skipping the differential checks on a broken download would let the
#' batch through having compared nothing.
#'
#' @param tag Release tag holding the baseline.
#' @param dir Directory to download the assets into.
#' @return Named list of baseline datasets, or NULL for a first publication.
fetch_baseline <- function(tag, dir) {
  if (!release_exists(tag)) {
    cli::cli_alert_info("No {.val {tag}} release yet; this is a first publish.")
    return(NULL)
  }

  if (length(release_asset_names(tag)) == 0) {
    cli::cli_abort("Release {.val {tag}} exists but carries no assets.")
  }

  download_release_assets(tag, dir)
  return(load_baseline(dir))
}

#' Load the previously published batch from a directory of release assets.
#' Aborts when the manifest or any asset it lists cannot be read.
load_baseline <- function(dir) {
  manifest <- tryCatch(read_manifest(dir), error = function(e) {
    cli::cli_abort("Could not read the baseline manifest.", parent = e)
  })
  if (!is.list(manifest$datasets) || length(manifest$datasets) == 0) {
    cli::cli_abort("The baseline manifest lists no datasets.")
  }

  out <- list()
  for (nm in names(manifest$datasets)) {
    path <- file.path(dir, manifest$datasets[[nm]]$file)
    out[[nm]] <- tryCatch(readRDS(path), error = function(e) {
      cli::cli_abort("Could not read baseline asset {.val {nm}}.", parent = e)
    })
  }
  attr(out, "schema_version") <- manifest$schema_version
  return(out)
}
