# helper-checks.R
# -----------------------------------------------------------------------------
# Structural invariants for the demand datasets, defined once and asserted from
# two places:
#
#   1. tests/testthat/test-datasets.R -- against the frozen data/*.rda that
#      ships with the package (guards the snapshot; runs on CRAN).
#   2. data-raw/R/publish/validate_refresh.R  -- against the freshly rebuilt datasets in
#      the scheduled pipeline (guards what gets published).
#
# That second caller is the reason these live here rather than in data-raw/R/:
# data-raw is build-ignored, but tests/ ships, so a helper file is the only
# place both can reach. Without this split the frozen snapshot would be tested
# and the fresh data would not -- the exact failure the freeze makes easy to
# miss.
#
# Every function returns a character vector of problems; character(0) means the
# data conforms. Tests assert emptiness, the pipeline reports the contents.
# -----------------------------------------------------------------------------

# --- Generic checks ----------------------------------------------------------

check_columns <- function(df, required, name) {
  missing <- setdiff(required, names(df))
  if (length(missing) == 0) {
    return(character(0))
  }
  sprintf("%s: missing column(s) %s", name, paste(missing, collapse = ", "))
}

check_types <- function(df, types, name) {
  problems <- character(0)
  for (col in intersect(names(types), names(df))) {
    ok <- types[[col]](df[[col]])
    if (!isTRUE(ok)) {
      problems <- c(problems, sprintf("%s$%s: unexpected type", name, col))
    }
  }
  problems
}

check_no_na <- function(df, cols, name) {
  problems <- character(0)
  for (col in intersect(cols, names(df))) {
    n <- sum(is.na(df[[col]]))
    if (n > 0) {
      problems <- c(problems, sprintf("%s$%s: %d NA value(s)", name, col, n))
    }
  }
  problems
}

check_absent_values <- function(df, col, disallowed, name) {
  if (!col %in% names(df)) {
    return(character(0))
  }
  present <- intersect(unique(df[[col]]), disallowed)
  if (length(present) == 0) {
    return(character(0))
  }
  sprintf(
    "%s$%s: disallowed value(s) %s",
    name,
    col,
    paste(present, collapse = ", ")
  )
}

check_non_negative <- function(df, col, name) {
  if (!col %in% names(df)) {
    return(character(0))
  }
  n <- sum(df[[col]] < 0, na.rm = TRUE)
  if (n == 0) {
    return(character(0))
  }
  sprintf("%s$%s: %d negative value(s)", name, col, n)
}

check_values <- function(df, col, allowed, name) {
  if (!col %in% names(df)) {
    return(character(0))
  }
  unexpected <- setdiff(unique(df[[col]]), allowed)
  if (length(unexpected) == 0) {
    return(character(0))
  }
  sprintf(
    "%s$%s: unexpected value(s) %s",
    name,
    col,
    paste(unexpected, collapse = ", ")
  )
}

check_no_duplicates <- function(df, keys, name) {
  keys <- intersect(keys, names(df))
  if (length(keys) == 0) {
    return(character(0))
  }
  n <- sum(duplicated(df[, keys, drop = FALSE]))
  if (n == 0) {
    return(character(0))
  }
  sprintf(
    "%s: %d duplicate row(s) on %s",
    name,
    n,
    paste(keys, collapse = "/")
  )
}

check_rows <- function(df, min_rows, name) {
  if (nrow(df) >= min_rows) {
    return(character(0))
  }
  sprintf("%s: only %d row(s), expected at least %d", name, nrow(df), min_rows)
}

# --- Station-name hygiene ----------------------------------------------------

# Footnote digits/superscripts/asterisks glued on by the source spreadsheets
# ("Sé4", "Brooklin7", "Luz (3)").
.footnote_pattern <- "[0-9¹²³*]$|\\("

# Commercial naming-rights suffixes, which must never reach published data.
.sponsor_names <- c(
  "Carrão-Assaí Atacadista",
  "Penha-Lojas Besni",
  "Saúde-Ultrafarma",
  "Patriarca-Vila Ré"
)
.sponsor_plain <- c("Carrão", "Penha", "Saúde", "Patriarca")

