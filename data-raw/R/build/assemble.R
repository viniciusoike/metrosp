# assemble.R
# -----------------------------------------------------------------------------
# Harmonize the 2016-2019 (historic), current-era (2020-present), and Lines
# 4/5 sources into the four exported passenger/station datasets. Refactored
# from the former monolithic builder: each section becomes a function taking its inputs as
# arguments (historic / Lines 4/5 read from the committed processed CSVs;
# current-era passed in from the import builders). Sanity checks (stopifnot)
# live inside the relevant function so a failed check fails that target.
# -----------------------------------------------------------------------------

library(dplyr, warn.conflicts = FALSE)

# map_metric() and the .cols_* constants live in dims.R, next to the dimension
# tables they read.

# --- Line 5, August 2018 -------------------------------------------------------
# ViaMobilidade took over Line 5 on August 4, 2018. METRO's files cover August
# 1-3, all business days, and the Dataverse covers August 4-31. Neither source
# has the whole month, so the importers drop it and these functions add it up.

.line5_handover <- as.Date("2018-08-01")

# Station-days of the handover month, tagged with their calendar role.
line5_handover_days <- function(daily_4_5) {
  days <- daily_4_5 |>
    filter(
      line_number == 5L,
      lubridate::floor_date(date, "month") == .line5_handover
    )
  month <- seq(.line5_handover, by = "day", length.out = 31)
  if (!setequal(month[!month %in% days$date], month[1:3])) {
    cli::cli_abort(
      "The Lines 4/5 feed must cover Line 5 from August 4 to 31, 2018."
    )
  }
  days
}

# METRO's business days in the month, all before the handover.
.line5_metro_days <- 3L

#' @param psg_historic Raw historic passengers tibble, in thousands.
#' @param measure Either "entrance" or "transport".
#' @param daily_4_5 Lines 4/5 daily tibble (committed CSV).
line5_handover_month <- function(psg_historic, measure, daily_4_5) {
  metro <- psg_historic |>
    filter(
      .data$measure == .env$measure,
      line_number == 5L,
      date == .line5_handover
    ) |>
    mutate(metric_abb = map_metric(variable))
  metro <- stats::setNames(metro$value * 1000, metro$metric_abb)
  if (!all(is.finite(metro[c("total", "max")]))) {
    cli::cli_abort(
      "METRO's {measure} total and peak for Line 5 in August 2018 are missing."
    )
  }

  daily <- line5_handover_days(daily_4_5) |>
    summarise(value = sum(passengers), .by = c(date, line_number)) |>
    entrance_tag_days()
  business <- daily$value[daily$is_business_day]

  # METRO has no Saturday or Sunday, so those averages come from the Dataverse.
  daily |>
    entrance_monthly_metrics() |>
    mutate(
      mdu = (metro[["total"]] + sum(business)) /
        (.line5_metro_days + length(business)),
      total = metro[["total"]] + total,
      max = pmax(metro[["max"]], max)
    ) |>
    entrance_to_long()
}

#' @param stations_historic Raw historic station-averages tibble, in thousands.
line5_handover_stations <- function(stations_historic, daily_4_5) {
  metro_line5 <- stations_historic |>
    filter(strip_footnotes(line_name_full) == "Linha 5 - Lil\u00e1s") |>
    transmute(
      date,
      station_name = strip_footnotes(name_station),
      metro = value * 1000
    )
  metro <- metro_line5 |>
    filter(date == .line5_handover, is.finite(metro)) |>
    select(-date)

  # METRO ran the same stations in July, so each one needs an August average.
  july <- metro_line5$station_name[metro_line5$date == as.Date("2018-07-01")]
  missing <- setdiff(july, metro$station_name)
  if (length(missing) > 0) {
    cli::cli_abort(
      "METRO's August 2018 average is missing for {.val {missing}} on Line 5."
    )
  }

  stations <- line5_handover_days(daily_4_5) |>
    entrance_tag_days() |>
    filter(is_business_day) |>
    summarise(
      total = sum(passengers),
      n_days = n(),
      .by = c(line_number, station_name)
    )
  if (!all(metro$station_name %in% stations$station_name)) {
    cli::cli_abort("METRO and the Dataverse name Line 5 stations differently.")
  }

  # A station METRO does not list averages only the days the feed reports.
  stations |>
    left_join(
      metro,
      by = join_by(station_name),
      relationship = "one-to-one"
    ) |>
    mutate(
      metro_days = if_else(is.na(metro), 0L, .line5_metro_days),
      avg_passenger = (coalesce(metro, 0) * metro_days + total) /
        (metro_days + n_days),
      date = .line5_handover,
      year = 2018
    ) |>
    select(date, line_number, station_name, avg_passenger, year)
}

