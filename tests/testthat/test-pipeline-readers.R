test_that("monthly passenger readers preserve the published system total", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "build", "dims.R"), env))
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "import", "import_historic.R"), env)
  )

  path <- withr::local_tempfile(fileext = ".csv")
  writeLines(
    c(
      "DEMANDA;Linha 1 - Azul;Rede",
      "Total;100;100",
      "Media dos Dias Uteis;10;10",
      "Media dos Sabados;8;8",
      "Media dos Domingos;6;6",
      "Maxima Diaria;12;12"
    ),
    path
  )

  result <- env$clean_psg_month(env$read_psg_month(path))

  expect_setequal(result$line_number, c(1L, 99L))
})

# An annual line file with one block, in the layout METRO publishes. `months`
# replaces January to March of Line 15; the other months are regular.
read_annual_line_file <- function(months, footnote) {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "build", "dims.R"), env))
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))

  line_3 <- paste0(env$dim_month$month_abb, "*;20.390;790;418;266;1.234;")
  line_15 <- paste0(env$dim_month$month_abb, "*;405;16;7;4;23")
  line_15[seq_along(months)] <- months
  text <- c(
    "LINHA 3-VERMELHA;;;;;;;LINHA 15-PRATA;;;;;",
    "M\u00eas;Total;MDU;MSA;MDO;MAX;;M\u00eas;Total;MDU;MSA;MDO;MAX",
    paste(line_3, line_15, sep = ";"),
    "* Demanda reduzida devido \u00e0 pandemia;;;;;;;;;;;;",
    paste0(footnote, ";;;;;;;;;;;;")
  )
  path <- withr::local_tempfile(fileext = ".csv")
  writeLines(iconv(text, "UTF-8", "latin1"), path, useBytes = TRUE)

  return(env$clean_psg_line(env$read_psg_line(path), year = 2020))
}

not_operated <- "** N\u00e3o houve opera\u00e7\u00e3o devido \u00e0 inspe\u00e7\u00e3o da frota"

test_that("months METRO marks as not operated have a zero total", {
  result <- read_annual_line_file(
    c("Jan**;-;-;-;-;-", "Fev**;-;-;-;-;-", "Mar**; - ;-;-;-;-"),
    not_operated
  )
  closed <- result[
    result$line_number == 15 & result$date <= as.Date("2020-03-01"),
  ]

  expect_equal(closed$value[closed$metric_abb == "total"], c(0, 0, 0))
  expect_all_true(is.na(closed$value[closed$metric_abb != "total"]))
  expect_equal(sum(is.na(result$value)), 12)
  expect_equal(sum(result$value == 0, na.rm = TRUE), 3)
})

test_that("a dash the source does not explain stays missing", {
  unmarked <- read_annual_line_file(
    c("Jan;-;-;-;-;-", "Fev*;-;-;-;-;-", "Mar**;-;-;-;-;-"),
    not_operated
  )
  total <- unmarked$value[
    unmarked$line_number == 15 & unmarked$metric_abb == "total"
  ]
  expect_equal(total[1:4], c(NA, NA, 0, 405))

  # From 2025 on, METRO uses the same mark for a definition.
  other_note <- read_annual_line_file(
    "Jan**;-;-;-;-;-",
    "** Corresponde \u00e0 soma das entradas"
  )
  expect_equal(sum(other_note$value == 0, na.rm = TRUE), 0)
})

test_that("a published count is kept in a month marked as not operated", {
  result <- read_annual_line_file("Jan**;12;-;-;-;-", not_operated)
  january <- result[
    result$line_number == 15 & result$date == as.Date("2020-01-01"),
  ]
  expect_equal(january$value[january$metric_abb == "total"], 12)
})