check_station_names <- function(x, name) {
  problems <- character(0)

  marked <- unique(x[grepl(.footnote_pattern, x)])
  if (length(marked) > 0) {
    problems <- c(
      problems,
      sprintf(
        "%s: footnote markers in station name(s): %s",
        name,
        paste(utils::head(marked, 5), collapse = ", ")
      )
    )
  }

  present <- intersect(.sponsor_names, x)
  if (length(present) > 0) {
    problems <- c(
      problems,
      sprintf(
        "%s: sponsor suffix(es) present: %s",
        name,
        paste(present, collapse = ", ")
      )
    )
  }

  missing_plain <- setdiff(.sponsor_plain, x)
  if (length(missing_plain) > 0) {
    problems <- c(
      problems,
      sprintf(
        "%s: plain station name(s) absent: %s",
        name,
        paste(missing_plain, collapse = ", ")
      )
    )
  }

  # "Japao-Liberdade" (honorific rename, 2018) is canonical; a standalone
  # "Liberdade" would split the station's series across eras.
  if ("Liberdade" %in% x) {
    problems <- c(problems, sprintf("%s: non-canonical name 'Liberdade'", name))
  }
  if (!"Japão-Liberdade" %in% x) {
    problems <- c(
      problems,
      sprintf("%s: canonical name 'Japão-Liberdade' absent", name)
    )
  }

  problems
}

# --- Freshness ---------------------------------------------------------------

# Series that ended for good, so their last date is not a sign of trouble.
# METRO's dated monthly infrastructure files stop at December 2020.
.ended_lines <- list(
  line_infrastructure_monthly = c(1L, 2L, 3L, 15L)
)

#' Flag lines whose coverage has fallen far behind the present.
#'
#' Catches a source that silently stopped arriving -- the failure mode where
#' every structural check still passes because the stale data is perfectly
#' well-formed. Checked per line because the sources fail separately: METRO
#' keeps a table current while Lines 4/5 stand still. Lenient by default: METRO
#' publishes irregularly, with observed gaps of up to two months, so this is
#' meant to catch "months behind", not "this month is late".
check_freshness <- function(
  df,
  name,
  max_months_behind = 4,
  today = Sys.Date()
) {
  latest <- line_coverage(df)
  latest <- latest[!names(latest) %in% .ended_lines[[name]]]
  outdated <- latest[as.numeric(today - latest) / 30.44 > max_months_behind]
  if (length(outdated) == 0) {
    return(character(0))
  }
  sprintf(
    "%s: outdated: %s",
    name,
    paste(
      sprintf("Line %s (ends %s)", names(outdated), format(outdated)),
      collapse = ", "
    )
  )
}

#' Latest observed date per line.
#'
#' Lines legitimately end on different dates: Lines 4/5 come from the Dataverse
#' source, which lags the METRO portal, and drop_trailing_na() trims each line
#' to its own last published point. So "is a line missing from the latest
#' month?" is not a structural question -- it can only be answered against a
#' baseline, which is why the regression check on this lives in
#' data-raw/R/publish/validate_refresh.R rather than here.
line_coverage <- function(df) {
  needed <- c("date", "line_number")
  if (!all(needed %in% names(df)) || nrow(df) == 0) {
    return(stats::setNames(as.Date(character(0)), character(0)))
  }
  cov <- tapply(df$date, df$line_number, max, na.rm = TRUE)
  stats::setNames(as.Date(cov, origin = "1970-01-01"), names(cov))
}

# --- Dataset-level composites ------------------------------------------------

# July 2017 entrance data was never published for the METRO-operated lines.
# Line 4 is present because it comes from the separate Dataverse source. Keep
# this exception source-aware: a generic monthly-grid check would either flag
# valid data or silently normalize the gap away.
check_entrance_july_2017_gap <- function(df, name = "line_entries_monthly") {
  if (!all(c("date", "line_number") %in% names(df))) {
    return(character(0))
  }

  july <- df[format(df$date, "%Y-%m") == "2017-07", , drop = FALSE]
  actual <- sort(unique(as.integer(july$line_number)))

  if (identical(actual, 4L)) {
    return(character(0))
  }

  sprintf(
    "%s: July 2017 should contain only Line 4; found line(s): %s",
    name,
    if (length(actual) == 0) "none" else paste(actual, collapse = ", ")
  )
}

