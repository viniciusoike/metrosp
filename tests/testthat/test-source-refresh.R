# METRO portal page ------------------------------------------------------------

.portal_url <- "https://transparencia.metrosp.com.br/dataset/demanda"

# Loads the METRO import code. Downloads write their own URL to the file, except
# for the URLs matching `broken`, which fail.
local_metro_import <- function(page = NULL, broken = "^$") {
  pipeline_dir <- test_path("..", "..", "data-raw", "R")
  skip_if_not(dir.exists(pipeline_dir), "data-raw pipeline code not available")
  skip_if_not_installed("rvest")
  skip_if_not_installed("httr")
  skip_if_not_installed("stringi")

  env <- new.env(parent = globalenv())
  for (file in c(
    "build/dims.R",
    "build/station_identity.R",
    "helpers.R",
    "import/download_metro.R",
    "import/import_metro_current.R",
    "publish/validate_refresh.R"
  )) {
    suppressWarnings(sys.source(file.path(pipeline_dir, file), env))
  }
  env$.min_expected_links[] <- 1L
  env$with_retry <- function(expr, ...) expr
  env$Sys.sleep <- function(...) NULL
  env$fetched <- character(0)
  env$download.file <- function(url, destfile, ...) {
    env$fetched <- c(env$fetched, utils::URLdecode(basename(url)))
    if (grepl(broken, utils::URLdecode(url))) {
      stop("cannot open URL")
    }
    writeLines(url, destfile)
  }
  if (!is.null(page)) {
    env$fetch_portal_page <- function(url) page
  }
  env
}

# `links` maps resource titles to file names, in listing order.
portal_page <- function(links, titles = names(links)) {
  title <- ifelse(is.na(titles), "", sprintf(" title='%s'", titles))
  href <- ifelse(
    is.na(links),
    "",
    sprintf(" href='/sites/default/files/%s'", gsub(" ", "%20", links))
  )
  paste0(
    "<div id='data-and-resources'><div><div><ul>",
    paste0(
      sprintf(
        "<li><div><a%s></a><span><a%s>Baixar</a></span></div></li>",
        title,
        href
      ),
      collapse = ""
    ),
    "<li><div><span><a href='/node/143/dataset/download'>Download All</a>",
    "</span></div></li></ul></div></div></div>"
  )
}

.entries <- "Entrada de Passageiros por Linha - 2026"
.transported <- "Passageiros Transportados por Linha - 2026"

link_problems <- function(links, titles = names(links)) {
  env <- local_metro_import()
  out <- env$metro_resource_links(
    portal_page(links, titles),
    .portal_url,
    "demanda"
  )
  stats::setNames(out$problem, out$title)
}

test_that("METRO pairs titles with relative and absolute resource links", {
  env <- local_metro_import()
  markup <- sub(
    "/sites/default/files/transportados.csv",
    "https://transparencia.metrosp.com.br/transportados.csv",
    portal_page(c(
      Entrada = "entradas.csv",
      Transportados = "transportados.csv"
    )),
    fixed = TRUE
  )

  links <- env$metro_resource_links(markup, .portal_url, "demanda")
  expect_identical(links$title, c("Entrada", "Transportados"))
  expect_identical(
    links$url,
    c(
      "https://transparencia.metrosp.com.br/sites/default/files/entradas.csv",
      "https://transparencia.metrosp.com.br/transportados.csv"
    )
  )
  expect_true(all(is.na(links$problem)))

  env$.min_expected_links[["demanda"]] <- 3L
  expect_error(
    env$metro_resource_links(markup, .portal_url, "demanda"),
    "Found only 2"
  )
})

test_that("a CSV shared by two resources belongs to the one its name matches", {
  links <- stats::setNames(
    rep("Entrada de Passageiros por Linha  - 2026_9.csv", 2),
    c(.entries, .transported)
  )

  # The listing order is not evidence.
  for (order in list(1:2, 2:1)) {
    problem <- link_problems(links[order])
    expect_true(is.na(problem[[.entries]]))
    expect_match(problem[[.transported]], "Entrada de Passageiros por Linha")
  }
})

test_that("a CSV whose owner is unclear is refused for every resource", {
  shared <- stats::setNames(rep("2026_9.csv", 2), c(.entries, .transported))
  expect_false(anyNA(link_problems(shared)))

  # Two different files under one title leave no way to choose.
  twice <- stats::setNames(
    paste0("Entrada de Passageiros por Linha - 2026", c("_8.csv", "_9.csv")),
    c(.entries, .entries)
  )
  expect_false(anyNA(link_problems(twice)))

  # The same resource listed twice is not a conflict.
  twice[] <- twice[[1]]
  expect_identical(unname(link_problems(twice)), NA_character_)
})