test_that("the mark works on any line and month of its own block only", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "build", "dims.R"), env))
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))

  # Both blocks mark January and February of their left-hand line, but only the
  # first one says that the line did not operate.
  months <- paste0(env$dim_month$month_abb, ";405;16;7;4;23")
  marked <- c("Jan**;-;-;-;-;-", "Fev**;-;-;-;-;-", months[-(1:2)])
  header <- "M\u00eas;Total;MDU;MSA;MDO;MAX;;M\u00eas;Total;MDU;MSA;MDO;MAX"
  text <- c(
    "LINHA 1-AZUL;;;;;;;LINHA 2-VERDE;;;;;",
    header,
    paste(marked, months, sep = ";;"),
    paste0(not_operated, ";;;;;;;;;;;;"),
    "LINHA 3-VERMELHA;;;;;;;LINHA 15-PRATA;;;;;",
    header,
    paste(marked, months, sep = ";;"),
    "** Corresponde \u00e0 soma das entradas;;;;;;;;;;;;"
  )
  path <- withr::local_tempfile(fileext = ".csv")
  writeLines(iconv(text, "UTF-8", "latin1"), path, useBytes = TRUE)

  result <- env$clean_psg_line(env$read_psg_line(path), year = 2020)
  zeros <- result[which(result$value == 0), ]

  expect_equal(nrow(result), 4 * 12 * 5)
  expect_false(anyNA(result$date))
  expect_equal(zeros$line_number, c(1, 1))
  expect_equal(zeros$metric_abb, c("total", "total"))
  expect_equal(zeros$date, as.Date(c("2020-01-01", "2020-02-01")))
})

test_that("the closure note is read by its text, quoted or not", {
  closed <- "Jan**;-;-;-;-;-"
  quoted <- read_annual_line_file(closed, paste0('"', not_operated, '"'))
  expect_equal(sum(quoted$value == 0, na.rm = TRUE), 1)

  # A note about some days does not say that the whole month was closed.
  sundays <- read_annual_line_file(
    closed,
    "** N\u00e3o houve opera\u00e7\u00e3o aos domingos devido a testes"
  )
  expect_equal(sum(sundays$value == 0, na.rm = TRUE), 0)
})

test_that("a marked month with published averages keeps its missing total", {
  result <- read_annual_line_file("Jan**;-;16;7;-;23", not_operated)
  expect_equal(sum(result$value == 0, na.rm = TRUE), 0)
})

test_that("unrecognized line labels fail visibly", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))

  condition <- tryCatch(
    env$label_line_number(c("Linha 1 - Azul", "unknown")),
    error = identity
  )

  expect_s3_class(condition, "error")
  expect_match(
    conditionMessage(condition),
    'Unrecognized line label: "unknown".',
    fixed = TRUE
  )
})

test_that("station dimensions report invalid ids without crashing", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "build", "station_identity.R"), env)
  )
  stations <- data.frame(
    station_member_id = c(NA_character_, "duplicate", "duplicate"),
    station_id = c("valid", "bad id", "other"),
    station_name = c("A", "B", "C"),
    station_code = NA_character_,
    complex_source = NA_character_,
    notes = NA_character_
  )
  aliases <- data.frame(
    station_name_raw = "A",
    station_member_id = "missing-member",
    source = "test",
    notes = NA_character_
  )

  condition <- tryCatch(
    env$validate_station_dimensions(stations, aliases),
    error = identity
  )

  expect_s3_class(condition, "error")
  message <- conditionMessage(condition)
  expect_match(message, "missing station_member_id", fixed = TRUE)
  expect_match(message, "duplicate station_member_id", fixed = TRUE)
  expect_match(message, "unknown station_member_id", fixed = TRUE)
  expect_match(message, "invalid station_member_id", fixed = TRUE)
  expect_match(message, "invalid station_id", fixed = TRUE)
})

test_that("station resolution rejects recycled source vectors", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "build", "station_identity.R"), env)
  )
  stations <- data.frame(
    station_member_id = "a",
    station_id = "a",
    station_name = "A",
    station_code = NA_character_,
    complex_source = NA_character_,
    notes = NA_character_
  )
  aliases <- data.frame(
    station_name_raw = "A",
    station_member_id = "a",
    source = "test",
    notes = NA_character_
  )
  dat <- data.frame(station_name = rep("A", 3))

  condition <- tryCatch(
    env$resolve_stations(dat, c("test", "test"), stations, aliases),
    error = identity
  )

  expect_s3_class(condition, "error")
  expect_match(
    conditionMessage(condition),
    "`source` must have length 1 or match the 3 data rows.",
    fixed = TRUE
  )
})