check_line_entries_monthly <- function(df, name = "line_entries_monthly") {
  c(
    check_columns(
      df,
      c(
        "date",
        "year",
        "line_number",
        "line_name",
        "line_name_pt",
        "metric",
        "metric_name",
        "metric_name_pt",
        "value"
      ),
      name
    ),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        line_number = is.integer,
        value = is.double,
        metric = is.character
      ),
      name
    ),
    # metric labels come from a lookup keyed on Portuguese text; an unmatched
    # key leaves them NA rather than erroring, so assert them directly.
    check_no_na(
      df,
      c("date", "line_number", "metric", "metric_name", "metric_name_pt"),
      name
    ),
    check_absent_values(df, "line_number", 99L, name),
    check_values(df, "metric", c("total", "mdu", "msa", "mdo", "max"), name),
    check_entrance_july_2017_gap(df, name),
    check_non_negative(df, "value", name),
    check_no_duplicates(df, c("date", "line_number", "metric"), name),
    check_rows(df, 1L, name)
  )
}

check_line_transported_monthly <- function(
  df,
  name = "line_transported_monthly"
) {
  c(
    check_columns(
      df,
      c(
        "date",
        "year",
        "line_number",
        "line_name",
        "line_name_pt",
        "metric",
        "metric_name",
        "metric_name_pt",
        "value"
      ),
      name
    ),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        line_number = is.integer,
        value = is.double,
        metric = is.character
      ),
      name
    ),
    check_no_na(
      df,
      c("date", "line_number", "metric", "metric_name", "metric_name_pt"),
      name
    ),
    check_absent_values(df, "line_number", 99L, name),
    check_values(df, "metric", c("total", "mdu", "msa", "mdo", "max"), name),
    check_non_negative(df, "value", name),
    check_no_duplicates(df, c("date", "line_number", "metric"), name),
    check_rows(df, 1L, name)
  )
}

check_station_transported_monthly <- function(
  df,
  name = "station_transported_monthly"
) {
  problems <- c(
    check_columns(
      df,
      c(
        "date",
        "year",
        "station_id",
        "station_name",
        "value",
        "line_number",
        "line_name_pt",
        "line_name",
        "metric",
        "metric_name",
        "metric_name_pt"
      ),
      name
    ),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        line_number = is.integer,
        station_id = is.character,
        value = is.double,
        metric = is.character
      ),
      name
    ),
    check_no_na(df, c("date", "station_id"), name),
    check_no_na(df, c("metric", "metric_name", "metric_name_pt"), name),
    check_values(df, "metric", "mdu", name),
    check_non_negative(df, "value", name),
    check_no_duplicates(
      df,
      c("date", "line_number", "station_id", "metric"),
      name
    ),
    check_rows(df, 1L, name),
    check_station_names(df$station_name, name)
  )

  problems
}

check_station_entries_daily <- function(df, name = "station_entries_daily") {
  problems <- c(
    check_columns(
      df,
      c(
        "date",
        "year",
        "line_number",
        "station_id",
        "line_name_pt",
        "line_name",
        "station_code",
        "station_name",
        "value"
      ),
      name
    ),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        line_number = is.integer,
        station_id = is.character,
        station_code = is.character,
        station_name = is.character,
        value = is.double
      ),
      name
    ),
    check_no_na(df, c("date", "station_id", "station_name", "value"), name),
    check_non_negative(df, "value", name),
    check_no_duplicates(df, c("date", "line_number", "station_id"), name),
    check_rows(df, 100000L, name),
    check_station_names(df$station_name, name)
  )

  # Lines 4/5 come from the Dataverse source, which carries no station codes.
  if (all(c("station_code", "line_number") %in% names(df))) {
    coded <- df[!df$line_number %in% c(4L, 5L), ]
    problems <- c(problems, check_no_na(coded, "station_code", name))
  }

  problems
}

# Bounds wide enough for any real timetable, narrow enough to catch a unit
# change: the source states the unit only in a block title.
.service_ranges <- list(headway = c(60, 600), speed = c(15, 80))

check_service_ranges <- function(df, name) {
  if (!all(c("metric", "value") %in% names(df))) {
    return(character(0))
  }
  problems <- character(0)
  for (metric in names(.service_ranges)) {
    range <- .service_ranges[[metric]]
    x <- df$value[df$metric %in% metric]
    n <- sum(x < range[1] | x > range[2], na.rm = TRUE)
    if (n > 0) {
      problems <- c(
        problems,
        sprintf(
          "%s: %d %s value(s) outside the plausible range %g-%g",
          name,
          n,
          metric,
          range[1],
          range[2]
        )
      )
    }
  }
  problems
}