# --- line_entries_monthly -----------------------------------------------------

#' @param psg_historic Raw historic passengers tibble (entrance + transport).
#' @param entrance_current Current-era entrance tibble (import builder output).
#' @param entrance_4_5 Lines 4/5 entrance tibble (committed CSV).
#' @param daily_4_5 Lines 4/5 daily tibble (committed CSV), for August 2018.
assemble_entrance <- function(
  psg_historic,
  entrance_current,
  entrance_4_5,
  daily_4_5
) {
  entrance_hist <- psg_historic |>
    filter(measure == "entrance") |>
    mutate(metric_abb = map_metric(variable)) |>
    left_join(
      select(dim_metric, metric_abb, metric, metric_pt),
      by = "metric_abb"
    ) |>
    # METRO's August 2018 row for Line 5 covers only the days before the
    # handover; line5_handover_month() adds the rest of the month.
    filter_out(line_number == 5L & date >= .line5_handover)

  entrance_20 <- entrance_current |>
    left_join(select(dim_metric, metric_abb, metric_pt), by = "metric_abb") |>
    mutate(line_number = as.integer(line_number)) |>
    left_join(metro_lines, by = join_by(line_number))

  entrance_4_5 <- entrance_4_5 |>
    bind_rows(line5_handover_month(psg_historic, "entrance", daily_4_5)) |>
    left_join(select(dim_metric, metric_abb, metric_pt), by = "metric_abb") |>
    left_join(metro_lines, by = join_by(line_number))

  line_entries_monthly <- bind_rows(entrance_hist, entrance_20) |>
    # Adjust values to match Lines 4/5 (Dataverse source)
    mutate(value = value * 1000)

  line_entries_monthly <- bind_rows(line_entries_monthly, entrance_4_5)

  if (anyNA(line_entries_monthly$line_number)) {
    cli::cli_abort("Unparsed line number reached assemble_entrance().")
  }

  line_entries_monthly <- line_entries_monthly |>
    filter(line_number != 99L) |>
    drop_trailing_na(value) |>
    # Processed inputs retain the 1.x names; the public contract changes here.
    rename(
      metric_name = metric,
      metric_name_pt = metric_pt,
      metric = metric_abb
    ) |>
    mutate(year = as.integer(year), line_number = as.integer(line_number)) |>
    select(all_of(.cols_psg)) |>
    arrange(date, line_number, metric)

  stopifnot(
    "NA dates in line_entries_monthly" = !any(is.na(line_entries_monthly$date)),
    "NA line numbers in line_entries_monthly" = !any(
      is.na(line_entries_monthly$line_number)
    )
  )

  line_entries_monthly
}

# --- line_transported_monthly --------------------------------------------------

#' @param psg_historic Raw historic passengers tibble (entrance + transport).
#' @param transported_current Current-era transported tibble (builder output).
#' @param transported_4_5 Lines 4/5 transported tibble (committed CSV).
#' @param daily_4_5 Lines 4/5 daily tibble (committed CSV), for August 2018.
assemble_transported <- function(
  psg_historic,
  transported_current,
  transported_4_5,
  daily_4_5
) {
  transported_hist <- psg_historic |>
    filter(measure == "transport") |>
    mutate(metric_abb = map_metric(variable)) |>
    left_join(
      select(dim_metric, metric_abb, metric, metric_pt),
      by = "metric_abb"
    ) |>
    # As in assemble_entrance(), line5_handover_month() builds August 2018.
    filter_out(line_number == 5L & date >= .line5_handover)

  transported_20 <- transported_current |>
    left_join(select(dim_metric, metric_abb, metric_pt), by = "metric_abb") |>
    mutate(line_number = as.integer(line_number)) |>
    left_join(metro_lines, by = join_by(line_number))

  transported_4_5 <- transported_4_5 |>
    bind_rows(line5_handover_month(psg_historic, "transport", daily_4_5)) |>
    left_join(select(dim_metric, metric_abb, metric_pt), by = "metric_abb") |>
    left_join(metro_lines, by = join_by(line_number))

  line_transported_monthly <- bind_rows(transported_hist, transported_20) |>
    # METRO publishes transported counts in thousands; 2.0 counts passengers,
    # like every other demand table. Dataverse already counts individuals.
    mutate(value = value * 1000)

  line_transported_monthly <- bind_rows(
    line_transported_monthly,
    transported_4_5
  )

  if (anyNA(line_transported_monthly$line_number)) {
    cli::cli_abort("Unparsed line number reached assemble_transported().")
  }

  line_transported_monthly <- line_transported_monthly |>
    filter(line_number != 99L) |>
    drop_trailing_na(value) |>
    # Processed inputs retain the 1.x names; the public contract changes here.
    rename(
      metric_name = metric,
      metric_name_pt = metric_pt,
      metric = metric_abb
    ) |>
    mutate(year = as.integer(year), line_number = as.integer(line_number)) |>
    select(all_of(.cols_psg)) |>
    arrange(date, line_number, metric)

  stopifnot(
    "NA dates in line_transported_monthly" = !any(
      is.na(line_transported_monthly$date)
    ),
    "NA line numbers in line_transported_monthly" = !any(
      is.na(line_transported_monthly$line_number)
    )
  )

  line_transported_monthly
}

