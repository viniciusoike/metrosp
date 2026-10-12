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

test_that("a first infrastructure publication can lack a baseline asset", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  sys.source(file.path(pipeline_dir, "publish", "validate_refresh.R"), env)
  new <- list(line_infrastructure_monthly = infrastructure_test_data())

  baseline <- list(metro_colors = "x")
  attr(baseline, "schema_version") <- "2.1.0"
  result <- env$validate_refresh(new, baseline = baseline)

  expect_true(result$ok)
  expect_match(result$notes, "first publication", all = FALSE)

  attr(baseline, "schema_version") <- "2.2.0"
  result <- env$validate_refresh(new, baseline = baseline)
  expect_false(result$ok)
  expect_match(result$failures, "absent from the baseline", all = FALSE)
})

test_that("the published 2.0 baseline can lack service and infrastructure", {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")

  env <- new.env(parent = globalenv())
  sys.source(file.path(pipeline_dir, "publish", "validate_refresh.R"), env)
  new <- list(
    line_service_monthly = metrosp::line_service_monthly,
    line_infrastructure_monthly = infrastructure_test_data()
  )
  baseline <- list(metro_colors = "x")
  attr(baseline, "schema_version") <- "2.0.0"

  result <- env$validate_refresh(new, baseline = baseline)
  expect_true(result$ok)
  expect_match(
    result$notes,
    "line_service_monthly: first publication",
    all = FALSE
  )
  expect_match(
    result$notes,
    "line_infrastructure_monthly: first publication",
    all = FALSE
  )
})