test_that("legacy station names resolve through the committed crosswalk", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "publish", "validate_refresh.R"), env)
  )
  stations <- data.frame(
    station_member_id = c("consolacao", "paulista"),
    station_id = rep("consolacao-paulista", 2),
    station_name = c("Consolação", "Paulista")
  )
  aliases <- data.frame(
    station_name_raw = c("Consolação", "Paulista"),
    station_member_id = c("consolacao", "paulista"),
    source = c("metro_current_daily", "dataverse_daily")
  )
  baseline <- data.frame(station_name = c("Consolação", "Paulista"))

  resolved <- env$add_baseline_station_ids(baseline, stations, aliases)

  expect_identical(
    resolved$station_id,
    c("consolacao-paulista", "consolacao-paulista")
  )
})

test_that("the baseline adapter renames 1.x datasets before comparing", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "publish", "validate_refresh.R"), env)
  )

  baseline <- list(
    passengers_entrance = data.frame(
      date = rep(as.Date("2026-07-01"), 2),
      line_number = c(1, 99),
      metric_abb = "total",
      metric = "Total",
      metric_pt = "Total",
      passengers = c(10, 10)
    ),
    passengers_transported = data.frame(
      date = as.Date("2026-07-01"),
      line_number = 1,
      metric_abb = "total",
      metric = "Total",
      metric_pt = "Total",
      value = 26.5
    ),
    station_averages = data.frame(
      date = as.Date("2026-07-01"),
      avg_passenger = 5
    ),
    lines = data.frame(line_number = 1),
    stations = data.frame(station_name = "Sé")
  )

  out <- env$normalize_baseline_schema(baseline)

  # Renamed, so anything keyed on the 2.0 names can find it.
  expect_true(all(
    c(
      "line_entries_monthly",
      "station_transported_monthly",
      "rail_lines",
      "rail_stations"
    ) %in%
      names(out)
  ))
  expect_false(any(c("passengers_entrance", "lines") %in% names(out)))

  # Columns translated, and the SISTEMA row dropped so the intended removal
  # does not read as shrinkage.
  expect_identical(out$line_entries_monthly$metric, "total")
  expect_identical(out$line_entries_monthly$value, 10)
  expect_false(99 %in% out$line_entries_monthly$line_number)
  expect_identical(out$station_transported_monthly$value, 5)

  # 1.x published transported counts in thousands; 2.0 counts passengers.
  expect_identical(out$line_transported_monthly$value, 26500)
})

test_that("a demand dataset missing from the baseline fails validation", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("dplyr")

  env <- new.env(parent = globalenv())
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "publish", "validate_refresh.R"), env)
  )

  new <- list(line_entries_monthly = metrosp::line_entries_monthly)
  # A baseline that loaded fine but shares no demand dataset with the build.
  result <- env$validate_refresh(new, baseline = list(metro_colors = "x"))

  expect_false(result$ok)
  expect_true(any(grepl("absent from the baseline", result$failures)))
})

