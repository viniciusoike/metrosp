# import_metro_current.R
# -----------------------------------------------------------------------------
# Builder functions for current-era (2020-present) METRO data (Lines 1, 2, 3,
# 15), read from the raw transparency-portal CSVs in
# data-raw/metro_sp/metro/csv/ (gitignored).
#
# Each build_*_current() returns an in-memory tibble. refresh_metro() is the
# gated side-effecting step that downloads the files and writes the tables to
# the committed processed CSVs
# (data-raw/outputs/processed/metro_sp_*_current.csv), which the assemble_*()
# functions then read -- mirroring refresh_historic_*() and refresh_dataverse(). This is
# what makes the graph rebuildable offline and gives every upstream change a
# reviewable text diff.
#
# Refactored from the former current-era passenger and station importers.
# -----------------------------------------------------------------------------

library(dplyr, warn.conflicts = FALSE)

# --- Passengers entrance / transported by line -------------------------------

import_psg_line_current <- function(year, variable) {
  path <- get_path_csv(year, variable)
  check_metro_file(path, variable, year)
  clean_psg_line(read_psg_line(path), year = year)
}

#' Build current-era passengers entrance (2020-present).
#' Schema: date, line_number, metric_abb, metric, value, year.
build_entrance_current <- function(years = get_available_years("entrance")) {
  purrr::map(years, \(y) import_psg_line_current(y, "entrance")) |>
    dplyr::bind_rows()
}

#' Build current-era passengers transported (2020-present).
build_transported_current <- function(
  years = get_available_years("transport")
) {
  purrr::map(years, \(y) import_psg_line_current(y, "transport")) |>
    dplyr::bind_rows()
}

# --- Station averages (weekday) by station -----------------------------------

import_stn_avg_current <- function(
  year = 2020,
  datadir = here::here("data-raw/metro_sp/metro/csv")
) {
  path <- get_path_csv(variable = "stations", year = year, datadir = datadir)

  if (length(path) == 0) {
    cli::cli_abort("No station-averages CSV found for {year}.")
  }

  check_metro_file(path, "stations", year)
  clean_stn_avg(read_stn_avg(path), year = year)
}

#' Build current-era station averages (2020-present), lines 1/2/3/15.
#' Schema: date, line_number, station_name, avg_passenger, year.
build_stn_avg_current <- function(years = get_available_years("stations")) {
  purrr::map(years, import_stn_avg_current) |>
    dplyr::bind_rows()
}

# --- Station daily entries ----------------------------------------------------
# One block per month, holding the four lines side by side: days in rows,
# station codes in columns, each block closed by a TOTAL column and separated by
# an empty padding column. The block's title row names the lines it contains
# ("ENTRADAS POR ESTAÇÃO - LINHA 1-AZUL - JAN/2024"), so the left-to-right line
# order is read from the file rather than assumed.

#' Split one month's wide frame at its empty padding columns.
#' make_clean_names() renames those to "x", "x_2", ...
split_stn_daily_blocks <- function(dat) {
  pads <- which(grepl("^x(_\\d+)?$", names(dat)))

  starts <- c(1L, pads + 1L)
  ends <- c(pads - 1L, ncol(dat))

  keep <- starts <= ends
  purrr::map2(starts[keep], ends[keep], \(i, j) dat[, i:j, drop = FALSE])
}

#' Reshape one line's day-by-station block into long form.
clean_stn_daily_block <- function(dat, line_number, year, month_num) {
  names(dat)[1] <- "day"

  dat |>
    # The trailing TOTAL column is the line's own sum, not a station.
    dplyr::select(-dplyr::matches("^total(_\\d+)?$")) |>
    dplyr::mutate(day = as.integer(gsub("\\*", "", day))) |>
    tidyr::pivot_longer(
      cols = -day,
      names_to = "station_code",
      values_to = "passengers",
      values_transform = as_numeric_pt
    ) |>
    dplyr::mutate(
      # Repeated codes (Ana Rosa, Paraíso, Sé) are suffixed by make_clean_names.
      station_code = gsub("_\\d+$", "", trimws(station_code)),
      line_number = line_number,
      year = year,
      date = as.Date(paste(year, month_num, day, sep = "-"))
    )
}

