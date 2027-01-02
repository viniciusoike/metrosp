# Checks that keep wrong, partial or outdated data from being published
# unnoticed. The pipeline code is build-ignored, so these run in the data
# workflows and locally, not in R CMD check.

local_pipeline <- function(files) {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("dplyr")

  env <- new.env(parent = globalenv())
  for (file in files) {
    suppressWarnings(
      sys.source(file.path(pipeline_dir, file), env)
    )
  }
  env
}

local_validator <- function(frame = parent.frame()) {
  env <- local_pipeline("publish/validate_refresh.R")
  # These batches hold one synthetic dataset, so skip the dataset-wide checks.
  helper <- withr::local_tempfile(fileext = ".R", .local_envir = frame)
  writeLines(
    c(
      readLines(test_path("helper-checks.R")),
      "check_all_datasets <- function(datasets) list()"
    ),
    helper
  )
  env$checks_helper <- function() helper
  env
}

monthly_batch <- function(from, to, lines) {
  dates <- seq(as.Date(from), as.Date(to), by = "month")
  batch <- expand.grid(date = dates, line_number = lines, metric = "total")
  batch$metric <- "total"
  batch$value <- 100
  batch
}

# Published rows ---------------------------------------------------------------

test_that("a lost year fails validation even when the batch grows", {
  env <- local_validator()
  published <- monthly_batch("2024-01-01", "2026-06-01", c(1L, 3L))
  new <- monthly_batch("2024-01-01", "2028-06-01", c(1L, 3L))
  new <- new[!(new$line_number == 3L & format(new$date, "%Y") == "2024"), ]
  expect_gt(nrow(new), nrow(published))

  result <- env$validate_refresh(
    list(line_entries_monthly = new),
    list(line_entries_monthly = published)
  )

  expect_false(result$ok)
  expect_match(
    paste(result$failures, collapse = "\n"),
    "line_entries_monthly.*12 published.*Line 3.*2024-01-01 to 2024-12-01"
  )
})

test_that("a published value that turns missing fails validation", {
  env <- local_validator()
  published <- monthly_batch("2026-01-01", "2026-06-01", 1L)
  new <- published
  new$value[new$date == as.Date("2026-03-01")] <- NA

  result <- env$validate_refresh(
    list(line_entries_monthly = new),
    list(line_entries_monthly = published)
  )

  expect_false(result$ok)
  expect_match(paste(result$failures, collapse = "\n"), "2026-03-01")
})

test_that("new rows and restated values pass validation", {
  env <- local_validator()
  published <- monthly_batch("2026-01-01", "2026-06-01", 1L)
  published <- rbind(
    published,
    transform(published[1, ], date = as.Date("2025-12-01"), value = NA)
  )
  new <- monthly_batch("2026-01-01", "2026-07-01", c(1L, 2L))
  new$value[1] <- 90

  result <- env$validate_refresh(
    list(line_entries_monthly = new),
    list(line_entries_monthly = published)
  )

  expect_true(result$ok)
  expect_identical(result$drift$line_entries_monthly$n_changed, 1L)
})

test_that("an approved removal is reported without blocking", {
  env <- local_validator()
  published <- monthly_batch("2026-01-01", "2026-06-01", c(1L, 5L))
  new <- published[published$line_number == 1L, ]

  result <- env$validate_refresh(
    list(line_entries_monthly = new),
    list(line_entries_monthly = published),
    allow_removals = TRUE
  )

  expect_true(result$ok)
  expect_match(paste(result$warnings, collapse = "\n"), "Line 5")
  expect_match(result$report, "Line 5")
})

test_that("a dataset without a published version needs approval", {
  env <- local_validator()
  published <- monthly_batch("2026-01-01", "2026-06-01", 1L)
  new <- list(
    line_entries_monthly = published,
    line_service_monthly = published
  )
  baseline <- list(line_entries_monthly = published)

  blocked <- env$validate_refresh(new, baseline)
  expect_false(blocked$ok)
  expect_match(blocked$failures, "line_service_monthly: absent")

  approved <- env$validate_refresh(new, baseline, allow_removals = TRUE)
  expect_true(approved$ok)
  expect_match(
    paste(approved$warnings, collapse = "\n"),
    "line_service_monthly: absent"
  )
})