test_that("clean_transported_4_5 sums every boarding type on both lines", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("bizdays")
  bizdays::load_builtin_calendars()

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "build", "dims.R"), env))
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "import", "import_dataverse.R"), env)
  )

  # A full month, so the monthly builder keeps it.
  days <- seq(as.Date("2025-06-01"), as.Date("2025-06-30"), by = "day")
  raw <- data.frame(
    business_unit = rep(
      c("ViaQuatro", "ViaQuatro", "ViaMobilidade - Linha 5"),
      each = length(days)
    ),
    tipo_embarque = rep(
      c("Bloqueio", "Integracao", "Bloqueio"),
      each = length(days)
    ),
    embarques = rep(c(100, 50, 999), each = length(days)),
    station_name = rep(c("Luz", "Luz", "Chácara Klabin"), each = length(days)),
    data = rep(days, times = 3)
  )

  monthly <- env$clean_transported_4_5(raw)
  value <- function(line, metric) {
    monthly$value[monthly$line_number == line & monthly$metric_abb == metric]
  }

  expect_setequal(
    unique(monthly$metric_abb),
    c("total", "mdu", "msa", "mdo", "max")
  )
  # Line 4 splits transfers from turnstile entries. Line 5 labels every
  # boarding Bloqueio, transfers included, so its one count is the measure.
  expect_equal(value(4L, "mdu"), 150)
  expect_equal(value(4L, "total"), 150 * 30)
  expect_equal(value(5L, "mdu"), 999)
  expect_equal(value(5L, "total"), 999 * 30)
})

local_dataverse_env <- function() {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("bizdays")
  bizdays::load_builtin_calendars()

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "build", "dims.R"), env))
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "import", "import_dataverse.R"), env)
  )
  env
}

# Line 4 covers May to July 2025 in full. Line 5 covers May in full, misses one
# day in June and stops halfway through July, like a month the feed has not
# finished.
raw_with_gaps <- function() {
  days <- seq(as.Date("2025-05-01"), as.Date("2025-07-31"), by = "day")
  line_4 <- data.frame(
    business_unit = "ViaQuatro",
    tipo_embarque = "Bloqueio",
    embarques = 100,
    station_name = "Luz",
    data = days
  )
  line_5_days <- days[
    days != as.Date("2025-06-15") & days <= as.Date("2025-07-15")
  ]
  line_5 <- data.frame(
    business_unit = "ViaMobilidade - Linha 5",
    tipo_embarque = "Bloqueio",
    embarques = 200,
    station_name = "Chácara Klabin",
    data = line_5_days
  )
  rbind(line_4, line_5)
}

test_that("Lines 4/5 monthly entrance drops months with missing days", {
  env <- local_dataverse_env()

  monthly <- suppressMessages(env$clean_entrance_4_5(raw_with_gaps()))
  expect_setequal(
    paste(monthly$line_number, monthly$date),
    c("4 2025-05-01", "4 2025-06-01", "4 2025-07-01", "5 2025-05-01")
  )
})

test_that("dropping incomplete months reports which ones", {
  env <- local_dataverse_env()

  expect_message(
    env$clean_entrance_4_5(raw_with_gaps()),
    "2025-07"
  )
})

test_that("Lines 4/5 station averages drop months with missing days", {
  env <- local_dataverse_env()

  averages <- suppressMessages(env$clean_averages_4_5(raw_with_gaps()))

  expect_setequal(
    paste(averages$line_number, averages$date),
    c("4 2025-05-01", "4 2025-06-01", "4 2025-07-01", "5 2025-05-01")
  )
})

# Line 5 from the committed inputs ---------------------------------------------

local_assemble_env <- function() {
  build_dir <- test_path("..", "..", "data-raw", "R", "build")
  env <- local_dataverse_env()
  for (file in c("station_identity.R", "assemble.R")) {
    suppressWarnings(sys.source(file.path(build_dir, file), env))
  }
  env
}

read_processed <- function(file) {
  processed <- test_path("..", "..", "data-raw", "outputs", "processed")
  skip_if_not(dir.exists(processed), "processed pipeline inputs not available")
  skip_if_not_installed("readr")
  readr::read_csv(file.path(processed, file), show_col_types = FALSE)
}