clean_stn_daily <- function(parcels, year) {
  long <- purrr::map(parcels, \(dat) {
    blocks <- split_stn_daily_blocks(dat)
    lines <- attr(dat, "line_numbers")
    month_num <- attr(dat, "month_num")

    if (length(blocks) != length(lines)) {
      cli::cli_abort(c(
        "Daily block layout does not match its title row ({month.abb[month_num]}/{year}).",
        "x" = "Title row names {length(lines)} line{?s} but the data splits into {length(blocks)} block{?s}."
      ))
    }

    purrr::pmap(
      list(blocks, lines),
      \(block, line_number) {
        clean_stn_daily_block(block, line_number, year, month_num)
      }
    )
  })

  dplyr::bind_rows(long) |>
    dplyr::left_join(dim_station_code, by = c("station_code", "line_number")) |>
    dplyr::filter(!is.na(passengers), !is.na(date)) |>
    dplyr::select(dplyr::all_of(.cols_stn_daily)) |>
    dplyr::arrange(date, line_number, station_code)
}

#' Month number of each daily block, read from its title row
#' ("ENTRADAS POR ESTAÇÃO - LINHA 1-AZUL - JAN/2024 (MIL);...").
daily_block_months <- function(titles, year) {
  stamps <- purrr::map(
    stringr::str_extract_all(titles, "[A-Z]{3}/\\d{4}"),
    unique
  )
  expected <- paste0(stringr::str_to_upper(dim_month$month_abb), "/", year)
  months <- match(as.character(stamps), expected)

  if (length(months) == 0L || anyNA(months) || anyDuplicated(months)) {
    cli::cli_abort(c(
      "The {year} daily file must hold one block per month of {year}.",
      "x" = "Its blocks are titled {.val {as.character(stamps)}}."
    ))
  }
  return(months)
}

import_stn_daily_current <- function(year = 2020) {
  path <- get_path_csv(year = year, variable = "stations_daily")
  if (length(path) == 0) {
    cli::cli_abort("No daily station CSV found for year {year}.")
  }

  check_metro_file(path, "stations_daily", year)

  raw_lines <- readLines(path, encoding = "latin1")
  header_rows <- grep("^DIA;", raw_lines)
  months <- daily_block_months(raw_lines[header_rows - 1L], year)

  parcels <- purrr::map2(header_rows, months, \(row, month) {
    dat <- readr::read_delim(
      path,
      delim = ";",
      skip = row - 1L,
      n_max = n_days_in_month(year, month),
      na = c("- ", "-", " - ", ""),
      col_types = readr::cols(.default = readr::col_character()),
      locale = readr::locale(encoding = "ISO-8859-1"),
      show_col_types = FALSE,
      name_repair = janitor::make_clean_names
    )
    attr(dat, "month_num") <- month
    attr(dat, "line_numbers") <- label_line_number(
      split_line_labels(raw_lines[row - 1L])
    )
    dat
  })
  # A month may be laid out before its days are published.
  parcels <- purrr::keep(parcels, \(dat) nrow(dat) > 0L)

  clean_stn_daily(parcels, year = year)
}

#' Build current-era daily station entries (2020-present), lines 1/2/3/15.
#' Schema: date, year, line_number, station_code, station_name, passengers.
build_stn_daily_current <- function(
  years = get_available_years("stations_daily")
) {
  purrr::map(years, import_stn_daily_current) |>
    dplyr::bind_rows()
}

# --- Service (oferta) by line -------------------------------------------------
# A separate portal dataset (/dataset/oferta), one file per year from 2021. Two
# stacked blocks, each a title row naming the measure and its unit, a header row
# ("Mês;Linha 1-Azul ;...") and twelve month rows. Unpublished months are empty
# rows. The rows above the first block vary between files, so blocks are found
# by their titles.

# The lines METRO operates and publishes service for. A file without all of
# them, or without both metrics, is a layout change, not a data gap.
.service_lines <- c(1L, 2L, 3L, 15L)
.service_metrics <- c("headway", "speed")

#' Map a service block title to its metric, checking the unit it states.
service_metric <- function(title) {
  title <- stringi::stri_trans_general(title, "Latin-ASCII")
  metric <- dplyr::case_when(
    grepl("^Intervalo minimo entre trens \\(segundos\\)", title) ~ "headway",
    grepl("^Velocidade comercial \\(km/h\\)", title, ignore.case = TRUE) ~
      "speed"
  )
  if (anyNA(metric)) {
    cli::cli_abort(
      "Unrecognized service block{?s}: {.val {title[is.na(metric)]}}."
    )
  }
  metric
}