# Freshness --------------------------------------------------------------------

test_that("freshness names the outdated lines of an otherwise current table", {
  batch <- rbind(
    monthly_batch("2026-01-01", "2026-11-01", c(1L, 15L)),
    monthly_batch("2026-01-01", "2026-03-01", 4L)
  )

  problem <- check_freshness(
    batch,
    "line_entries_monthly",
    today = as.Date("2026-12-25")
  )

  expect_length(problem, 1L)
  expect_match(problem, "Line 4 (ends 2026-03-01)", fixed = TRUE)
  expect_no_match(problem, "Line 1")
  # The tracking issue comments when this text changes, so it must not change
  # just because a week went by.
  expect_identical(
    problem,
    check_freshness(
      batch,
      "line_entries_monthly",
      today = as.Date("2027-01-01")
    )
  )
})

test_that("freshness ignores series that ended for good", {
  batch <- rbind(
    monthly_batch("2018-01-01", "2026-11-01", 1L),
    monthly_batch("2018-01-01", "2018-07-01", 5L)
  )
  today <- as.Date("2026-12-25")

  # METRO's monthly infrastructure files stopped in December 2020.
  expect_length(
    check_freshness(
      monthly_batch("2018-01-01", "2020-12-01", 1L),
      "line_infrastructure_monthly",
      today = today
    ),
    0L
  )
  for (name in c("line_entries_monthly", "line_transported_monthly")) {
    expect_match(check_freshness(batch, name, today = today), "Line 5")
  }
})

# File identity ----------------------------------------------------------------

metro_header <- function(title, year = 2026, topic = "DEMANDA") {
  c(
    "METR\u00d4-SP;;;",
    sprintf("INFORMA\u00c7\u00d5ES SOBRE A %s - %s;;;", topic, year),
    paste0(title, " (em milhares);;;")
  )
}

write_latin1 <- function(lines, path) {
  con <- file(path, open = "wb")
  on.exit(close(con))
  text <- iconv(lines, from = "UTF-8", to = "latin1")
  writeLines(text, con, useBytes = TRUE)
}

test_that("each METRO file has to state its own table and year", {
  env <- local_pipeline(c("build/dims.R", "helpers.R"))
  skip_if_not_installed("stringi")
  path <- withr::local_tempfile(fileext = ".csv")

  # Titles as published, footnote markers included.
  titles <- c(
    entrance = "Entrada de Passageiros por Linha\u00b9 \u00b2",
    transport = "Passageiros Transportados por Linha\u00b9",
    stations = "Demanda* de Passageiros por Esta\u00e7\u00e3o - M\u00e9dia Dias \u00dateis\u00b3",
    stations_daily = "Entrada de Passageiros por Esta\u00e7\u00e3o - Di\u00e1ria"
  )
  for (variable in names(titles)) {
    write_latin1(metro_header(titles[[variable]]), path)
    expect_no_error(env$check_metro_file(path, variable, 2026))
    for (other in setdiff(names(titles), variable)) {
      expect_error(env$check_metro_file(path, other, 2026), "table")
    }
    expect_error(env$check_metro_file(path, variable, 2025), "2026")
  }

  # A header that names two tables does not say which one the file holds.
  pair <- titles[c("transport", "entrance")]
  for (both in list(pair, paste(pair, collapse = ";"))) {
    write_latin1(c(metro_header(both[[1]]), both[-1]), path)
    expect_error(env$check_metro_file(path, "entrance", 2026), "table")
    expect_error(env$check_metro_file(path, "transport", 2026), "table")
  }

  # The separator before the year is not a reason to refuse a file.
  tight <- sub("DEMANDA - 2026", "DEMANDA-2026", metro_header(titles[[1]]))
  write_latin1(tight, path)
  expect_no_error(env$check_metro_file(path, "entrance", 2026))

  write_latin1(metro_header("Intervalo", topic = "OFERTA"), path)
  expect_no_error(env$check_metro_file(path, "service", 2026))
  expect_error(env$check_metro_file(path, "entrance", 2026), "table")
})

