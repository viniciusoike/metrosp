# The infrastructure reader shares the release client with the demand and
# service readers. These tests cover its asset selection and missing vintages.

test_that("a remote read downloads the infrastructure asset", {
  payload <- data.frame(
    date = as.Date("2020-04-01"),
    year = 2020L,
    line_number = 1L,
    line_name = "Blue",
    line_name_pt = "Azul",
    metric = "stations",
    metric_name = "Stations",
    metric_name_pt = "Estações",
    value = 23
  )
  release <- local_fake_release(list(line_infrastructure_monthly = payload))
  local_release_source(release)

  expect_identical(
    read_metro_infrastructure(source = "remote", quiet = TRUE),
    payload
  )
})

test_that("an older vintage without infrastructure data is reported by name", {
  release <- local_fake_release()
  local_release_source(release)

  expect_error(
    read_metro_infrastructure(
      source = "remote",
      vintage = "2026-09",
      quiet = TRUE
    ),
    "does not contain.*line_infrastructure_monthly"
  )
  expect_error(
    read_metro_infrastructure(
      source = "auto",
      vintage = "2026-09",
      quiet = TRUE
    ),
    "does not contain.*line_infrastructure_monthly"
  )
})

test_that("the demand reader does not serve infrastructure data", {
  expect_error(
    read_metro_demand("line_infrastructure_monthly", source = "bundled"),
    "must be one of"
  )
})

test_that("the bundled source returns the frozen snapshot unchanged", {
  local_mocked_bindings(
    fetch_url = function(...) stop("network access attempted")
  )
  expect_identical(
    read_metro_infrastructure(source = "bundled"),
    metrosp::line_infrastructure_monthly
  )
  expect_named(
    read_metro_infrastructure(source = "bundled"),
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
    )
  )
})