# A published month carries every line and both metrics. Months METRO has not
# published yet are all blank and pass.
check_service_complete <- function(df, name) {
  if (!all(c("date", "line_number", "metric", "value") %in% names(df))) {
    return(character(0))
  }
  published <- df[!is.na(df$value), ]
  expected <- length(.service_lines_expected) *
    length(.service_metrics_expected)
  counts <- tapply(
    paste(published$line_number, published$metric),
    published$date,
    \(x) length(unique(x))
  )
  short <- names(counts)[counts < expected]
  if (length(short) == 0) {
    return(character(0))
  }
  sprintf(
    "%s: %d published month(s) incomplete (missing a line or metric), e.g. %s",
    name,
    length(short),
    short[1]
  )
}

.service_lines_expected <- c(1L, 2L, 3L, 15L)
.service_metrics_expected <- c("headway", "speed")

check_line_service_monthly <- function(df, name = "line_service_monthly") {
  c(
    check_columns(
      df,
      c(
        "date",
        "year",
        "line_number",
        "line_name",
        "line_name_pt",
        "metric",
        "metric_name",
        "metric_name_pt",
        "value"
      ),
      name
    ),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        line_number = is.integer,
        value = is.double,
        metric = is.character
      ),
      name
    ),
    check_no_na(
      df,
      c("date", "line_number", "metric", "metric_name", "metric_name_pt"),
      name
    ),
    # METRO publishes service for the lines it operates; Lines 4/5 are absent.
    check_values(df, "line_number", .service_lines_expected, name),
    check_values(df, "metric", .service_metrics_expected, name),
    check_service_complete(df, name),
    check_service_ranges(df, name),
    check_no_duplicates(df, c("date", "line_number", "metric"), name),
    check_rows(df, 1L, name)
  )
}

check_line_infrastructure_monthly <- function(
  df,
  name = "line_infrastructure_monthly"
) {
  required <- c(
    "date",
    "year",
    "line_number",
    "line_name",
    "line_name_pt",
    "metric",
    "metric_name",
    "metric_name_pt",
    "value"
  )
  problems <- c(
    check_columns(df, required, name),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        line_number = is.integer,
        metric = is.character,
        value = is.double
      ),
      name
    ),
    check_no_na(
      df,
      c(
        "date",
        "year",
        "line_number",
        "line_name",
        "line_name_pt",
        "metric",
        "metric_name",
        "metric_name_pt"
      ),
      name
    ),
    check_values(df, "line_number", c(1L, 2L, 3L, 15L), name),
    check_values(df, "metric", c("stations", "extension_km"), name),
    check_non_negative(df, "value", name),
    check_no_duplicates(df, c("date", "line_number", "metric"), name),
    check_rows(df, 1L, name)
  )

  if (all(c("date", "year") %in% names(df)) && inherits(df$date, "Date")) {
    if (any(format(df$date, "%d") != "01", na.rm = TRUE)) {
      problems <- c(
        problems,
        sprintf("%s: dates must index calendar months", name)
      )
    }
    if (any(df$year != as.integer(format(df$date, "%Y")), na.rm = TRUE)) {
      problems <- c(problems, sprintf("%s: year does not match date", name))
    }
  }
  if (all(c("metric", "value") %in% names(df))) {
    stations <- df$value[df$metric == "stations"]
    if (any(stations != floor(stations), na.rm = TRUE)) {
      problems <- c(problems, sprintf("%s: station count must be whole", name))
    }
  }
  if (all(c("date", "line_number", "metric") %in% names(df))) {
    observed <- split(df, df$date)
    expected <- expand.grid(
      line_number = c(1L, 2L, 3L, 15L),
      metric = c("stations", "extension_km"),
      stringsAsFactors = FALSE
    )
    complete <- vapply(
      observed,
      function(month) {
        nrow(month) == 8L &&
          all(
            paste(expected$line_number, expected$metric) %in%
              paste(month$line_number, month$metric)
          )
      },
      logical(1)
    )
    if (any(!complete)) {
      problems <- c(
        problems,
        sprintf("%s: incomplete line/metric roster", name)
      )
    }
  }
  return(problems)
}

