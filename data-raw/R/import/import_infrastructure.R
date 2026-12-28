# Infrastructure snapshots from the METRO transparency portal ----

.infrastructure_months <- c(
  janeiro = 1L,
  fevereiro = 2L,
  março = 3L,
  abril = 4L,
  maio = 5L,
  junho = 6L,
  julho = 7L,
  agosto = 8L,
  setembro = 9L,
  outubro = 10L,
  novembro = 11L,
  dezembro = 12L
)

.infrastructure_page <- paste0(
  "https://transparencia.metrosp.com.br/dataset/",
  "infraestrutura-dados-de-linhas-e-esta%C3%A7%C3%B5es"
)

# Stop when the portal lists a monthly file the inventory does not have.
# `html` is anything read_html() accepts: an httr response or literal markup.
# shortcut: watch the dataset listing; expand to site search if monthly resources move to separate pages.
check_infrastructure_links <- function(html, inventory) {
  resources <- rvest::read_html(html) |>
    rvest::html_elements('div[property="dcat:Distribution"]')
  headings <- rvest::html_element(resources, "a.heading")
  titles <- rvest::html_attr(headings, "title")
  urls <- rvest::html_element(resources, "a.data-link") |>
    rvest::html_attr("href") |>
    xml2::url_absolute(.infrastructure_page)
  # The first three letters match both "Fevereiro" and "Fev".
  month_names <- paste0(
    "\\b(",
    paste(substr(names(.infrastructure_months), 1, 3), collapse = "|"),
    ")"
  )
  infrastructure <- grepl("^Infraestrutura", titles, ignore.case = TRUE)
  monthly <- infrastructure &
    grepl(month_names, titles, ignore.case = TRUE) &
    grepl("20[0-9]{2}", titles)
  csv <- grepl("\\.csv([?#]|$)", urls, ignore.case = TRUE)
  archive <- infrastructure & grepl("\\.zip([?#]|$)", urls, ignore.case = TRUE)
  if (!any(monthly & csv)) {
    cli::cli_abort("Infrastructure resource page has no monthly CSV links.")
  }
  unknown <- setdiff(urls[(monthly & csv) | archive], inventory$url)
  if (length(unknown)) {
    cli::cli_abort(
      "New monthly infrastructure source requires inventory review: {unknown}."
    )
  }
  return(invisible(TRUE))
}

read_infrastructure <- function(path, expected_date) {
  raw_lines <- readLines(path, encoding = "bytes", warn = FALSE)
  lines <- iconv(raw_lines, from = "UTF-8", to = "UTF-8", sub = NA)
  if (anyNA(lines)) {
    lines <- iconv(raw_lines, from = "CP1252", to = "UTF-8", sub = NA)
  }
  if (anyNA(lines)) {
    cli::cli_abort(
      "Infrastructure source has invalid text encoding: {.path {path}}."
    )
  }

  lines <- lines[nzchar(trimws(lines))]

  title_pattern <- paste0(
    "INFORMAÇÕES SOBRE O SISTEMA.*",
    "Situação em\\s+([^/;]+)/([0-9]{4})"
  )
  title <- grep(title_pattern, lines, ignore.case = TRUE, value = TRUE)
  if (length(title) != 1L) {
    cli::cli_abort(
      "Infrastructure source has no dated system title: {.path {path}}."
    )
  }
  match <- regmatches(
    title,
    regexec(title_pattern, title, ignore.case = TRUE)
  )[[1L]]
  month <- unname(.infrastructure_months[tolower(trimws(match[[2L]]))])
  if (is.na(month)) {
    cli::cli_abort(
      "Infrastructure source has an unknown month: {.path {path}}."
    )
  }
  date <- as.Date(sprintf("%s-%02d-01", match[[3L]], month))
  if (!identical(date, expected_date)) {
    cli::cli_abort(
      "Infrastructure source date does not match inventory date: {.path {path}}."
    )
  }

  fields <- strsplit(lines, ";", fixed = TRUE)
  header_rows <- which(vapply(
    fields,
    function(x) identical(trimws(x[[1L]]), "CARACTERÍSTICAS"),
    logical(1)
  ))
  if (length(header_rows) != 1L) {
    cli::cli_abort(
      "Infrastructure source has no unique line header: {.path {path}}."
    )
  }
  header <- trimws(fields[[header_rows]][-1L])
  header <- header[nzchar(header)]
  numbers <- suppressWarnings(as.integer(sub(
    "^Linha\\s*([0-9]+).*",
    "\\1",
    header
  )))
  valid <- grepl(
    "^Linha\\s*(1\\s*-\\s*Azul|2\\s*-\\s*Verde|3\\s*-\\s*Vermelha|5\\s*-\\s*Lilás|15\\s*-\\s*Prata)\\s*[¹²³⁴⁵0-9 ]*$",
    header
  ) |
    header == "Rede"
  if (
    !all(valid) ||
      !identical(
        numbers[!is.na(numbers)],
        c(1L, 2L, 3L, if (5L %in% numbers) 5L, 15L)
      ) ||
      tail(header, 1L) != "Rede"
  ) {
    cli::cli_abort(
      "Infrastructure source has unexpected line labels: {.path {path}}."
    )
  }

  labels <- trimws(vapply(fields, `[[`, character(1), 1L))
  station_rows <- which(grepl("^Estações¹?$", labels))
  extension_rows <- which(grepl(
    "^Extensão atual das linhas \\(Km\\)\\s*[²4]?$",
    labels
  ))
  if (length(station_rows) != 1L || length(extension_rows) != 1L) {
    cli::cli_abort(
      "Infrastructure source has unexpected metric labels: {.path {path}}."
    )
  }

  values <- lapply(
    c(stations = station_rows, extension_km = extension_rows),
    function(row) {
      cells <- trimws(fields[[row]][-1L])
      if (
        length(cells) != length(header) ||
          !all(grepl("^([0-9]+(\\.[0-9]{3})*(,[0-9]+)?|-)$", cells))
      ) {
        cli::cli_abort(
          "Infrastructure source has invalid numeric values: {.path {path}}."
        )
      }
      as_numeric_pt(cells)
    }
  )
  if (!5L %in% numbers) {
    network <- tail(values$extension_km, 1L)
    if (
      !anyNA(values$extension_km) &&
        abs(sum(head(values$extension_km, -1L)) - network) > 0.2
    ) {
      cli::cli_abort(
        "Infrastructure source extension does not reconcile with Rede: {.path {path}}."
      )
    }
  }
  line_positions <- which(numbers %in% c(1L, 2L, 3L, 15L))
  result <- tibble::tibble(
    date = rep(date, 8L),
    line_number = rep(numbers[line_positions], times = 2L),
    metric = rep(names(values), each = 4L),
    value = unlist(
      lapply(values, function(x) x[line_positions]),
      use.names = FALSE
    )
  )
  if (
    any(result$value < 0, na.rm = TRUE) ||
      any(result$value[result$metric == "stations"] %% 1 != 0, na.rm = TRUE)
  ) {
    cli::cli_abort(
      "Infrastructure source has invalid line values: {.path {path}}."
    )
  }
  return(result)
}

