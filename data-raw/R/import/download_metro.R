# download_metro.R
# -----------------------------------------------------------------------------
# download_metro() scrapes the METRO SP transparency portal and downloads new
# raw files into data-raw/metro_sp/metro/ (gitignored, ~46MB). It re-downloads
# the latest year in place (the portal updates it as new months are published)
# and skips already-present older files; force_all = TRUE re-fetches every year.
# Side-effecting; gated by METROSP_DOWNLOAD in _targets.R. Returns the tables
# that must not be rebuilt, with the reason for each.
#
# Hardened for unattended use: the scrape aborts if the portal yields
# implausibly few links (a layout change must fail, not quietly serve stale
# data), and every network call retries with backoff. A bad link or a failed
# download blocks only the table it feeds.
#
# Refactored from the former standalone downloader.
# -----------------------------------------------------------------------------

library(dplyr, warn.conflicts = FALSE)
library(stringr)

str_simplify <- function(x) {
  y <- stringi::stri_trans_general(x, id = "latin-ascii")
  y <- stringr::str_replace_all(y, " ", "_")
  y <- stringr::str_to_lower(y)
  return(y)
}

# Minimum plausible number of resource links per portal dataset. `demanda` has
# carried 28+ files for years and `oferta` 12 (a CSV and a PDF per year from
# 2021); anything near zero means the page markup moved, not that METRO
# deleted its data.
.min_expected_links <- c(demanda = 20L, oferta = 10L)

#' Comparable form of a resource title or file name: no accents, punctuation,
#' extension or "_9" version suffix.
resource_key <- function(x) {
  x |>
    str_remove("\\.[A-Za-z]{3}$") |>
    str_remove("_\\d+$") |>
    str_simplify() |>
    str_replace_all("[^a-z0-9]+", "_")
}

#' Table a resource feeds, as a name of .csv_var_pattern, or NA.
resource_table <- function(key) {
  table <- rep(NA_character_, length(key))
  for (variable in names(.csv_var_pattern)) {
    table[str_detect(key, .csv_var_pattern[[variable]])] <- variable
  }
  return(table)
}

fetch_portal_page <- function(url) {
  # httr keeps the HTTP status in the error; read_html(url) reports every
  # failure as "cannot open the connection".
  with_retry(
    httr::stop_for_status(httr::GET(url)),
    what = paste("METRO portal fetch for", url)
  )
}

#' List the resources of a portal page, one row each.
#'
#' The portal serves one title and download per resource, plus a bulk download.
#' `problem` says why a resource cannot be used and is NA for a good one.
#' `table` is the table the resource feeds, NA for the PDF and zip files.
#'
#' The portal has linked one table's CSV under another table's title. Such a
#' file belongs to the resource whose title matches the file name, whatever the
#' listing order. check_metro_file() then has to agree when the file is read, so
#' a file whose name and content disagree feeds no table.
#'
#' @param html Anything read_html() accepts: an httr response or literal markup.
metro_resource_links <- function(html, url, dataset) {
  resources <- rvest::html_elements(
    rvest::read_html(html),
    xpath = "//*[@id='data-and-resources']/div/div/ul/li/div"
  )
  links <- resources |>
    rvest::html_element(xpath = "./span/a") |>
    rvest::html_attr("href")
  titles <- resources |>
    rvest::html_element(xpath = "./a") |>
    rvest::html_attr("title")

  bulk <- grepl("/node/[0-9]+/dataset/download/?$", links) & is.na(titles)
  links <- links[!bulk]
  titles <- str_squish(titles[!bulk])
  urls <- xml2::url_absolute(links, url)
  # url_absolute() resolves a missing link to the page itself.
  has_url <- !is.na(links) &
    nzchar(trimws(links)) &
    startsWith(urls, "https://") %in% TRUE
  has_title <- !is.na(titles) & nzchar(titles)

  n_links <- sum(has_url)
  min_links <- .min_expected_links[[dataset]]
  if (n_links < min_links) {
    cli::cli_abort(c(
      "Found only {n_links} download link{?s} on the METRO portal
       (expected at least {min_links}).",
      "i" = "Check the resource listing at {.url {url}}."
    ))
  }
  if (any(!has_url & !has_title)) {
    cli::cli_abort(
      "METRO portal at {.url {url}} has a resource without a title or HTTPS download URL."
    )
  }

  file <- rep(NA_character_, length(urls))
  file[has_url] <- vapply(
    basename(urls[has_url]),
    utils::URLdecode,
    character(1),
    USE.NAMES = FALSE
  )
  out <- tibble(
    url = if_else(has_url, urls, NA_character_),
    title = if_else(has_title, titles, file),
    file = str_squish(file),
    problem = case_when(
      !has_url ~ "has no HTTPS download link",
      !has_title ~ "has no title"
    )
  ) |>
    distinct() |>
    mutate(
      key = resource_key(title),
      # Anything that is not clearly a PDF or a zip may be a table.
      is_csv = is.na(url) | !str_detect(url, "\\.(pdf|zip)$"),
      table = if_else(is_csv, resource_table(key), NA_character_)
    ) |>
    mutate(
      n_titles = n_distinct(key),
      .by = url
    ) |>
    mutate(
      n_files = n_distinct(url, na.rm = TRUE),
      .by = c(key, is_csv)
    ) |>
    mutate(
      problem = case_when(
        !is.na(problem) | !is_csv ~ problem,
        n_files > 1 ~ "links to more than one CSV",
        n_titles > 1 & key != resource_key(file) ~
          paste0("links to another resource's file, \"", file, "\"")
      ),
      # The CSV and the PDF share a title. If the CSV has a link, the resource
      # without one is the PDF.
      table = if_else(is.na(url) & n_files > 0, NA_character_, table)
    ) |>
    select(url, title, table, problem)

  return(out)
}

