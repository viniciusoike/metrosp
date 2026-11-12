# Frozen-snapshot writer --------------------------------------------------------
# write_all_data() is the only writer of data/*.rda. These tests run it inside a
# throwaway package in a temporary directory, so the real data/ is never
# touched.

all_datasets <- c(
  "line_entries_monthly",
  "line_transported_monthly",
  "station_transported_monthly",
  "station_entries_daily",
  "line_service_monthly",
  "rail_lines",
  "rail_stations",
  "metro_colors",
  "calendar_spo"
)

local_writer_env <- function() {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("usethis")

  env <- new.env(parent = globalenv())
  sys.source(file.path(pipeline_dir, "publish", "write_data.R"), env)
  env
}

local_package_dir <- function(env = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = env)
  writeLines(
    c("Package: dummy", "Version: 0.0.1", "Depends: R (>= 3.5)"),
    file.path(dir, "DESCRIPTION")
  )
  usethis::local_project(dir, force = TRUE, quiet = TRUE, .local_envir = env)
  withr::local_options(usethis.quiet = TRUE, .local_envir = env)
  dir
}

# One small object per dataset; the writer only needs something to save.
dummy_datasets <- function() {
  stats::setNames(
    lapply(all_datasets, function(nm) data.frame(name = nm)),
    all_datasets
  )
}

written_files <- function(dir) {
  sort(list.files(file.path(dir, "data")))
}

test_that("the default selection writes all nine datasets", {
  env <- local_writer_env()
  dir <- local_package_dir()

  written <- do.call(env$write_all_data, dummy_datasets())

  expect_equal(written, all_datasets)
  expect_equal(written_files(dir), sort(paste0(all_datasets, ".rda")))
})

test_that("a selection writes only the selected datasets", {
  env <- local_writer_env()
  dir <- local_package_dir()

  written <- do.call(
    env$write_all_data,
    c(dummy_datasets(), list(datasets = "calendar_spo"))
  )

  expect_equal(written, "calendar_spo")
  expect_equal(written_files(dir), "calendar_spo.rda")

  saved <- new.env()
  load(file.path(dir, "data", "calendar_spo.rda"), envir = saved)
  expect_equal(saved$calendar_spo, data.frame(name = "calendar_spo"))
})

test_that("an invalid selection errors before writing anything", {
  env <- local_writer_env()
  dir <- local_package_dir()

  expect_error(
    do.call(
      env$write_all_data,
      c(dummy_datasets(), list(datasets = c("calendar_spo", "calendar")))
    ),
    "calendar"
  )
  expect_error(
    do.call(
      env$write_all_data,
      c(dummy_datasets(), list(datasets = character()))
    )
  )
  expect_length(written_files(dir), 0)
})

test_that("the freeze selection comes from METROSP_FREEZE_DATASETS", {
  env <- local_writer_env()

  withr::local_envvar(METROSP_FREEZE_DATASETS = NA)
  expect_equal(env$freeze_selection(), all_datasets)

  withr::local_envvar(METROSP_FREEZE_DATASETS = "")
  expect_equal(env$freeze_selection(), all_datasets)

  withr::local_envvar(METROSP_FREEZE_DATASETS = "calendar_spo")
  expect_equal(env$freeze_selection(), "calendar_spo")

  withr::local_envvar(METROSP_FREEZE_DATASETS = " calendar_spo , rail_lines ")
  expect_equal(env$freeze_selection(), c("calendar_spo", "rail_lines"))
})