check_line_5_operator <- function(df, name) {
  needed <- c("type", "line_number", "company_name")
  if (!all(needed %in% names(df))) {
    return(character(0))
  }

  line_5 <- df$type %in% "metro" & df$line_number %in% 5L
  wrong <- line_5 &
    (is.na(df$company_name) | df$company_name != "ViaMobilidade")
  n <- sum(wrong)
  if (n == 0) {
    return(character(0))
  }
  sprintf("%s: %d Line 5 row(s) have the wrong operator", name, n)
}

check_rail_lines <- function(df, name = "rail_lines") {
  check_line_5_operator(df, name)
}

check_rail_stations <- function(df, name = "rail_stations") {
  check_line_5_operator(df, name)
}

check_calendar_spo <- function(df, name = "calendar_spo") {
  req <- c(
    "date",
    "year",
    "weekday",
    "is_weekend",
    "is_holiday",
    "is_business_day",
    "holiday_name",
    "holiday_scope",
    "is_optional_holiday",
    "is_long_weekend"
  )
  problems <- c(
    check_columns(df, req, name),
    check_types(
      df,
      list(
        date = function(x) inherits(x, "Date"),
        year = is.integer,
        weekday = is.integer,
        is_weekend = is.logical,
        is_holiday = is.logical,
        is_business_day = is.logical,
        holiday_name = is.character,
        holiday_scope = is.character,
        is_optional_holiday = is.logical,
        is_long_weekend = is.logical
      ),
      name
    ),
    check_no_na(
      df,
      c(
        "date",
        "year",
        "weekday",
        "is_weekend",
        "is_holiday",
        "is_business_day",
        "is_optional_holiday",
        "is_long_weekend"
      ),
      name
    ),
    check_no_duplicates(df, "date", name),
    check_rows(df, 1L, name)
  )

  if (!all(req %in% names(df))) {
    return(problems)
  }

  scoped <- df[!is.na(df$holiday_scope), , drop = FALSE]
  problems <- c(
    problems,
    check_values(
      scoped,
      "holiday_scope",
      c("national", "state", "municipal"),
      name
    )
  )

  if (any(df$is_holiday & df$is_optional_holiday, na.rm = TRUE)) {
    problems <- c(
      problems,
      sprintf("%s: optional days must not be flagged as is_holiday", name)
    )
  }

  if (any(df$is_holiday != !is.na(df$holiday_scope), na.rm = TRUE)) {
    problems <- c(
      problems,
      sprintf("%s: holiday_scope must be present iff is_holiday is TRUE", name)
    )
  }

  expected_bday <- !df$is_weekend & !df$is_holiday & !df$is_optional_holiday
  if (!identical(df$is_business_day, expected_bday)) {
    problems <- c(
      problems,
      sprintf(
        "%s: is_business_day must equal !is_weekend & !is_holiday & !is_optional_holiday",
        name
      )
    )
  }

  carnaval <- grepl("^Carnaval ", df$holiday_name)
  if (
    any(
      !df$is_optional_holiday[carnaval] |
        df$is_holiday[carnaval] |
        df$is_business_day[carnaval] |
        !is.na(df$holiday_scope[carnaval]),
      na.rm = TRUE
    )
  ) {
    problems <- c(
      problems,
      sprintf(
        "%s: Carnaval rows must be optional non-holiday non-business days with NA scope",
        name
      )
    )
  }

  corpus <- df$holiday_name %in% "Corpus Christi"
  if (
    any(
      !df$is_holiday[corpus] |
        df$is_optional_holiday[corpus] |
        is.na(df$holiday_scope[corpus]) |
        df$holiday_scope[corpus] != "municipal" |
        df$is_business_day[corpus],
      na.rm = TRUE
    )
  ) {
    problems <- c(
      problems,
      sprintf(
        "%s: Corpus Christi must be a non-optional municipal holiday",
        name
      )
    )
  }

  consciencia <- df$holiday_name %in% "Dia da Consciência Negra"
  expected_scope <- ifelse(df$year[consciencia] >= 2024L, "national", "municipal")
  if (
    any(
      !df$is_holiday[consciencia] |
        df$is_optional_holiday[consciencia] |
        is.na(df$holiday_scope[consciencia]) |
        df$holiday_scope[consciencia] != expected_scope,
      na.rm = TRUE
    )
  ) {
    problems <- c(
      problems,
      sprintf(
        "%s: Dia da Consciência Negra must be municipal before 2024 and national from 2024",
        name
      )
    )
  }

  problems
}