test_that("the entries file is rejected as the transported table", {
  env <- local_pipeline(c(
    "build/dims.R",
    "helpers.R",
    "import/import_metro_current.R"
  ))
  skip_if_not_installed("stringi")
  path <- withr::local_tempfile(fileext = ".csv")
  write_latin1(
    c(
      metro_header("Entrada de Passageiros por Linha"),
      "",
      "LINHA 1-AZUL",
      "M\u00eas;Total;MDU;MSA;MDO;MAX",
      paste0(env$dim_month$month_abb, ";1;1;1;1;1")
    ),
    path
  )
  env$get_path_csv <- function(...) path

  expect_error(env$import_psg_line_current(2026, "transport"), "table")
  expect_identical(
    nrow(env$import_psg_line_current(2026, "entrance")),
    60L
  )
})

test_that("every importer rejects a file that holds another table", {
  env <- local_pipeline(c(
    "build/dims.R",
    "helpers.R",
    "import/import_metro_current.R"
  ))
  skip_if_not_installed("stringi")
  path <- withr::local_tempfile(fileext = ".csv")
  write_latin1(metro_header("Entrada de Passageiros por Linha"), path)
  env$get_path_csv <- function(...) path

  expect_error(env$import_stn_avg_current(2026), "table")
  expect_error(env$import_stn_daily_current(2026), "table")
  expect_error(env$import_service_current(2026), "table")
})

# Daily station files ----------------------------------------------------------

daily_block <- function(month, year = 2026, days = 1:28) {
  c(
    sprintf(
      "ENTRADAS POR ESTA\u00c7\u00c3O - LINHA 1-AZUL - %s/%s (MIL)",
      month,
      year
    ),
    "DIA;JAB;TOTAL",
    sprintf("%d;1,5;1,5", days)
  )
}

daily_env <- function() {
  env <- local_pipeline(c(
    "build/dims.R",
    "helpers.R",
    "import/import_metro_current.R"
  ))
  skip_if_not_installed("stringi")
  skip_if_not_installed("janitor")
  env
}

daily_file <- function(env, ..., frame = parent.frame()) {
  path <- withr::local_tempfile(fileext = ".csv", .local_envir = frame)
  title <- metro_header(
    "Entrada de Passageiros por Esta\u00e7\u00e3o - Di\u00e1ria"
  )
  write_latin1(c(title, ...), path)
  env$get_path_csv <- function(...) path
  env$n_days_in_month <- function(...) 28L
}

test_that("daily blocks take their month from the title", {
  env <- daily_env()
  daily_file(env, daily_block("FEV"), "", daily_block("ABR"))

  out <- env$import_stn_daily_current(2026)

  expect_setequal(format(out$date, "%m"), c("02", "04"))
  expect_identical(nrow(out), 56L)
})

test_that("a daily block with the wrong year or a repeated month fails", {
  env <- daily_env()

  daily_file(env, daily_block("JAN", year = 2025))
  expect_error(env$import_stn_daily_current(2026), "2025")

  daily_file(env, daily_block("JAN"), "", daily_block("JAN"))
  expect_error(env$import_stn_daily_current(2026), "JAN")
})

test_that("a daily block without day rows yet is left out", {
  env <- daily_env()
  daily_file(env, daily_block("JAN"), "", daily_block("FEV", days = integer(0)))

  out <- env$import_stn_daily_current(2026)

  expect_identical(unique(format(out$date, "%m")), "01")
  expect_identical(nrow(out), 28L)
})

test_that("a year that cannot be read stops the daily build", {
  env <- daily_env()
  env$import_stn_daily_current <- function(year) {
    if (year == 2025) stop("broken file") else data.frame(year = year)
  }

  expect_error(env$build_stn_daily_current(2024:2026), "broken file")
})

# Tracking issue ---------------------------------------------------------------