#' Read a raw annual service CSV into one wide frame: one row per month and
#' block, one column per line, tagged with the block's metric.
read_service <- function(path) {
  raw_lines <- readLines(path, encoding = "latin1")
  titles <- grep("^(Intervalo|Velocidade)", raw_lines)

  if (length(titles) == 0L) {
    cli::cli_abort("No service blocks found in {.path {path}}.")
  }

  metrics <- service_metric(stringr::str_remove(raw_lines[titles], ";.*$"))
  if (!setequal(metrics, .service_metrics) || anyDuplicated(metrics)) {
    cli::cli_abort(c(
      "Service file {.path {path}} must hold one block per metric.",
      "i" = "Expected {.val {(.service_metrics)}}.",
      "x" = "Found {.val {metrics}}."
    ))
  }

  blocks <- purrr::map2(titles, metrics, \(row, metric) {
    lines <- label_line_number(split_line_labels(raw_lines[row + 1L])[-1])
    missing <- setdiff(.service_lines, lines)
    if (length(missing) > 0) {
      cli::cli_abort(
        "Service block {.val {metric}} in {.path {path}} lacks line{?s} {.val {missing}}."
      )
    }
    body <- raw_lines[row + 1L + seq_len(nrow(dim_month))]
    cells <- stringr::str_split_fixed(body, ";", length(lines) + 2L)

    months <- stringr::str_squish(stringr::str_remove(cells[, 1], "\\*"))
    if (!identical(months, dim_month$month_abb)) {
      cli::cli_abort(c(
        "Service block {.val {metric}} in {.path {path}} does not hold twelve month rows.",
        "x" = "Found {.val {months}}."
      ))
    }

    out <- tibble::as_tibble(
      cells[, seq_len(length(lines) + 1L), drop = FALSE],
      .name_repair = "minimal"
    )
    names(out) <- c("month_abb", lines)
    # Drop the "*" footnote markers ("Jan*") the 2021-2022 files carry.
    out$month_abb <- months
    dplyr::mutate(out, metric = metric, .before = 1)
  })

  dplyr::bind_rows(blocks)
}

#' Reshape a wide annual service frame into the long import schema.
clean_service <- function(dat, year) {
  dat |>
    tidyr::pivot_longer(
      -c(metric, month_abb),
      names_to = "line_number",
      names_transform = as.integer,
      values_to = "value",
      values_transform = as_numeric_pt
    ) |>
    dplyr::left_join(dim_month, by = dplyr::join_by(month_abb)) |>
    dplyr::mutate(
      year = as.integer(local(year)),
      date = as.Date(paste(year, month_num, "01", sep = "-"))
    ) |>
    dplyr::select(dplyr::all_of(.cols_service)) |>
    dplyr::arrange(date, line_number, metric)
}

import_service_current <- function(year) {
  path <- get_path_csv(year, "service")
  if (length(path) != 1L) {
    cli::cli_abort("Expected one service CSV for {year}, found {length(path)}.")
  }
  check_metro_file(path, "service", year)
  clean_service(read_service(path), year = year)
}

#' Build current-era service by line (2021-present), lines 1/2/3/15.
#' Schema: date, year, line_number, metric, value.
build_service_current <- function(years = get_available_years("service")) {
  purrr::map(years, import_service_current) |>
    dplyr::bind_rows()
}

# --- Gated refresh: rewrite the committed current-era processed CSVs ----------

# Filenames carry no year range: the current era is open-ended, and a hardcoded
# range would need renaming every January in an unattended pipeline. This also
# matches the `import_{dataset}` (no period suffix) script convention.
# Both vectors are keyed by the variables of .csv_var_pattern.
.current_csv_names <- c(
  entrance = "metro_sp_passengers_entrance_current.csv",
  transport = "metro_sp_passengers_transported_current.csv",
  stations = "metro_sp_station_averages_current.csv",
  stations_daily = "metro_sp_station_daily_current.csv",
  service = "metro_sp_service_current.csv"
)

# The published dataset each table ends up in, to name it in reports.
.current_datasets <- c(
  entrance = "line_entries_monthly",
  transport = "line_transported_monthly",
  stations = "station_transported_monthly",
  stations_daily = "station_entries_daily",
  service = "line_service_monthly"
)

# Name each station table goes by in dim_station_alias.csv.
.current_station_sources <- c(
  stations = "metro_current_averages",
  stations_daily = "metro_current_daily"
)