test_that("a resource without a title or a download link is refused alone", {
  links <- c(
    "Entrada de Passageiros por Linha - 2026_9.csv",
    "Passageiros Transportados por Linha - 2026_9.csv"
  )
  untitled <- link_problems(links, c(.entries, NA))
  expect_identical(is.na(unname(untitled)), c(TRUE, FALSE))

  unlinked <- link_problems(c(links[[1]], NA), c(.entries, .transported))
  expect_identical(is.na(unname(unlinked)), c(TRUE, FALSE))

  # The PDF and the CSV share a title, so a missing PDF link blocks no table.
  page <- portal_page(c(NA, links), c(.entries, .entries, .transported))
  env <- local_metro_import(page)
  expect_length(
    env$download_metro("demanda", raw_dir = withr::local_tempdir()),
    0L
  )
})

# METRO downloads --------------------------------------------------------------

test_that("a wrong link blocks the table of its resource and no other", {
  files <- c(
    "Entrada de Passageiros por Linha - 2026_9.csv",
    "Entrada de Passageiros por Linha - 2026_9.csv",
    "Passageiros Transportados por Linha - 2025_8.csv",
    "Indicadores - 2026_8.pdf"
  )
  titles <- c(
    .entries,
    .transported,
    "Passageiros Transportados por Linha - 2025",
    "Indicadores - 2026"
  )
  env <- local_metro_import(portal_page(files, titles))
  raw_dir <- withr::local_tempdir()

  blocked <- env$download_metro("demanda", raw_dir = raw_dir)

  expect_named(blocked, "transport")
  expect_match(blocked, .transported)
  expect_identical(
    list.files(file.path(raw_dir, "csv")),
    "entrada_de_passageiros_por_linha_2026.csv"
  )
})

test_that("a failed download blocks its table, and a failed PDF blocks none", {
  files <- c(
    "Passageiros Transportados por Linha - 2025_9.csv",
    "Entrada de Passageiros por Linha - 2026_9.csv",
    "Passageiros Transportados por Linha - 2026_9.csv",
    "Indicadores - 2026_8.pdf",
    "Oferta - 2026_8.pdf"
  )
  titles <- sub("_9|_8", "", sub("\\.(csv|pdf)$", "", files))
  env <- local_metro_import(
    portal_page(files, titles),
    broken = "Transportados|Indicadores"
  )
  raw_dir <- withr::local_tempdir()

  blocked <- env$download_metro("demanda", raw_dir = raw_dir)

  expect_named(blocked, "transport")
  expect_match(blocked, "cannot open URL")
  expect_identical(
    list.files(file.path(raw_dir, "csv")),
    "entrada_de_passageiros_por_linha_2026.csv"
  )
  # Neither a blocked table nor the other files are worth more failed requests.
  expect_identical(sum(grepl("Transportados", env$fetched)), 1L)
  expect_identical(sum(grepl("pdf$", env$fetched)), 1L)
})

# METRO tables -----------------------------------------------------------------

annual_file <- function(path, title, value = 1) {
  months <- c(
    "Jan",
    "Fev",
    "Mar",
    "Abr",
    "Mai",
    "Jun",
    "Jul",
    "Ago",
    "Set",
    "Out",
    "Nov",
    "Dez"
  )
  lines <- c(
    "INFORMA\u00c7\u00d5ES SOBRE A DEMANDA - 2026;;;",
    title,
    "LINHA 1-AZUL",
    "M\u00eas;Total;MDU;MSA;MDO;MAX",
    paste0(months, strrep(paste0(";", value), 5))
  )
  con <- file(path, open = "wb")
  on.exit(close(con))
  writeLines(iconv(lines, "UTF-8", "latin1"), con, useBytes = TRUE)
}

# Committed tables that hold one value, and a raw file for each passenger table.
# The other three tables are rebuilt with the value 2.
local_metro_tables <- function(frame = parent.frame()) {
  env <- local_metro_import()
  env$proc_dir <- withr::local_tempdir(.local_envir = frame)
  env$raw <- withr::local_tempdir(.local_envir = frame)
  committed <- data.frame(
    date = as.Date("2026-01-01"),
    line_number = 1L,
    station_name = "Jabaquara",
    value = 1
  )
  for (file in env$.current_csv_names) {
    readr::write_csv(committed, file.path(env$proc_dir, file))
  }

  env$get_available_years <- function(variable, ...) 2026L
  env$get_path_csv <- function(year, variable, ...) {
    file.path(env$raw, paste0(variable, ".csv"))
  }
  annual_file(
    env$get_path_csv(2026, "entrance"),
    "Entrada de Passageiros por Linha"
  )
  annual_file(
    env$get_path_csv(2026, "transport"),
    "Passageiros Transportados por Linha"
  )
  rebuilt <- function(...) transform(committed, value = 2)
  env$build_stn_avg_current <- rebuilt
  env$build_stn_daily_current <- rebuilt
  env$build_service_current <- rebuilt
  env
}

