infrastructure_test_data <- function() {
  data.frame(
    date = as.Date(rep(c("2017-10-01", "2017-12-01"), each = 8)),
    year = rep(2017L, 16),
    line_number = rep(rep(c(1L, 2L, 3L, 15L), each = 2), 2),
    line_name = rep("line", 16),
    line_name_pt = rep("linha", 16),
    metric = rep(c("stations", "extension_km"), 8),
    metric_name = rep("metric", 16),
    metric_name_pt = rep("métrica", 16),
    value = rep(c(23, 20.2), 8)
  )
}

test_that("infrastructure checks preserve observed dates and units", {
  infrastructure <- infrastructure_test_data()

  expect_equal(check_line_infrastructure_monthly(infrastructure), character(0))

  duplicate <- rbind(infrastructure, infrastructure[1, ])
  expect_match(
    check_line_infrastructure_monthly(duplicate),
    "duplicate",
    all = FALSE
  )

  fractional_stations <- infrastructure
  fractional_stations$value[1] <- 23.5
  expect_match(
    check_line_infrastructure_monthly(fractional_stations),
    "station count",
    all = FALSE
  )

  invalid_line <- infrastructure
  invalid_line$line_number[1] <- 5L
  expect_match(
    check_line_infrastructure_monthly(invalid_line),
    "unexpected",
    all = FALSE
  )
})

test_that("a finished infrastructure series is not reported as outdated", {
  # METRO stopped publishing dated monthly files after December 2020, so the
  # weekly tracking issue must not list this dataset forever.
  expect_length(
    check_freshness(
      metrosp::line_infrastructure_monthly,
      "line_infrastructure_monthly",
      today = as.Date("2026-12-25")
    ),
    0L
  )
})

test_that("validation compares infrastructure with the published batch", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("dplyr")

  env <- new.env(parent = globalenv())
  sys.source(file.path(pipeline_dir, "publish", "validate_refresh.R"), env)
  helper <- normalizePath(test_path("helper-checks.R"))
  env$checks_helper <- function() helper
  published <- metrosp::line_infrastructure_monthly
  lost <- published[published$date != as.Date("2019-08-01"), ]

  same <- env$validate_refresh(
    list(line_infrastructure_monthly = published),
    list(line_infrastructure_monthly = published)
  )
  expect_true(same$ok)
  expect_length(same$warnings, 0L)

  result <- env$validate_refresh(
    list(line_infrastructure_monthly = lost),
    list(line_infrastructure_monthly = published)
  )
  expect_false(result$ok)
  expect_match(result$failures, "8 published row", all = FALSE)
})
