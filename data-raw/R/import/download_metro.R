# download_metro.R
# -----------------------------------------------------------------------------
# download_metro() scrapes the METRO SP transparency portal and downloads new
# raw files into data-raw/metro_sp/metro/ (gitignored, ~46MB). It re-downloads
# the latest year in place (the portal updates it as new months are published)
# and skips already-present older files; force_all = TRUE re-fetches every year.
# Side-effecting; gated by METROSP_DOWNLOAD in _targets.R. Returns the raw csv
# directory path.
#
# Hardened for unattended use: the scrape aborts if the portal yields
# implausibly few links (a layout change must fail the run, not quietly serve
# stale data), and every network call retries with backoff.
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

# The portal serves one title and download per resource, plus a bulk download.
# `html` is anything read_html() accepts: an httr response or literal markup.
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
  titles <- titles[!bulk]
  urls <- xml2::url_absolute(links, url)
  if (
    any(is.na(titles) | !nzchar(trimws(titles))) ||
      any(is.na(links) | !nzchar(trimws(links)) | !startsWith(urls, "https://"))
  ) {
    cli::cli_abort(
      "METRO portal at {.url {url}} has a resource without a title or HTTPS download URL."
    )
  }

  n_links <- length(urls)
  min_links <- .min_expected_links[[dataset]]
  if (n_links < min_links) {
    cli::cli_abort(c(
      "Found only {n_links} download link{?s} on the METRO portal
       (expected at least {min_links}).",
      "i" = "Check the resource listing at {.url {url}}."
    ))
  }

  shared <- endsWith(urls, ".csv") &
    (duplicated(urls) | duplicated(urls, fromLast = TRUE))
  if (any(shared)) {
    conflicting_titles <- paste(titles[shared], collapse = "; ")
    cli::cli_abort(c(
      "METRO portal at {.url {url}} lists the same CSV for multiple resources.",
      "x" = "{conflicting_titles}"
    ))
  }

  return(tibble(url = urls, title = titles))
}

#' @param dataset Portal dataset slug: `"demanda"` or `"oferta"`. Both pages
#'   share one layout and their files land in the same raw directories.
#' @param force_all Re-download every file, including older years already on
#'   disk. METRO restates already-published years (the 2026-07-29 batch revised
#'   "Demanda - 2016"), and the default incremental logic below would never
#'   notice. CI starts from an empty gitignored raw dir so it always fetches
#'   everything; set this to get the same guarantee locally.
download_metro <- function(
  dataset = c("demanda", "oferta"),
  force_all = FALSE
) {
  dataset <- match.arg(dataset)
  url <- paste0("https://transparencia.metrosp.com.br/dataset/", dataset)

  # Large yearly CSVs regularly exceed the 60s default.
  old_timeout <- getOption("timeout")
  options(timeout = max(600, old_timeout))
  on.exit(options(timeout = old_timeout), add = TRUE)

  # httr keeps the HTTP status in the error; read_html(url) reports every
  # failure as "cannot open the connection".
  response <- with_retry(
    httr::stop_for_status(httr::GET(url)),
    what = paste("METRO portal fetch for", url)
  )
  params <- metro_resource_links(response, url, dataset)

  fld <- here::here("data-raw/metro_sp/metro")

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
        type_file == ".zip" ~ here::here(fld, paste0(name_file, ".zip")),
        type_file == ".csv" ~ here::here(fld, "csv", paste0(name_file, ".csv")),
        type_file == ".pdf" ~ here::here(fld, "pdf", paste0(name_file, ".pdf")),
        .default = NA_character_
      )
    )

  fs::dir_create(c(fld, here::here(fld, "csv"), here::here(fld, "pdf")))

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
    for (i in seq_len(nrow(to_download))) {
      with_retry(
        download.file(
          to_download$url[[i]],
          destfile = to_download$dest_path[[i]],
          quiet = TRUE
        ),
        what = "Download of {.file {basename(to_download$dest_path[[i]])}}"
      )
      # Politeness delay between requests to the transparency portal.
      Sys.sleep(2)
      cli::cli_progress_update()
    }
    cli::cli_progress_done()
    cli::cli_alert_success("Downloaded {nrow(to_download)} file{?s}.")
  } else {
    cli::cli_alert_success("All files are up to date.")
  }

  invisible(here::here(fld, "csv"))
}