build_line_5 <- function() {
  inputs <- test_path("..", "..", "data-raw", "inputs")
  env <- local_assemble_env()
  read <- read_processed
  station <- env$read_station_dimension(file.path(inputs, "dim_station.csv"))
  alias <- env$read_station_dimension(
    file.path(inputs, "dim_station_alias.csv")
  )
  historic <- read("metro_sp_passengers_historic.csv")
  daily <- read("metro_sp_station_daily_lines_4_5.csv")

  tables <- list(
    entries = env$assemble_entrance(
      historic,
      read("metro_sp_passengers_entrance_current.csv"),
      read("metro_sp_passengers_entrance_lines_4_5.csv"),
      daily
    ),
    transported = env$assemble_transported(
      historic,
      read("metro_sp_passengers_transported_current.csv"),
      read("metro_sp_passengers_transported_lines_4_5.csv"),
      daily
    ),
    stations = env$assemble_averages(
      read("metro_sp_station_averages_historic.csv"),
      read("metro_sp_station_averages_current.csv"),
      read("metro_sp_station_averages_lines_4_5.csv"),
      daily,
      station,
      alias
    )
  )
  lapply(tables, \(x) x[x$line_number == 5L, ])
}

test_that("Line 5 transported continues after the handover", {
  line_5 <- build_line_5()

  # May 2019 misses a Sunday in the feed, so no table has the month.
  for (name in c("transported", "stations")) {
    dates <- unique(line_5[[name]]$date)
    months <- seq(as.Date("2016-01-01"), max(dates), by = "month")
    expect_equal(months[!months %in% dates], as.Date("2019-05-01"))
  }

  # Entries already include the transfers, so both measures are the same.
  both <- merge(
    line_5$entries,
    line_5$transported,
    by = c("date", "metric")
  )
  expect_equal(nrow(both), nrow(line_5$entries))
  expect_equal(both$value.x, both$value.y)
})

test_that("Line 5 in August 2018 adds up METRO and the Dataverse", {
  line_5 <- build_line_5()
  handover <- as.Date("2018-08-01")

  for (name in c("entries", "transported")) {
    august <- line_5[[name]][line_5[[name]]$date == handover, ]
    value <- stats::setNames(august$value, august$metric)
    expect_equal(nrow(august), 5L)
    # METRO: 876 thousand over three business days. Dataverse: 7,219,670 from
    # August 4 to 31, with 20 business days.
    expect_equal(value[["total"]], 876000 + 7219670)
    expect_equal(value[["mdu"]], 306584.3, tolerance = 1e-6)
    expect_equal(value[["msa"]], 175560.5)
    expect_equal(value[["mdo"]], 85497, tolerance = 1e-5)
    expect_equal(value[["max"]], 321822)
  }

  stations <- line_5$stations[line_5$stations$date == handover, ]
  value <- stats::setNames(stations$value, stations$station_name)
  expect_length(value, 13L)
  expect_equal(value[["Santo Amaro"]], (3 * 86000 + 1810922) / 23)
  # METRO does not list it, so it averages the ten business days in the feed.
  expect_equal(value[["Moema"]], 2424.5)
})

test_that("August 2018 fails when a METRO value it needs is missing", {
  env <- local_assemble_env()
  historic <- read_processed("metro_sp_passengers_historic.csv")
  averages <- read_processed("metro_sp_station_averages_historic.csv")
  daily <- read_processed("metro_sp_station_daily_lines_4_5.csv")
  august <- as.Date("2018-08-01")

  for (metric in c("total", "max")) {
    broken <- historic
    row <- broken$line_number == 5L &
      broken$date == august &
      env$map_metric(broken$variable) == metric
    broken$value[which(row)] <- NA
    expect_error(
      env$line5_handover_month(broken, "transport", daily),
      "METRO",
      info = metric
    )
  }

  boa_vista <- averages$date == august &
    grepl("Alto da Boa Vista", averages$name_station)
  expect_equal(sum(boa_vista), 1L)
  expect_error(
    env$line5_handover_stations(averages[!boa_vista, ], daily),
    "Alto da Boa Vista"
  )
  averages$value[boa_vista] <- NA
  expect_error(
    env$line5_handover_stations(averages, daily),
    "Alto da Boa Vista"
  )
})

# Baseline retrieval -----------------------------------------------------------

local_publish_env <- function() {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  for (file in c("gh_release.R", "release_payload.R", "validate_refresh.R")) {
    suppressWarnings(
      sys.source(file.path(pipeline_dir, "publish", file), env)
    )
  }
  env
}

