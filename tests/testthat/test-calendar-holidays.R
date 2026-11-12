# Calendar holiday rules --------------------------------------------------------
# Expectations come from the holiday audit for issue #41 (dev/calendar-41-plan.md).
# Each date below rests on the decree or statute named in that plan. Optional-day
# rows (is_optional_holiday) follow the municipal administration decrees.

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

calendar_day <- function(calendar, date) {
  row <- calendar[calendar$date == as.Date(date), , drop = FALSE]
  expect_equal(nrow(row), 1L, label = paste("one row for", date))
  row
}

expect_day <- function(
  calendar,
  date,
  holiday,
  optional,
  scope = NA_character_
) {
  row <- calendar_day(calendar, date)
  expect_equal(row$is_holiday, holiday, label = paste(date, "is_holiday"))
  expect_equal(
    row$is_optional_holiday,
    optional,
    label = paste(date, "is_optional_holiday")
  )
  expect_equal(row$holiday_scope, scope, label = paste(date, "holiday_scope"))
}

test_that("Carnival Monday and Tuesday are optional days, not holidays", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  for (yr in setdiff(2012:2030, 2021)) {
    easter <- env$compute_easter(yr)
    monday <- easter - 48
    tuesday <- easter - 47
    expect_day(calendar, monday, holiday = FALSE, optional = TRUE)
    expect_day(calendar, tuesday, holiday = FALSE, optional = TRUE)
  }
})

test_that("Carnival optional status was cancelled in 2021", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  # Decreto 60.060/2021 cancels Carnival and Ash Wednesday optional status.
  expect_day(calendar, "2021-02-15", holiday = FALSE, optional = FALSE)
  expect_day(calendar, "2021-02-16", holiday = FALSE, optional = FALSE)
  expect_day(calendar, "2021-02-17", holiday = FALSE, optional = FALSE)
})

test_that("Ash Wednesday is an optional day until noon", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  for (yr in setdiff(2012:2030, 2021)) {
    ash_wednesday <- env$compute_easter(yr) - 46
    expect_day(calendar, ash_wednesday, holiday = FALSE, optional = TRUE)
  }
})

test_that("Corpus Christi is a municipal holiday, moved in 2020 and 2021", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_day(calendar, "2020-05-20", TRUE, FALSE, "municipal")
  # Decreto 59.478/2020 restores the original date as an optional day only.
  expect_day(calendar, "2020-06-11", holiday = FALSE, optional = TRUE)

  expect_day(calendar, "2021-03-26", TRUE, FALSE, "municipal")
  expect_day(calendar, "2021-06-03", holiday = FALSE, optional = FALSE)

  # Decreto 61.006/2022 makes the original 2022 date optional only.
  expect_day(calendar, "2022-06-16", holiday = FALSE, optional = TRUE)
  expect_day(calendar, "2022-06-17", holiday = FALSE, optional = FALSE)

  expect_day(calendar, "2023-06-08", TRUE, FALSE, "municipal")
  expect_day(calendar, "2024-05-30", TRUE, FALSE, "municipal")
  expect_day(calendar, "2025-06-19", TRUE, FALSE, "municipal")
  expect_day(calendar, "2026-06-04", TRUE, FALSE, "municipal")
})

test_that("Consciencia Negra changes scope in 2023 and 2024", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_day(calendar, "2012-11-20", TRUE, FALSE, "municipal")

  # Anticipated 2020 and 2021 holidays, and their original dates.
  expect_day(calendar, "2020-05-21", TRUE, FALSE, "municipal")
  expect_day(calendar, "2020-11-20", holiday = FALSE, optional = TRUE)
  expect_day(calendar, "2021-03-29", TRUE, FALSE, "municipal")
  expect_day(calendar, "2021-11-20", holiday = FALSE, optional = FALSE)
  # Decreto 60.131/2021 anticipates the 2022 holiday into 2021.
  expect_day(calendar, "2021-04-01", TRUE, FALSE, "municipal")
  expect_day(calendar, "2022-04-01", holiday = FALSE, optional = FALSE)
  expect_day(calendar, "2022-11-20", holiday = FALSE, optional = FALSE)

  # Lei 17.746/2023 makes it a state holiday from 2023.
  expect_day(calendar, "2023-11-20", TRUE, FALSE, "state")

  # Lei 14.759/2023 makes it a national holiday from 2024.
  expect_day(calendar, "2024-11-20", TRUE, FALSE, "national")
  expect_day(calendar, "2030-11-20", TRUE, FALSE, "national")
})