refresh_infrastructure <- function(
  inventory_path = here::here("data-raw/inputs/infrastructure_sources.csv"),
  raw_dir = here::here("data-raw/metro_sp/infraestrutura"),
  proc_dir = here::here("data-raw/outputs/processed"),
  download = TRUE
) {
  inventory <- readr::read_csv(inventory_path, show_col_types = FALSE)
  included <- inventory[inventory$status == "included", ]
  if (
    anyNA(included$effective_date) || anyDuplicated(included$effective_date)
  ) {
    cli::cli_abort(
      "Infrastructure inventory has missing or duplicate included dates."
    )
  }
  dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
  if (download) {
    response <- with_retry(
      httr::stop_for_status(
        httr::GET(.infrastructure_page, httr::timeout(60))
      ),
      what = "infrastructure resource page"
    )
    check_infrastructure_links(response, inventory)
  }
  urls <- unique(included$url)
  for (url in urls) {
    path <- file.path(raw_dir, utils::URLdecode(basename(url)))
    if (download || !file.exists(path)) {
      with_retry(
        utils::download.file(url, path, mode = "wb", quiet = TRUE),
        what = url
      )
    }
  }

  read_one <- function(i) {
    row <- included[i, ]
    path <- file.path(raw_dir, utils::URLdecode(basename(row$url)))
    if (!is.na(row$archive_member)) {
      extracted <- tempfile(fileext = ".csv")
      on.exit(unlink(extracted), add = TRUE)
      prefix <- if (startsWith(row$archive_member, "2017/")) {
        sub("^(2017/[0-9]+-).*$", "\\1", row$archive_member)
      } else {
        paste0(dirname(row$archive_member), "/")
      }
      members <- utils::unzip(path, list = TRUE)$Name
      member <- members[startsWith(members, prefix) & endsWith(members, ".csv")]
      if (length(member) != 1L) {
        cli::cli_abort(
          "Infrastructure archive member is missing or ambiguous: {prefix}."
        )
      }
      con <- unz(path, member, open = "rb")
      on.exit(close(con), add = TRUE)
      output_con <- file(extracted, open = "wb")
      repeat {
        chunk <- readBin(con, "raw", n = 65536L)
        if (!length(chunk)) {
          break
        }
        writeBin(chunk, output_con)
      }
      close(output_con)
      path <- extracted
    }
    read_infrastructure(path, as.Date(row$effective_date))
  }
  dat <- dplyr::bind_rows(lapply(seq_len(nrow(included)), read_one)) |>
    dplyr::arrange(.data$date, .data$line_number, .data$metric)
  if (
    nrow(dat) != 8L * nrow(included) ||
      anyDuplicated(dat[c("date", "line_number", "metric")])
  ) {
    cli::cli_abort(
      "Infrastructure refresh has missing or duplicate observations."
    )
  }
  dir.create(proc_dir, recursive = TRUE, showWarnings = FALSE)
  tmp <- tempfile(tmpdir = proc_dir, fileext = ".csv")
  on.exit(unlink(tmp), add = TRUE)
  readr::write_csv(dat, tmp)
  output <- file.path(proc_dir, "metro_sp_infrastructure.csv")
  if (!file.rename(tmp, output)) {
    cli::cli_abort(
      "Could not replace infrastructure processed CSV: {.path {output}}."
    )
  }
  return(output)
}