# --- line_service_monthly -----------------------------------------------------

#' @param service_current Current-era service tibble (committed CSV).
assemble_service <- function(service_current) {
  line_service_monthly <- service_current |>
    mutate(year = as.integer(year), line_number = as.integer(line_number)) |>
    drop_trailing_na(value) |>
    left_join(metro_lines, by = join_by(line_number)) |>
    left_join(dim_service_metric, by = join_by(metric)) |>
    select(all_of(.cols_psg)) |>
    arrange(date, line_number, metric)

  stopifnot(
    "NA dates in line_service_monthly" = !anyNA(line_service_monthly$date),
    "Unlabelled line or metric in line_service_monthly" = !anyNA(
      line_service_monthly[c("line_name", "metric_name", "metric_name_pt")]
    )
  )

  line_service_monthly
}

# --- line_infrastructure_monthly ---------------------------------------------

#' @param infrastructure_monthly Observed snapshots from the committed CSV.
assemble_infrastructure <- function(infrastructure_monthly) {
  line_infrastructure_monthly <- infrastructure_monthly |>
    mutate(
      year = as.integer(format(date, "%Y")),
      line_number = as.integer(line_number)
    ) |>
    left_join(metro_lines, by = join_by(line_number)) |>
    left_join(dim_infrastructure_metric, by = join_by(metric)) |>
    select(all_of(.cols_psg)) |>
    arrange(date, line_number, metric)

  stopifnot(
    "NA dates in line_infrastructure_monthly" = !anyNA(
      line_infrastructure_monthly$date
    ),
    "Unlabelled line or metric in line_infrastructure_monthly" = !anyNA(
      line_infrastructure_monthly[c(
        "line_name",
        "metric_name",
        "metric_name_pt"
      )]
    )
  )

  return(line_infrastructure_monthly)
}

# --- station_transported_monthly --------------------------------------------------------

#' @param stations_historic Raw historic station-averages tibble (committed CSV).
#' @param averages_current Current-era averages tibble (builder output).
#' @param averages_4_5 Lines 4/5 averages tibble (committed CSV).
#' @param daily_4_5 Lines 4/5 daily tibble (committed CSV), for August 2018.
assemble_averages <- function(
  stations_historic,
  averages_current,
  averages_4_5,
  daily_4_5,
  dim_station,
  dim_station_alias
) {
  stations_hist <- stations_historic |>
    # One source month prints the label with a footnote digit ("Linha 5 -
    # Lilás9"); stripping it first means dim_line is the only lookup.
    mutate(line_name_full = strip_footnotes(line_name_full)) |>
    left_join(
      select(dim_line, line_name_full, line_number),
      by = join_by(line_name_full)
    ) |>
    mutate(station_name = strip_footnotes(name_station)) |>
    rename(avg_passenger = value) |>
    select(all_of(.cols_stn_avg_in)) |>
    # line5_handover_stations() builds August 2018 from both sources.
    filter_out(line_number == 5L & date >= .line5_handover) |>
    resolve_stations("metro_historic", dim_station, dim_station_alias)

  averages_current <- resolve_stations(
    averages_current,
    "metro_current_averages",
    dim_station,
    dim_station_alias
  )

  # The station monthly table measures transported passengers (boardings plus
  # transfers). Line 4 sums Bloqueio and Integracao, and Line 5's single count
  # already includes transfers (#75).
  averages_4_5 <- averages_4_5 |>
    bind_rows(line5_handover_stations(stations_historic, daily_4_5)) |>
    resolve_stations("dataverse_averages", dim_station, dim_station_alias)

  station_transported_monthly <- bind_rows(stations_hist, averages_current) |>
    mutate(avg_passenger = avg_passenger * 1000)

  station_transported_monthly <- bind_rows(
    station_transported_monthly,
    averages_4_5
  ) |>
    left_join(metro_lines, join_by(line_number))

  station_transported_monthly <- station_transported_monthly |>
    drop_trailing_na(avg_passenger) |>
    rename(value = avg_passenger) |>
    mutate(
      year = as.integer(year),
      line_number = as.integer(line_number),
      metric = "mdu"
    ) |>
    left_join(dim_metric_public, by = join_by(metric)) |>
    select(all_of(.cols_stn_avg_out)) |>
    mutate(station_order = paste(line_number, station_name, sep = "_")) |>
    arrange(date, station_order) |>
    select(-station_order)

  stopifnot(
    "NA dates in station_transported_monthly" = !any(is.na(
      station_transported_monthly$date
    )),
    "station_transported_monthly has footnote markers in station_name" = !any(
      stringr::str_detect(
        station_transported_monthly$station_name,
        "[0-9¹²³⁰⁴⁵⁶⁷⁸⁹*]$|\\("
      )
    ),
    # Footnote variants of one station must merge into a single series; a
    # duplicate key here means two sources overlap — investigate, never sum.
    "station_transported_monthly has duplicate date/line/station" = nrow(
      station_transported_monthly
    ) ==
      nrow(distinct(
        station_transported_monthly,
        date,
        line_number,
        station_name
      ))
  )

  station_transported_monthly
}