#' @param dataset Portal dataset slug: `"demanda"` or `"oferta"`. Both pages
#'   share one layout and their files land in the same raw directories.
#' @param force_all Re-download every file, including older years already on
#'   disk. METRO restates already-published years (the 2026-07-29 batch revised
#'   "Demanda - 2016"), and the default incremental logic below would never
#'   notice. CI starts from an empty gitignored raw dir so it always fetches
#'   everything; set this to get the same guarantee locally.
#' @return Invisibly, the reason each blocked table cannot be rebuilt, named by
#'   table as in `.csv_var_pattern`. Empty when every file arrived.
download_metro <- function(
  dataset = c("demanda", "oferta"),
  force_all = FALSE,
  raw_dir = here::here("data-raw/metro_sp/metro")
) {
  dataset <- match.arg(dataset)
  url <- paste0("https://transparencia.metrosp.com.br/dataset/", dataset)

  # Large yearly CSVs regularly exceed the 60s default.
  old_timeout <- getOption("timeout")
  options(timeout = max(600, old_timeout))
  on.exit(options(timeout = old_timeout), add = TRUE)

  resources <- metro_resource_links(fetch_portal_page(url), url, dataset)
  refused <- filter(resources, !is.na(problem))
  blocked <- character(0)
  for (i in seq_len(nrow(refused))) {
    reason <- paste0("\"", refused$title[[i]], "\" ", refused$problem[[i]])
    cli::cli_alert_warning("METRO portal: {reason}.")
    blocked <- block_table(blocked, refused$table[[i]], reason)
  }

  params <- filter(resources, is.na(problem))

  params <- params |>
    mutate(
      name_file = str_remove_all(title, " -"),
      name_file = str_simplify(name_file),
      name_file = str_remove_all(name_file, "/"),
      type_file = str_extract(url, "\\.[a-z]{3}$"),
      year = as.numeric(str_extract(url, "(?<=20)[0-9]{4}")),
      year = if_else(
        is.na(year),
        as.numeric(str_extract(name_file, "[0-9]{4}")),
        year
      ),
      dest_path = case_when(
        type_file == ".zip" ~ file.path(raw_dir, paste0(name_file, ".zip")),
        type_file == ".csv" ~ file.path(
          raw_dir,
          "csv",
          paste0(name_file, ".csv")
        ),
        type_file == ".pdf" ~ file.path(
          raw_dir,
          "pdf",
          paste0(name_file, ".pdf")
        ),
        .default = NA_character_
      )
    )

  fs::dir_create(file.path(raw_dir, c("csv", "pdf")))

  # Always re-download files from the most recent year (updated in-place);
  # force_all extends that to every year, for restatements of older data.
  max_year <- max(params$year, na.rm = TRUE)

  params <- params |>
    mutate(
      file_exists = if (force_all) {
        FALSE
      } else {
        fs::file_exists(dest_path) & year != max_year
      }
    )

  to_download <- params |>
    filter(!file_exists) |>
    arrange(year)

  if (nrow(to_download) > 0) {
    cli::cli_progress_bar("Downloading", total = nrow(to_download))
    n_done <- 0L
    other_failed <- FALSE
    for (i in seq_len(nrow(to_download))) {
      table <- to_download$table[[i]]
      # Each failure can take minutes of retries, so do not ask for more files
      # of a blocked table, or for more PDF and zip files, which no table reads.
      if (table %in% names(blocked) || (is.na(table) && other_failed)) {
        next
      }
      failure <- tryCatch(
        {
          with_retry(
            download.file(
              to_download$url[[i]],
              destfile = to_download$dest_path[[i]],
              quiet = TRUE
            ),
            what = "Download of {.file {basename(to_download$dest_path[[i]])}}"
          )
          NULL
        },
        error = error_text
      )
      if (is.null(failure)) {
        n_done <- n_done + 1L
      } else {
        reason <- paste0("\"", to_download$title[[i]], "\": ", failure)
        cli::cli_alert_warning("METRO download failed: {reason}")
        blocked <- block_table(blocked, table, reason)
        other_failed <- other_failed || is.na(table)
      }
      # Politeness delay between requests to the transparency portal.
      Sys.sleep(2)
      cli::cli_progress_update()
    }
    cli::cli_progress_done()
    cli::cli_alert_success("Downloaded {n_done} file{?s}.")
  } else {
    cli::cli_alert_success("All files are up to date.")
  }

  return(invisible(blocked))
}

#' Record why a table cannot be rebuilt, keeping the first reason. Resources
#' that feed no table (NA) block nothing.
block_table <- function(blocked, table, reason) {
  if (!is.na(table) && !table %in% names(blocked)) {
    blocked[[table]] <- reason
  }
  return(blocked)
}

#' One-line text of the error at the root of a condition.
error_text <- function(e) {
  while (inherits(e$parent, "condition")) {
    e <- e$parent
  }
  text <- str_squish(cli::ansi_strip(conditionMessage(e)))
  return(str_remove(text, "\\.$"))
}