# A fake `gh` that answers like the real CLI: output lines with a `status`
# attribute on failure.
stub_gh <- function(env, output, status = 1L) {
  env$system2 <- function(...) {
    structure(output, status = status)
  }
}

write_baseline <- function(dir, datasets) {
  entries <- list()
  for (nm in names(datasets)) {
    saveRDS(datasets[[nm]], file.path(dir, paste0(nm, ".rds")))
    entries[[nm]] <- list(file = paste0(nm, ".rds"))
  }
  jsonlite::write_json(
    list(datasets = entries),
    file.path(dir, "manifest.json"),
    auto_unbox = TRUE
  )
}

test_that("only a confirmed missing release counts as absent", {
  env <- local_publish_env()

  stub_gh(env, "release not found")
  expect_false(env$release_exists("data-latest"))

  stub_gh(env, character(0), status = 0L)
  expect_true(env$release_exists("data-latest"))

  operational <- c(
    "HTTP 401: Bad credentials (https://api.github.com/graphql)",
    "error connecting to api.github.com",
    "HTTP 403: API rate limit exceeded for installation ID 1.",
    "HTTP 502: Bad Gateway (https://api.github.com/repos/x/y/releases)"
  )
  for (message in operational) {
    stub_gh(env, message)
    expect_error(env$release_exists("data-latest"), "gh")
  }
})

test_that("a confirmed first publication proceeds without a baseline", {
  env <- local_publish_env()
  env$release_exists <- function(...) FALSE
  env$download_release_assets <- function(...) stop("should not download")

  expect_message(
    out <- env$fetch_baseline("data-latest", withr::local_tempdir()),
    "first publish"
  )
  expect_null(out)
})

test_that("an existing release with no assets fails", {
  env <- local_publish_env()
  env$release_exists <- function(...) TRUE
  env$release_asset_names <- function(...) character(0)

  expect_error(
    env$fetch_baseline("data-latest", withr::local_tempdir()),
    "no assets"
  )
})

test_that("a failed baseline download fails", {
  env <- local_publish_env()
  env$release_exists <- function(...) TRUE
  env$release_asset_names <- function(...) "manifest.json"
  stub_gh(env, "HTTP 503: Service Unavailable")

  expect_error(
    env$fetch_baseline("data-latest", withr::local_tempdir()),
    "503"
  )
})

test_that("an unloadable baseline directory fails", {
  env <- local_publish_env()

  # No manifest.
  expect_error(env$load_baseline(withr::local_tempdir()), "manifest")

  # Malformed manifest.
  dir <- withr::local_tempdir()
  writeLines("{not json", file.path(dir, "manifest.json"))
  expect_error(env$load_baseline(dir), "manifest")

  # Manifest without datasets.
  dir <- withr::local_tempdir()
  jsonlite::write_json(list(built_at = "x"), file.path(dir, "manifest.json"))
  expect_error(env$load_baseline(dir), "manifest")

  # Listed asset missing.
  dir <- withr::local_tempdir()
  write_baseline(dir, list(line_entries_monthly = data.frame(value = 1)))
  unlink(file.path(dir, "line_entries_monthly.rds"))
  expect_error(env$load_baseline(dir), "line_entries_monthly")

  # Listed asset unreadable.
  dir <- withr::local_tempdir()
  write_baseline(dir, list(line_entries_monthly = data.frame(value = 1)))
  writeLines("garbage", file.path(dir, "line_entries_monthly.rds"))
  expect_error(env$load_baseline(dir), "line_entries_monthly")
})

test_that("a valid baseline loads under its published names", {
  env <- local_publish_env()

  dir <- withr::local_tempdir()
  write_baseline(
    dir,
    list(
      passengers_entrance = data.frame(value = 1),
      line_entries_monthly = data.frame(value = 2)
    )
  )

  out <- env$load_baseline(dir)

  expect_named(out, c("passengers_entrance", "line_entries_monthly"))
  expect_identical(out$line_entries_monthly$value, 2)
})