# --- station_entries_daily -----------------------------------------------------------

#' @param daily_current Current-era daily tibble (builder output).
#' @param daily_4_5 Lines 4/5 daily tibble (committed CSV).
assemble_daily <- function(
  daily_current,
  daily_4_5,
  dim_station,
  dim_station_alias
) {
  station_entries_daily <- daily_current |>
    mutate(passengers = passengers * 1000) |>
    resolve_stations(
      "metro_current_daily",
      dim_station,
      dim_station_alias
    )

  daily_4_5 <- resolve_stations(
    daily_4_5,
    "dataverse_daily",
    dim_station,
    dim_station_alias
  )

  station_entries_daily <- bind_rows(station_entries_daily, daily_4_5)

  station_entries_daily <- left_join(
    station_entries_daily,
    metro_lines,
    join_by(line_number)
  )

  station_entries_daily <- station_entries_daily |>
    drop_trailing_na(passengers) |>
    rename(value = passengers) |>
    mutate(year = as.integer(year), line_number = as.integer(line_number)) |>
    select(all_of(.cols_stn_daily_out)) |>
    mutate(station_order = paste(line_number, station_name, sep = "_")) |>
    arrange(date, station_order) |>
    select(-station_order)

  # --- Sanity checks ---------------------------------------------------------
  stopifnot(
    "NA dates in station_entries_daily" = !any(is.na(
      station_entries_daily$date
    )),
    "station_entries_daily date range starts before 2012" = min(
      station_entries_daily$date
    ) >=
      as.Date("2012-01-01"),
    "station_entries_daily should only have lines 1, 2, 3, 4, 5, 15" = all(
      station_entries_daily$line_number %in% c(1L, 2L, 3L, 4L, 5L, 15L)
    ),
    "station_entries_daily lines 4 and 5 should have NA station_code" = all(
      is.na(station_entries_daily$station_code[
        station_entries_daily$line_number %in% c(4L, 5L)
      ])
    ),
    "station_entries_daily has negative passengers" = all(
      station_entries_daily$value >= 0
    ),
    "station_entries_daily missing station_name" = !any(
      is.na(station_entries_daily$station_name)
    ),
    "station_entries_daily has footnote markers in station_name" = !any(
      stringr::str_detect(
        station_entries_daily$station_name,
        "[0-9¹²³⁰⁴⁵⁶⁷⁸⁹*]$|\\("
      )
    ),
    "station_entries_daily lines 1/2/3/15 missing station_code" = !any(
      is.na(station_entries_daily$station_code[
        station_entries_daily$line_number %in% c(1L, 2L, 3L, 15L)
      ])
    ),
    "station_entries_daily has duplicate date/line/station" = nrow(
      station_entries_daily
    ) ==
      nrow(distinct(station_entries_daily, date, line_number, station_name)),
    "station_entries_daily too few rows (expect > 100k)" = nrow(
      station_entries_daily
    ) >
      100000
  )

  station_entries_daily
}