#' Run every dataset check over a named list of built datasets.
#' Returns a named list of character vectors (empty ones included).
check_all_datasets <- function(datasets) {
  checkers <- list(
    line_entries_monthly = check_line_entries_monthly,
    line_transported_monthly = check_line_transported_monthly,
    station_transported_monthly = check_station_transported_monthly,
    station_entries_daily = check_station_entries_daily,
    line_service_monthly = check_line_service_monthly,
    line_infrastructure_monthly = check_line_infrastructure_monthly,
    rail_lines = check_rail_lines,
    rail_stations = check_rail_stations,
    calendar_spo = check_calendar_spo
  )

  out <- list()
  for (nm in names(checkers)) {
    if (!is.null(datasets[[nm]])) {
      out[[nm]] <- checkers[[nm]](datasets[[nm]])
    }
  }

  # Cross-dataset reconciliation: station sums against line totals.
  if (
    !is.null(datasets$station_transported_monthly) &&
      !is.null(datasets$line_transported_monthly)
  ) {
    out$station_transported_monthly <- c(
      out$station_transported_monthly,
      check_station_transported_agreement(
        datasets$station_transported_monthly,
        datasets$line_transported_monthly
      )
    )
  }
  if (
    !is.null(datasets$station_entries_daily) &&
      !is.null(datasets$line_entries_monthly)
  ) {
    out$station_entries_daily <- c(
      out$station_entries_daily,
      check_daily_entries_agreement(
        datasets$station_entries_daily,
        datasets$line_entries_monthly
      )
    )
  }
  if (
    !is.null(datasets$line_entries_monthly) &&
      !is.null(datasets$line_transported_monthly)
  ) {
    out$line_transported_monthly <- c(
      out$line_transported_monthly,
      check_transported_gte_entries(
        datasets$line_entries_monthly,
        datasets$line_transported_monthly
      )
    )
  }

  out
}

# --- Reconciliation ----------------------------------------------------------

# Station sums should match line transported mdu within 2% in each month.
# Exclude Line 15 rounding and the known source defects: Line 1 Feb–Jun
# 2016 (~14% short), Line 5 November 2017 and Line 2 May 2022 (~5% high). Line
# 5 September 2018 runs 3% high because three stations opened on the 28th and
# average only their own business day.
check_station_transported_agreement <- function(
  station_df,
  line_df,
  name = "station_transported_monthly",
  tol = 0.02
) {
  needed_station <- c("date", "line_number", "metric", "value")
  needed_line <- c("date", "line_number", "metric", "value")
  if (
    !all(needed_station %in% names(station_df)) ||
      !all(needed_line %in% names(line_df))
  ) {
    return(character(0))
  }

  station_mdu <- station_df[station_df$metric == "mdu", , drop = FALSE]
  line_mdu <- line_df[line_df$metric == "mdu", , drop = FALSE]
  if (nrow(station_mdu) == 0 || nrow(line_mdu) == 0) {
    return(character(0))
  }

  station_sum <- stats::aggregate(
    station_mdu$value,
    by = list(
      date = station_mdu$date,
      line_number = station_mdu$line_number
    ),
    FUN = sum,
    na.rm = TRUE
  )
  names(station_sum)[3] <- "station_value"

  merged <- merge(
    station_sum,
    line_mdu[, c("date", "line_number", "value")],
    by = c("date", "line_number"),
    all = FALSE
  )
  names(merged)[names(merged) == "value"] <- "line_value"
  if (nrow(merged) == 0) {
    return(character(0))
  }

  # Exempt only the known source months, leaving neighboring months checked.
  excluded <- merged$line_number == 15L |
    (merged$line_number == 1L &
      merged$date >= as.Date("2016-02-01") &
      merged$date <= as.Date("2016-06-01")) |
    (merged$line_number == 5L &
      merged$date %in% as.Date(c("2017-11-01", "2018-09-01"))) |
    (merged$line_number == 2L & merged$date == as.Date("2022-05-01"))
  merged <- merged[!excluded, , drop = FALSE]
  if (nrow(merged) == 0) {
    return(character(0))
  }

  merged <- merged[
    !is.na(merged$station_value) & !is.na(merged$line_value),
    ,
    drop = FALSE
  ]
  merged <- merged[merged$line_value > 0, , drop = FALSE]
  if (nrow(merged) == 0) {
    return(character(0))
  }

  rel <- abs(merged$station_value / merged$line_value - 1)
  bad <- rel > tol
  if (!any(bad)) {
    return(character(0))
  }

  worst <- merged[which.max(rel), , drop = FALSE]
  return(sprintf(
    "%s: %d line-month(s) differ by more than %.0f%% from line transported mdu (worst: line %s at %s, %.1f%%)",
    name,
    sum(bad),
    tol * 100,
    worst$line_number,
    format(worst$date),
    max(rel) * 100
  ))
}

