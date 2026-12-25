test_that("METRO pairs titles with relative and absolute resource links", {
  script <- test_path("..", "..", "data-raw", "R", "import", "download_metro.R")
  skip_if_not(file.exists(script), "data-raw pipeline code not available")
  skip_if_not_installed("rvest")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(script, env))
  env$.min_expected_links[["demanda"]] <- 2L
  url <- "https://transparencia.metrosp.com.br/dataset/demanda"
  markup <- paste0(
    "<div id='data-and-resources'><div><div><ul>",
    "<li><div><a title='Entrada'></a><span>",
    "<a href='/sites/default/files/entradas.csv'>Baixar</a></span></div></li>",
    "<li><div><span><a href='/node/143/dataset/download'>Download All</a>",
    "</span></div></li>",
    "<li><div><a title='Transportados'></a><span>",
    "<a href='https://transparencia.metrosp.com.br/transportados.csv'>Baixar</a>",
    "</span></div></li></ul></div></div></div>"
  )

  links <- env$metro_resource_links(markup, url, "demanda")
  expect_identical(links$title, c("Entrada", "Transportados"))
  expect_identical(
    links$url,
    c(
      "https://transparencia.metrosp.com.br/sites/default/files/entradas.csv",
      "https://transparencia.metrosp.com.br/transportados.csv"
    )
  )

  env$.min_expected_links[["demanda"]] <- 3L
  expect_error(env$metro_resource_links(markup, url, "demanda"), "Found only 2")
})

test_that("METRO rejects missing pairs and CSV URLs shared by different resources", {
  script <- test_path("..", "..", "data-raw", "R", "import", "download_metro.R")
  skip_if_not(file.exists(script), "data-raw pipeline code not available")
  skip_if_not_installed("rvest")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(script, env))
  env$.min_expected_links[["demanda"]] <- 2L
  url <- "https://transparencia.metrosp.com.br/dataset/demanda"
  markup <- paste0(
    "<div id='data-and-resources'><div><div><ul>",
    "<li><div><a title='Entrada'></a><span>",
    "<a href='/sites/default/files/entradas.csv'>Baixar</a></span></div></li>",
    "<li><div><a title='Transportados'></a><span>",
    "<a href='https://transparencia.metrosp.com.br/sites/default/files/entradas.csv'>",
    "Baixar</a></span></div></li></ul></div></div></div>"
  )

  expect_error(
    env$metro_resource_links(markup, url, "demanda"),
    "Entrada; Transportados"
  )
  broken <- sub(" title='Transportados'", "", markup)
  expect_error(
    env$metro_resource_links(broken, url, "demanda"),
    "without a title"
  )
})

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

  for (scenario in c(
    "both-ok",
    "dataverse-down",
    "metro-down",
    "both-down",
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
    # The refresh PR names every source that kept its committed data.
    partial <- grep("^METROSP_PARTIAL_REFRESH=", flags, value = TRUE)
    kept <- c(
      Dataverse = grepl("^dataverse", scenario),
      infrastructure = grepl("infrastructure-down", scenario)
    )
    expect_length(partial, as.integer(any(kept)))
    for (source in names(kept)) {
      expect_identical(any(grepl(source, partial)), kept[[source]])
    }
  }
})

test_that("a blocked METRO page reports its HTTP status", {
  script <- test_path("..", "..", "data-raw", "R", "import", "download_metro.R")
  skip_if_not(file.exists(script), "data-raw pipeline code not available")
  skip_if_not_installed("rvest")
  skip_if_not_installed("httr")

  env <- new.env(parent = globalenv())
  suppressWarnings(sys.source(script, env))
  env$with_retry <- function(expr, ...) expr
  local_mocked_bindings(
    GET = function(url, ...) {
      structure(list(url = url, status_code = 403L), class = "response")
    },
    .package = "httr"
  )

  expect_error(env$download_metro("demanda"), "HTTP 403")
})