# Build gate -------------------------------------------------------------------

test_that("the build gate rejects inconsistent fresh data", {
  env <- local_publish_env()
  env$checks_helper <- function() test_path("helper-checks.R")

  datasets <- list(
    line_transported_monthly = metrosp::line_transported_monthly,
    station_transported_monthly = metrosp::station_transported_monthly
  )
  expect_equal(env$check_built_datasets(datasets), TRUE)
  changed <- datasets$station_transported_monthly$line_number == 1L &
    datasets$station_transported_monthly$date == as.Date("2025-06-01")
  datasets$station_transported_monthly$value[changed] <- 0
  condition <- tryCatch(env$check_built_datasets(datasets), error = identity)
  expect_s3_class(condition, "error")
  expect_match(conditionMessage(condition), "2025-06-01")
})

# Calendar ---------------------------------------------------------------------

local_calendar_env <- function() {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  for (pkg in c("dplyr", "lubridate", "purrr", "tibble", "tidyr")) {
    skip_if_not_installed(pkg)
  }

  env <- new.env(parent = globalenv())
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "build", "build_calendar_spo.R"), env)
  )
  env
}

test_that("calendar weekdays ignore the lubridate week-start option", {
  env <- local_calendar_env()
  withr::local_options(lubridate.week.start = 1)

  # Thursday holiday, Friday, Saturday, Sunday, Monday.
  calendar <- env$build_calendar_spo("2026-01-01", "2026-01-05")

  expect_equal(calendar$weekday, c(5L, 6L, 7L, 1L, 2L))
  expect_equal(calendar$is_weekend, c(FALSE, FALSE, TRUE, TRUE, FALSE))
  expect_equal(calendar$is_business_day, c(FALSE, TRUE, FALSE, FALSE, TRUE))
  expect_equal(calendar$is_long_weekend, c(TRUE, FALSE, FALSE, FALSE, FALSE))
})

test_that("the default calendar build matches the frozen snapshot", {
  env <- local_calendar_env()

  expect_equal(
    as.data.frame(env$build_calendar_spo()),
    as.data.frame(metrosp::calendar_spo),
    ignore_attr = TRUE
  )
})

test_that("calendar distinguishes Carnaval optional days from Corpus Christi", {
  env <- local_calendar_env()
  cal <- env$build_calendar_spo("2012-01-01", "2030-12-31")

  carnaval <- cal[grepl("^Carnaval ", cal$holiday_name), , drop = FALSE]
  expect_equal(nrow(carnaval), 19L * 2L)
  expect_true(all(!carnaval$is_holiday))
  expect_true(all(carnaval$is_optional_holiday))
  expect_true(all(!carnaval$is_business_day))
  expect_true(all(is.na(carnaval$holiday_scope)))
  expect_true(all(!carnaval$is_long_weekend))

  corpus <- cal[cal$holiday_name %in% "Corpus Christi", , drop = FALSE]
  expect_equal(nrow(corpus), 19L)
  expect_true(all(corpus$is_holiday))
  expect_true(all(!corpus$is_optional_holiday))
  expect_true(all(corpus$holiday_scope == "municipal"))
  expect_true(all(!corpus$is_business_day))
  expect_true(all(corpus$is_long_weekend))

  consciencia <- cal[
    cal$holiday_name %in% "Dia da Consciência Negra",
    ,
    drop = FALSE
  ]
  expect_true(all(consciencia$holiday_scope[consciencia$year < 2024L] == "municipal"))
  expect_true(all(consciencia$holiday_scope[consciencia$year >= 2024L] == "national"))
})

# Service (oferta) -------------------------------------------------------------

local_service_env <- function() {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "build", "dims.R"), env))
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))
  suppressWarnings(
    sys.source(file.path(pipeline_dir, "import", "import_metro_current.R"), env)
  )
  env
}