# Names of the committed tables that a refresh rewrote.
rewritten <- function(env, refresh) {
  paths <- stats::setNames(
    file.path(env$proc_dir, env$.current_csv_names),
    names(env$.current_csv_names)
  )
  before <- tools::md5sum(paths)
  refresh()
  names(paths)[tools::md5sum(paths) != before]
}

test_that("every METRO table is refreshed when nothing is wrong", {
  env <- local_metro_tables()
  changed <- rewritten(env, \() {
    expect_length(env$refresh_metro_current(proc_dir = env$proc_dir), 0L)
  })
  expect_setequal(changed, names(env$.current_csv_names))
})

test_that("a file with the wrong content blocks its table only", {
  env <- local_metro_tables()
  # What the portal serves as the transported table.
  annual_file(
    env$get_path_csv(2026, "transport"),
    "Entrada de Passageiros por Linha"
  )

  changed <- rewritten(env, \() {
    blocked <<- env$refresh_metro_current(proc_dir = env$proc_dir)
  })
  expect_setequal(changed, setdiff(names(env$.current_csv_names), "transport"))
  expect_named(blocked, "transport")
  expect_match(blocked, "does not hold the expected table")

  # The table recovers by itself once the file is right.
  annual_file(
    env$get_path_csv(2026, "transport"),
    "Passageiros Transportados por Linha"
  )
  expect_identical(
    rewritten(env, \() env$refresh_metro_current(proc_dir = env$proc_dir)),
    "transport"
  )
})

test_that("a blocked table is not rebuilt from files left on disk", {
  env <- local_metro_tables()
  changed <- rewritten(env, \() {
    blocked <<- env$refresh_metro_current(
      c(transport = "wrong link"),
      proc_dir = env$proc_dir
    )
  })
  expect_false("transport" %in% changed)
  expect_identical(blocked, c(transport = "wrong link"))
})

test_that("a table that would lose committed values is blocked", {
  env <- local_metro_tables()
  path <- file.path(env$proc_dir, env$.current_csv_names[["service"]])
  committed <- readr::read_csv(path, show_col_types = FALSE)
  committed <- rbind(
    committed,
    transform(committed, date = as.Date("2026-02-01"))
  )
  readr::write_csv(committed, path)

  changed <- rewritten(env, \() {
    blocked <<- env$refresh_metro_current(proc_dir = env$proc_dir)
  })
  expect_named(blocked, "service")
  expect_match(blocked, "2026-02-01")
  expect_false("service" %in% changed)

  withr::local_envvar(METROSP_ALLOW_REMOVALS = "true")
  expect_length(env$refresh_metro_current(proc_dir = env$proc_dir), 0L)
})

test_that("losing one station blocks its table, and a renamed station does not", {
  env <- local_metro_tables()
  stations <- data.frame(
    date = as.Date("2026-01-01"),
    line_number = 1L,
    station_name = c("Jabaquara", "Penha"),
    avg_passenger = 1
  )
  path <- file.path(env$proc_dir, env$.current_csv_names[["stations"]])
  readr::write_csv(stations, path)

  env$build_stn_avg_current <- \() stations[2, ]
  blocked <- env$refresh_metro_current(proc_dir = env$proc_dir)
  expect_named(blocked, "stations")
  expect_match(blocked, "drops committed data")

  # Two names of one station would stop the build of every table.
  env$build_stn_avg_current <- \() {
    rbind(
      stations,
      transform(stations[2, ], station_name = "Penha-Lojas Besni")
    )
  }
  blocked <- env$refresh_metro_current(proc_dir = env$proc_dir)
  expect_named(blocked, "stations")
  expect_match(blocked, "more than one value")

  # A name the dimension does not know would stop the build of every table.
  env$build_stn_avg_current <- \() {
    transform(stations, station_name = c("Jabaquara", "Nova"))
  }
  blocked <- env$refresh_metro_current(proc_dir = env$proc_dir)
  expect_named(blocked, "stations")
  expect_match(blocked, "Nova")

  env$build_stn_avg_current <- \() {
    transform(stations, station_name = c("Jabaquara", "Penha-Lojas Besni"))
  }
  expect_length(env$refresh_metro_current(proc_dir = env$proc_dir), 0L)
})

