load_infrastructure_reader <- function() {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("stringr")
  skip_if_not_installed("rvest")
  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(file.path(pipeline_dir, "helpers.R"), env))
  sys.source(file.path(pipeline_dir, "import", "import_infrastructure.R"), env)
  return(env)
}

fixture_infrastructure <- function(name) {
  test_path("fixtures", name)
}

test_that("infrastructure reader preserves observed dates and METRO line values", {
  reader <- load_infrastructure_reader()
  old <- reader$read_infrastructure(
    fixture_infrastructure("infrastructure-2017.csv"),
    as.Date("2017-10-01")
  )
  new <- reader$read_infrastructure(
    fixture_infrastructure("infrastructure-2020.csv"),
    as.Date("2020-12-01")
  )

  expect_equal(nrow(old), 8L)
  expect_equal(nrow(new), 8L)
  expect_setequal(unique(old$line_number), c(1L, 2L, 3L, 15L))
  expect_setequal(unique(old$metric), c("stations", "extension_km"))
  expect_equal(
    old$value[old$line_number == 15L & old$metric == "extension_km"],
    2.3
  )
  expect_equal(new$value[new$line_number == 15L & new$metric == "stations"], 10)
  expect_equal(unique(new$date), as.Date("2020-12-01"))
})

test_that("infrastructure reader rejects mismatched date, labels and bad numbers", {
  reader <- load_infrastructure_reader()
  path <- fixture_infrastructure("infrastructure-2020.csv")
  expect_error(reader$read_infrastructure(path, as.Date("2020-11-01")), "date")

  source_lines <- readLines(path, warn = FALSE)
  changed <- tempfile(fileext = ".csv")
  on.exit(unlink(changed), add = TRUE)

  writeLines(iconv(source_lines, to = "CP1252"), changed, useBytes = TRUE)
  expect_equal(
    nrow(reader$read_infrastructure(changed, as.Date("2020-12-01"))),
    8L
  )

  # Blank lines and a preamble move the title without changing the table.
  writeLines(c("", "METR\u00d4 DE S\u00c3O PAULO;;;;;", source_lines), changed)
  expect_equal(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    reader$read_infrastructure(path, as.Date("2020-12-01"))
  )

  writeLines(character(), changed)
  expect_error(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    "no dated system title"
  )

  writeLines(sub("DEZEMBRO", "DEZEMBR", source_lines, fixed = TRUE), changed)
  expect_error(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    "unknown month"
  )

  writeLines(
    sub("Linha 15-Prata", "Linha 99-Prata", source_lines, fixed = TRUE),
    changed
  )
  expect_error(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    "line"
  )

  writeLines(sub("12,7", "unknown", source_lines, fixed = TRUE), changed)
  expect_error(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    "numeric"
  )

  writeLines(sub("69,7", "90,0", source_lines, fixed = TRUE), changed)
  expect_error(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    "Rede"
  )

  writeLines(sub("12,7", "-", source_lines, fixed = TRUE), changed)
  missing <- reader$read_infrastructure(changed, as.Date("2020-12-01"))
  expect_true(is.na(missing$value[
    missing$line_number == 15L & missing$metric == "extension_km"
  ]))

  writeLines(
    sub("Estações¹", "Plataformas", source_lines, fixed = TRUE),
    changed
  )
  expect_error(
    reader$read_infrastructure(changed, as.Date("2020-12-01")),
    "metric"
  )
})

test_that("infrastructure inventory has one source per included month", {
  inventory_path <- test_path(
    "..",
    "..",
    "data-raw",
    "inputs",
    "infrastructure_sources.csv"
  )
  skip_if_not(file.exists(inventory_path), "data-raw inventory not available")
  inventory <- utils::read.csv(inventory_path, stringsAsFactors = FALSE)
  included <- inventory[inventory$status == "included", ]
  expect_equal(nrow(included), 38L)
  expect_equal(anyDuplicated(included$effective_date), 0L)
  expect_true(all(nchar(included$sha256) == 64L))
  expect_false("2018-03-01" %in% included$effective_date)
})

test_that("new monthly portal links require inventory review", {
  reader <- load_infrastructure_reader()
  inventory <- data.frame(
    url = "https://example.org/opaque.csv"
  )
  resource <- function(title, url) {
    sprintf(
      '<div property="dcat:Distribution"><a class="heading" title="%s">%s</a><a class="data-link" href="%s">Download</a></div>',
      title,
      title,
      url
    )
  }
  known <- resource("Infraestrutura - Janeiro/2020", inventory$url)
  annual <- resource("Infraestrutura - 2024", "https://example.org/annual.csv")
  unknown <- resource(
    "Infraestrutura - Fevereiro/2020",
    "https://example.org/opaque-new.csv"
  )
  new_archive <- resource(
    "Infraestrutura - 2027",
    "https://example.org/new.zip"
  )
  expect_invisible(reader$check_infrastructure_links(
    paste(known, annual),
    inventory
  ))
  relative <- resource("Infraestrutura - Janeiro/2020", "/opaque.csv")
  portal <- data.frame(url = "https://transparencia.metrosp.com.br/opaque.csv")
  expect_invisible(reader$check_infrastructure_links(relative, portal))
  expect_error(
    reader$check_infrastructure_links(paste(known, unknown), inventory),
    "inventory review"
  )
  abbreviated <- resource("Infraestrutura - Fev/2020", "/new.csv")
  with_query <- resource("Infraestrutura - Fevereiro/2020", "/new.csv?dl=1")
  for (new in c(abbreviated, with_query)) {
    expect_error(
      reader$check_infrastructure_links(paste(known, new), inventory),
      "inventory review"
    )
  }
  expect_error(
    reader$check_infrastructure_links(paste(known, new_archive), inventory),
    "inventory review"
  )
})

test_that("processed infrastructure contains only verified source observations", {
  path <- test_path(
    "..",
    "..",
    "data-raw",
    "outputs",
    "processed",
    "metro_sp_infrastructure.csv"
  )
  skip_if_not(file.exists(path), "processed infrastructure CSV not available")
  dat <- utils::read.csv(path, stringsAsFactors = FALSE)
  dat$date <- as.Date(dat$date)
  expect_equal(nrow(dat), 304L)
  expect_equal(length(unique(dat$date)), 38L)
  expected_dates <- seq(
    as.Date("2017-10-01"),
    as.Date("2020-12-01"),
    by = "month"
  )
  expected_dates <- expected_dates[expected_dates != as.Date("2018-03-01")]
  expect_setequal(unique(dat$date), expected_dates)
  expect_equal(anyDuplicated(dat[c("date", "line_number", "metric")]), 0L)
  expect_setequal(unique(dat$line_number), c(1L, 2L, 3L, 15L))
  expect_true(all(dat$value >= 0))
  expect_false("2018-03-01" %in% dat$date)
})