test_that("the service reader parses both blocks of a published file", {
  env <- local_service_env()

  result <- env$clean_service(
    env$read_service(test_path("fixtures", "oferta_2021.csv")),
    year = 2021L
  )

  expect_named(result, c("date", "year", "line_number", "metric", "value"))
  expect_equal(nrow(result), 12L * 4L * 2L)
  expect_setequal(result$line_number, c(1L, 2L, 3L, 15L))
  expect_setequal(result$metric, c("headway", "speed"))
  expect_false(anyNA(result$value))

  # Spot values from the source file, including a footnoted month ("Jan*").
  pick <- function(month, line, metric) {
    result$value[
      result$date == as.Date(month) &
        result$line_number == line &
        result$metric == metric
    ]
  }
  expect_equal(pick("2021-01-01", 1L, "headway"), 125)
  expect_equal(pick("2021-12-01", 15L, "headway"), 184)
  expect_equal(pick("2021-09-01", 3L, "speed"), 37)
})

test_that("unpublished months reach the processed data as NA", {
  env <- local_service_env()

  result <- env$clean_service(
    env$read_service(test_path("fixtures", "oferta_2026.csv")),
    year = 2026L
  )

  published <- result[!is.na(result$value), ]
  expect_equal(max(published$date), as.Date("2026-08-01"))
  expect_equal(sum(is.na(result$value)), 4L * 4L * 2L)
})

test_that("a service block with an unexpected unit fails visibly", {
  env <- local_service_env()

  path <- withr::local_tempfile(fileext = ".csv")
  raw <- readLines(
    test_path("fixtures", "oferta_2026.csv"),
    encoding = "latin1"
  )
  raw <- sub("(segundos)", "(minutos)", raw, fixed = TRUE)
  writeLines(raw, path, useBytes = TRUE)

  expect_error(env$read_service(path), "Unrecognized service block")
})

test_that("a service block without twelve month rows fails visibly", {
  env <- local_service_env()

  path <- withr::local_tempfile(fileext = ".csv")
  raw <- readLines(
    test_path("fixtures", "oferta_2026.csv"),
    encoding = "latin1"
  )
  writeLines(raw[!grepl("^Mar;", raw)], path, useBytes = TRUE)

  expect_error(env$read_service(path), "month rows")
})

test_that("a service file missing a metric block fails visibly", {
  env <- local_service_env()

  path <- withr::local_tempfile(fileext = ".csv")
  raw <- readLines(
    test_path("fixtures", "oferta_2026.csv"),
    encoding = "latin1"
  )
  writeLines(raw[seq_len(grep("^Velocidade", raw) - 1L)], path, useBytes = TRUE)

  expect_error(env$read_service(path), "speed")
})

test_that("a service block missing a line column fails visibly", {
  env <- local_service_env()

  path <- withr::local_tempfile(fileext = ".csv")
  raw <- readLines(
    test_path("fixtures", "oferta_2026.csv"),
    encoding = "latin1"
  )
  writeLines(sub(";[^;]*$", "", raw, useBytes = TRUE), path, useBytes = TRUE)

  expect_error(env$read_service(path), "15")
})

test_that("demand and service discover their years independently", {
  env <- local_service_env()

  local_raw_dir <- function(files) {
    dir <- withr::local_tempdir(.local_envir = parent.frame())
    file.create(file.path(dir, files))
    dir
  }

  # Demand publishes a new year before service does.
  dir <- local_raw_dir(c(
    "entrada_de_passageiros_por_linha_2026.csv",
    "entrada_de_passageiros_por_linha_2027.csv",
    "oferta_2026.csv"
  ))
  expect_equal(env$get_available_years("entrance", dir), 2026:2027)
  expect_equal(env$get_available_years("service", dir), 2026L)

  # Service publishes a new year before demand does.
  dir <- local_raw_dir(c(
    "entrada_de_passageiros_por_linha_2026.csv",
    "oferta_2026.csv",
    "oferta_2027.csv"
  ))
  expect_equal(env$get_available_years("entrance", dir), 2026L)
  expect_equal(env$get_available_years("service", dir), 2026:2027)
})