#' Stop when a rebuilt table cannot replace the committed one.
#'
#' A file that vanished from the portal, went back to an older version or lost a
#' station parses without errors, so every committed value must still be there.
#' An approved removal passes, as in validate_refresh(). Stations are compared by
#' ID, because METRO renames them. A name without an alias or a station listed
#' twice fails here instead of stopping the build of every dataset.
check_rebuilt_table <- function(new, path, table) {
  committed <- if (file.exists(path)) {
    readr::read_csv(path, show_col_types = FALSE)
  }
  if (table %in% names(.current_station_sources)) {
    inputs <- here::here("data-raw/inputs")
    dim_station <- read_station_dimension(file.path(inputs, "dim_station.csv"))
    dim_station_alias <- read_station_dimension(
      file.path(inputs, "dim_station_alias.csv")
    )
    resolve <- \(dat) {
      resolve_stations(
        dat,
        .current_station_sources[[table]],
        dim_station,
        dim_station_alias
      )
    }
    new <- resolve(new)
    committed <- if (!is.null(committed)) resolve(committed)
  }

  keys <- intersect(
    c("date", "line_number", "metric", "station_id"),
    names(new)
  )
  if (anyDuplicated(new[keys]) > 0) {
    cli::cli_abort(
      "The rebuilt table has more than one value per {.field {keys}}."
    )
  }
  if (is.null(committed) || Sys.getenv("METROSP_ALLOW_REMOVALS") == "true") {
    return(invisible(TRUE))
  }

  lost <- missing_rows(
    new,
    committed,
    .current_datasets[[table]],
    keys = intersect(keys, names(committed)),
    value = intersect(c("value", "avg_passenger", "passengers"), names(new))
  )
  if (length(lost) > 0) {
    cli::cli_abort("The rebuilt table drops committed data. {lost}")
  }
  return(invisible(TRUE))
}

#' Rebuild the current-era processed CSVs from the raw portal files.
#'
#' A table that cannot be rebuilt keeps its committed CSV, and the others are
#' still written.
#'
#' @param blocked Tables not to rebuild, as returned by download_metro().
#' @return Invisibly, `blocked` plus the tables that failed here.
refresh_metro_current <- function(
  blocked = character(0),
  proc_dir = here::here("data-raw/outputs/processed")
) {
  builders <- list(
    entrance = build_entrance_current,
    transport = build_transported_current,
    stations = build_stn_avg_current,
    stations_daily = build_stn_daily_current,
    service = build_service_current
  )

  for (table in setdiff(names(builders), names(blocked))) {
    path <- file.path(proc_dir, .current_csv_names[[table]])
    failure <- tryCatch(
      {
        dat <- builders[[table]]()
        check_rebuilt_table(dat, path, table)
        readr::write_csv(dat, path)
        NULL
      },
      error = error_text
    )
    if (!is.null(failure)) {
      blocked <- block_table(blocked, table, failure)
    }
  }

  for (reason in blocked_lines(blocked)) {
    cli::cli_alert_warning("Kept the committed data of {reason}")
  }
  n_done <- length(builders) - length(blocked)
  cli::cli_alert_success(
    "{n_done} current-era CSV{?s} refreshed in {.path {proc_dir}}."
  )
  return(invisible(blocked))
}

#' One "dataset: reason" line per blocked table.
blocked_lines <- function(blocked) {
  sprintf("%s: %s", .current_datasets[names(blocked)], blocked)
}

#' Refresh every METRO table from the portal and report the blocked ones.
#' Aborts, after writing the report, when no table could be refreshed.
#'
#' ci_refresh.sh passes the lines of `report_path` on to the refresh PR and the
#' tracking issue. The file does not exist after a full refresh.
refresh_metro <- function(
  proc_dir = here::here("data-raw/outputs/processed"),
  report_path = here::here("data-raw/outputs/metro-blocked.txt")
) {
  unlink(report_path)
  # A page that cannot be read blocks all the tables it feeds.
  download <- function(dataset, tables) {
    tryCatch(download_metro(dataset), error = \(e) {
      reason <- sprintf("portal page \"%s\": %s", dataset, error_text(e))
      cli::cli_alert_warning("METRO {reason}")
      stats::setNames(rep(reason, length(tables)), tables)
    })
  }
  blocked <- c(
    download("demanda", setdiff(names(.current_csv_names), "service")),
    download("oferta", "service")
  )
  blocked <- refresh_metro_current(blocked, proc_dir)

  if (length(blocked) > 0) {
    writeLines(blocked_lines(blocked), report_path)
  }
  if (length(blocked) == length(.current_csv_names)) {
    reasons <- cli_escape(blocked_lines(blocked))
    cli::cli_abort(c(
      "No METRO table could be refreshed.",
      stats::setNames(reasons, rep("x", length(reasons)))
    ))
  }
  return(invisible(blocked))
}