# Station daily summed by line-month should equal line entries total. METRO
# station values are rounded to the thousand, so allow 1%. Line 5 in August 2018
# is exempt: the daily table starts on the 4th, and the monthly total adds
# METRO's count for the first three days.
check_daily_entries_agreement <- function(
  daily_df,
  entries_df,
  name = "station_entries_daily",
  tol = 0.01
) {
  if (
    !all(c("date", "line_number", "value") %in% names(daily_df)) ||
      !all(c("date", "line_number", "metric", "value") %in% names(entries_df))
  ) {
    return(character(0))
  }

  daily_df$month <- as.Date(format(daily_df$date, "%Y-%m-01"))
  daily_sum <- stats::aggregate(
    daily_df$value,
    by = list(date = daily_df$month, line_number = daily_df$line_number),
    FUN = sum,
    na.rm = TRUE
  )
  names(daily_sum)[3] <- "daily_value"

  entries_total <- entries_df[entries_df$metric == "total", , drop = FALSE]
  if (nrow(entries_total) == 0) {
    return(character(0))
  }

  merged <- merge(
    daily_sum,
    entries_total[, c("date", "line_number", "value")],
    by = c("date", "line_number"),
    all = FALSE
  )
  names(merged)[names(merged) == "value"] <- "line_value"
  if (nrow(merged) == 0) {
    return(character(0))
  }

  handover <- merged$line_number == 5L & merged$date == as.Date("2018-08-01")
  merged <- merged[
    !handover & !is.na(merged$daily_value) & !is.na(merged$line_value),
    ,
    drop = FALSE
  ]
  merged <- merged[merged$line_value > 0, , drop = FALSE]
  if (nrow(merged) == 0) {
    return(character(0))
  }

  rel <- abs(merged$daily_value - merged$line_value) / merged$line_value
  bad <- rel > tol
  if (!any(bad)) {
    return(character(0))
  }

  worst <- merged[which.max(rel), , drop = FALSE]
  sprintf(
    "%s: %d line-month(s) differ by more than %.0f%% from line entries total (worst: line %s at %s, %.1f%%)",
    name,
    sum(bad),
    tol * 100,
    worst$line_number,
    format(worst$date),
    max(rel, na.rm = TRUE) * 100
  )
}

# Transported adds transfers to turnstile entries, so it can only run above
# entries. August 2018 Line 5 is excluded: the pipeline adds up both sources, but
# the bundled snapshot keeps METRO's partial transported row until the next
# refreeze.
check_transported_gte_entries <- function(
  entries_df,
  transported_df,
  name = "line_transported_monthly"
) {
  keys <- c("date", "line_number", "metric")
  if (
    !all(keys %in% names(entries_df)) ||
      !all(keys %in% names(transported_df))
  ) {
    return(character(0))
  }

  paired <- merge(
    entries_df[c(keys, "value")],
    transported_df[c(keys, "value")],
    by = keys,
    suffixes = c("_entries", "_transported")
  )
  if (nrow(paired) == 0) {
    return(character(0))
  }

  partial <- paired$line_number == 5L & paired$date == as.Date("2018-08-01")
  paired <- paired[paired$metric == "total" & !partial, , drop = FALSE]
  if (nrow(paired) == 0) {
    return(character(0))
  }

  paired <- paired[
    !is.na(paired$value_entries) & !is.na(paired$value_transported),
    ,
    drop = FALSE
  ]
  bad <- paired$value_transported < paired$value_entries
  if (!any(bad)) {
    return(character(0))
  }

  worst <- paired[
    which.min(
      paired$value_transported - paired$value_entries
    ),
    ,
    drop = FALSE
  ]
  sprintf(
    "%s: %d month(s) with transported below entries (worst: line %s at %s)",
    name,
    sum(bad),
    worst$line_number,
    format(worst$date)
  )
}