test_that("the refresh fails when no METRO table can be updated", {
  env <- local_metro_tables()
  env$download_metro <- function(dataset) stop("bad {page}")
  report <- file.path(env$proc_dir, "blocked.txt")
  changed <- rewritten(env, \() {
    expect_error(
      env$refresh_metro(proc_dir = env$proc_dir, report_path = report),
      "bad {page}",
      fixed = TRUE
    )
  })
  expect_length(changed, 0L)
  # The tracking issue still gets the reasons.
  expect_length(readLines(report), length(env$.current_csv_names))
})

test_that("one portal page failing blocks the tables it feeds", {
  env <- local_metro_tables()
  env$download_metro <- function(dataset) {
    if (dataset == "oferta") stop("HTTP 503") else character(0)
  }
  report <- file.path(env$proc_dir, "blocked.txt")
  changed <- rewritten(env, \() {
    env$refresh_metro(proc_dir = env$proc_dir, report_path = report)
  })
  expect_setequal(changed, setdiff(names(env$.current_csv_names), "service"))
  # The run reports tables under the names users read them by.
  expect_match(readLines(report), "^line_service_monthly: .*HTTP 503")
})

test_that("a clean refresh leaves no report of blocked tables", {
  env <- local_metro_tables()
  env$download_metro <- function(dataset) character(0)
  report <- file.path(env$proc_dir, "blocked.txt")
  writeLines("line_service_monthly: last week", report)

  env$refresh_metro(proc_dir = env$proc_dir, report_path = report)
  expect_false(file.exists(report))
})

# Refresh script ---------------------------------------------------------------