status_env <- function(open_issue = NULL, body = "") {
  env <- local_pipeline(c("publish/gh_release.R", "publish/refresh_status.R"))
  env$calls <- list()
  env$run_gh <- function(args, ...) {
    action <- args[[2]]
    if (action == "list") {
      # GitHub matches the bot only under this login; `--app` finds nothing.
      by_bot <- any(grepl("github-actions[bot]", args, fixed = TRUE)) &&
        "--author" %in% args
      return(if (by_bot) as.character(open_issue) else character(0))
    }
    if (action == "view") {
      return(strsplit(body, "\n")[[1]])
    }
    file <- match("--body-file", args)
    text <- if (is.na(file)) {
      paste(args, collapse = " ")
    } else {
      paste(readLines(gsub("'", "", args[[file + 1L]])), collapse = "\n")
    }
    env$calls[[action]] <- text
    character(0)
  }
  env
}

test_that("a source failure or an outdated line becomes a problem", {
  env <- status_env()

  expect_length(env$refresh_problems(stale = character(0)), 0L)
  expect_match(
    env$refresh_problems(character(0), dataverse_failed = TRUE),
    "Dataverse"
  )
  expect_match(
    env$refresh_problems(character(0), infrastructure_failed = TRUE),
    "infrastructure"
  )
  blocked <- env$refresh_problems(
    character(0),
    metro_blocked = "line_transported_monthly: wrong link"
  )
  expect_length(blocked, 1L)
  expect_match(blocked, "last committed data.*line_transported_monthly: wrong")
  expect_length(env$refresh_problems(character(0), metro_blocked = ""), 0L)
  # A METRO failure fails the job, so it is reported once.
  expect_match(
    env$refresh_problems(character(0), metro_failed = TRUE, job_failed = TRUE),
    "METRO"
  )
  expect_length(
    env$refresh_problems(character(0), metro_failed = TRUE, job_failed = TRUE),
    1L
  )
  failed <- env$refresh_problems(
    character(0),
    metro_failed = TRUE,
    metro_blocked = "line_service_monthly: HTTP 503",
    job_failed = TRUE
  )
  expect_length(failed, 1L)
  expect_match(failed, "no table was updated.*HTTP 503")
  expect_match(
    env$refresh_problems(character(0), job_failed = TRUE),
    "run log"
  )
  expect_identical(env$refresh_problems("x: Line 4"), "x: Line 4")
})

test_that("problems open one issue and only news adds a comment", {
  env <- status_env()
  env$sync_status_issue("Dataverse failed", "https://run/1", repo = "o/r")
  expect_named(env$calls, "create")
  expect_match(env$calls$create, "Dataverse failed", fixed = TRUE)
  first_body <- env$calls$create

  # Same problems a week later: refresh the run link without a notification.
  env <- status_env(12, first_body)
  env$sync_status_issue("Dataverse failed", "https://run/2", repo = "o/r")
  expect_named(env$calls, "edit")
  expect_match(env$calls$edit, "https://run/2", fixed = TRUE)

  env <- status_env(12, first_body)
  env$sync_status_issue(
    c("Dataverse failed", "METRO failed"),
    "https://run/3",
    repo = "o/r"
  )
  expect_setequal(names(env$calls), c("edit", "comment"))
  expect_match(env$calls$comment, "METRO failed", fixed = TRUE)
})

test_that("an issue edited on the web is compared by its problems", {
  env <- status_env()
  env$sync_status_issue("Dataverse failed", "https://run/1", repo = "o/r")
  web_body <- gsub("\n", "\r\n", env$calls$create, fixed = TRUE)

  env <- status_env(12, web_body)
  env$sync_status_issue("Dataverse failed", "https://run/2", repo = "o/r")
  expect_named(env$calls, "edit")
})

test_that("the issue closes once nothing is wrong", {
  env <- status_env(12, "old")
  env$sync_status_issue(character(0), "https://run/4", repo = "o/r")
  expect_named(env$calls, "close")

  env <- status_env()
  env$sync_status_issue(character(0), "https://run/5", repo = "o/r")
  expect_length(env$calls, 0L)
})