test_that("January 25 and Good Friday keep their statutory scope", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_day(calendar, "2012-01-25", TRUE, FALSE, "municipal")
  # 2022 anniversary was anticipated into 2021; the 2022 date is not a holiday.
  expect_day(calendar, "2022-01-25", holiday = FALSE, optional = FALSE)

  # Lei 9.093/1995 art. 2 and Lei 14.485/2007 place Good Friday at municipal level.
  expect_day(calendar, "2021-04-02", TRUE, FALSE, "municipal")
  expect_day(calendar, "2024-03-29", TRUE, FALSE, "municipal")
  expect_day(calendar, "2025-04-18", TRUE, FALSE, "municipal")
})

test_that("July 9 is a state holiday, moved in 2020", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_day(calendar, "2020-05-25", TRUE, FALSE, "state")
  expect_day(calendar, "2020-07-09", holiday = FALSE, optional = FALSE)
  expect_day(calendar, "2024-07-09", TRUE, FALSE, "state")
})

test_that("Servidor Publico optional day follows each year's decree", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  observed <- c(
    "2013-10-28",
    "2014-10-31",
    "2015-10-30",
    "2016-10-24",
    "2018-10-28",
    "2019-10-28",
    "2020-10-30",
    "2021-11-01",
    "2022-10-28",
    "2023-10-28",
    "2024-10-28",
    "2025-10-27",
    "2026-10-30"
  )
  for (date in observed) {
    expect_day(calendar, date, holiday = FALSE, optional = TRUE)
  }

  # Original dates moved by a decree are not optional days.
  for (date in c(
    "2014-10-28",
    "2015-10-28",
    "2016-10-28",
    "2020-10-28",
    "2021-10-28",
    "2025-10-28",
    "2026-10-28"
  )) {
    expect_day(calendar, date, holiday = FALSE, optional = FALSE)
  }

  # No verified decree for 2012 or 2017: no optional day.
  expect_day(calendar, "2012-10-28", holiday = FALSE, optional = FALSE)
  expect_day(calendar, "2017-10-28", holiday = FALSE, optional = FALSE)
})

test_that("Christmas Eve and New Year's Eve are optional days where decreed", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_day(calendar, "2024-12-24", holiday = FALSE, optional = TRUE)
  expect_day(calendar, "2024-12-31", holiday = FALSE, optional = TRUE)
  expect_day(calendar, "2025-12-24", holiday = FALSE, optional = TRUE)
})

test_that("projected optional days for 2027 onward follow the Carnival rule", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_day(calendar, "2027-02-08", holiday = FALSE, optional = TRUE)
  expect_day(calendar, "2027-02-10", holiday = FALSE, optional = TRUE)
})

test_that("optional weekdays count as business days", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  # Thursday, optional day.
  expect_true(calendar_day(calendar, "2022-06-16")$is_business_day)
  # Monday, Carnival optional day.
  expect_true(calendar_day(calendar, "2024-02-12")$is_business_day)
  # Tuesday, Christmas Eve optional day.
  expect_true(calendar_day(calendar, "2024-12-24")$is_business_day)
  # Thursday, legal holiday.
  expect_false(calendar_day(calendar, "2024-05-30")$is_business_day)
})

test_that("long weekends come from legal holidays only", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  # Thursday municipal holidays.
  expect_true(calendar_day(calendar, "2024-05-30")$is_long_weekend)
  expect_true(calendar_day(calendar, "2020-05-21")$is_long_weekend)

  # Optional days do not create long weekends.
  expect_false(calendar_day(calendar, "2024-02-12")$is_long_weekend)
  expect_false(calendar_day(calendar, "2022-06-16")$is_long_weekend)
})

test_that("holiday_scope is set only for legal holidays", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_true(all(is.na(calendar$holiday_scope[!calendar$is_holiday])))
  expect_true(all(!is.na(calendar$holiday_scope[calendar$is_holiday])))
})

test_that("the calendar keeps one row per day with its existing columns", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  expect_false(anyDuplicated(calendar$date) > 0)
  expect_equal(
    calendar$date,
    seq(min(calendar$date), max(calendar$date), by = "day")
  )
  expect_equal(names(calendar), names(metrosp::calendar_spo))
})

test_that("is_projected marks optional days after the last decree year", {
  env <- local_calendar_env()
  calendar <- env$build_calendar_spo()

  # Decreed optional day and statutory holiday: not projected.
  expect_false(calendar_day(calendar, "2026-02-16")$is_projected)
  expect_false(calendar_day(calendar, "2027-05-27")$is_projected)

  # Optional days from the projection rules.
  for (date in c("2027-02-08", "2027-10-28", "2030-12-24")) {
    expect_true(calendar_day(calendar, date)$is_projected)
  }

  expect_true(all(!calendar$is_projected[!calendar$is_optional_holiday]))
  expect_true(all(calendar$is_projected[
    calendar$is_optional_holiday & calendar$year > 2026
  ]))
})