test_that("refresh builds only after METRO succeeds and keeps the Dataverse baseline", {
  ci_dir <- test_path("..", "..", "data-raw", "ci")
  skip_if_not(dir.exists(ci_dir), "data-raw pipeline code not available")
  skip_if(.Platform$OS.type == "windows", "Ubuntu workflow uses Bash")
  skip_if(Sys.which("git") == "" || Sys.which("bash") == "")

  script <- normalizePath(file.path(ci_dir, "ci_refresh.sh"), mustWork = TRUE)
  processed <- "data-raw/outputs/processed"
  dataverse <- file.path(
    processed,
    "metro_sp_passengers_entrance_lines_4_5.csv"
  )
  metro <- file.path(processed, "metro_sp_passengers_entrance_current.csv")
  infrastructure <- file.path(processed, "metro_sp_infrastructure.csv")
  report <- "data-raw/outputs/metro-blocked.txt"

  for (scenario in c(
    "both-ok",
    "dataverse-down",
    "metro-down",
    "both-down",
    "metro-partial",
    "dataverse-metro-partial",
    "infrastructure-down",
    "dataverse-infrastructure-down",
    "build-error",
    "dirty"
  )) {
    repo <- withr::local_tempdir()
    withr::local_dir(repo)
    dir.create(processed, recursive = TRUE)
    for (path in c(dataverse, metro, infrastructure)) {
      writeLines("last valid", path)
    }
    expect_identical(system2("git", c("init", "--quiet")), 0L)
    expect_identical(
      system2("git", c("add", dataverse, metro, infrastructure)),
      0L
    )
    expect_identical(
      system2(
        "git",
        c(
          "-c",
          "user.name=Test",
          "-c",
          "user.email=test@example.org",
          "-c",
          "commit.gpgsign=false",
          "commit",
          "--quiet",
          "-m",
          "baseline"
        )
      ),
      0L
    )

    if (scenario == "dirty") {
      writeLines("uncommitted edits", dataverse)
    }

    writeLines(
      c(
        "#!/usr/bin/env bash",
        "set -eu",
        'echo "$METROSP_DATAVERSE/$METROSP_DOWNLOAD/$METROSP_INFRASTRUCTURE/$METROSP_FREEZE" >> calls',
        'if [[ "$METROSP_DATAVERSE" == true ]]; then',
        "  [[ $2 == 'targets::tar_make(names = \"dataverse_refresh\")' ]]",
        sprintf("  echo candidate > %s", dataverse),
        '  [[ "$SCENARIO" != dataverse-* && "$SCENARIO" != both-down ]]',
        'elif [[ "$METROSP_DOWNLOAD" == true ]]; then',
        "  [[ $2 == 'targets::tar_make(names = \"metro_current_refresh\")' ]]",
        sprintf("  echo candidate > %s", metro),
        '  if [[ "$SCENARIO" == *metro-partial || "$SCENARIO" == metro-down ]]; then',
        sprintf("    echo 'line_transported_monthly: wrong link' > %s", report),
        "  fi",
        '  [[ "$SCENARIO" != metro-down && "$SCENARIO" != both-down ]]',
        'elif [[ "$METROSP_INFRASTRUCTURE" == true ]]; then',
        "  [[ $2 == 'targets::tar_make(names = \"infrastructure_refresh\")' ]]",
        sprintf("  echo candidate > %s", infrastructure),
        '  [[ "$SCENARIO" != *infrastructure-down ]]',
        'else',
        "  [[ $2 == 'targets::tar_make()' ]]",
        '  [[ "$SCENARIO" != build-error ]]',
        '  echo passed > build',
        'fi'
      ),
      "Rscript"
    )
    Sys.chmod("Rscript", "0755")
    writeLines(character(), "github-env")
    output <- suppressWarnings(system2(
      "bash",
      shQuote(script),
      stdout = TRUE,
      stderr = TRUE,
      env = c(
        paste0("PATH=", shQuote(paste(repo, Sys.getenv("PATH"), sep = ":"))),
        paste0("SCENARIO=", scenario),
        "METROSP_FREEZE=true",
        "GITHUB_ENV=github-env"
      )
    ))

    if (scenario == "dirty") {
      expect_identical(attr(output, "status"), 1L)
      expect_match(
        paste(output, collapse = "\n"),
        "Processed inputs already contain edits"
      )
      expect_false(file.exists("calls"))
      expect_identical(readLines(dataverse), "uncommitted edits")
      next
    }
    expected_calls <- c("true/false/false/false", "false/true/false/false")
    if (!scenario %in% c("metro-down", "both-down")) {
      expected_calls <- c(
        expected_calls,
        "false/false/true/false",
        "false/false/false/false"
      )
    }
    expect_identical(readLines("calls"), expected_calls)
    expect_identical(
      is.null(attr(output, "status")),
      !scenario %in% c("metro-down", "both-down", "build-error")
    )
    expect_identical(
      file.exists("build"),
      !scenario %in% c("metro-down", "both-down", "build-error")
    )
    expect_identical(
      readLines(dataverse),
      if (grepl("^dataverse|^both-down", scenario)) {
        "last valid"
      } else {
        "candidate"
      }
    )
    if (grepl("^dataverse|^both-down", scenario)) {
      expect_match(
        paste(output, collapse = "\n"),
        "Dataverse source refresh failed"
      )
    }
    if (scenario %in% c("metro-down", "both-down")) {
      expect_match(
        paste(output, collapse = "\n"),
        "METRO source refresh failed"
      )
      expect_identical(readLines(metro), "last valid")
    }
    if (grepl("infrastructure-down", scenario)) {
      expect_identical(readLines(infrastructure), "last valid")
    }
    if (scenario == "build-error") {
      expect_match(paste(output, collapse = "\n"), "Offline build failed")
    }
    flags <- readLines("github-env")
    expect_identical(
      "METROSP_DATAVERSE_FAILED=true" %in% flags,
      grepl("^dataverse|^both-down", scenario)
    )
    expect_identical(
      "METROSP_METRO_FAILED=true" %in% flags,
      scenario %in% c("metro-down", "both-down")
    )
    expect_identical(
      "METROSP_INFRASTRUCTURE_FAILED=true" %in% flags,
      grepl("infrastructure-down", scenario)
    )
    expect_identical(
      "METROSP_METRO_BLOCKED=line_transported_monthly: wrong link" %in% flags,
      grepl("metro-partial|^metro-down", scenario)
    )
    if (grepl("metro-partial", scenario)) {
      expect_match(
        paste(output, collapse = "\n"),
        "::warning::.*line_transported_monthly: wrong link"
      )
    }
    # The refresh PR names every source that kept its committed data.
    partial <- grep("^METROSP_PARTIAL_REFRESH=", flags, value = TRUE)
    kept <- c(
      Dataverse = grepl("^dataverse", scenario),
      infrastructure = grepl("infrastructure-down", scenario),
      line_transported_monthly = grepl("metro-partial", scenario)
    )
    expect_length(partial, as.integer(any(kept)))
    for (source in names(kept)) {
      expect_identical(any(grepl(source, partial)), kept[[source]])
    }
  }
})

test_that("a blocked METRO page reports its HTTP status", {
  env <- local_metro_import()
  local_mocked_bindings(
    GET = function(url, ...) {
      structure(list(url = url, status_code = 403L), class = "response")
    },
    .package = "httr"
  )

  expect_error(env$download_metro("demanda"), "HTTP 403")
})
