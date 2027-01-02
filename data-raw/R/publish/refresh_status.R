# refresh_status.R
# -----------------------------------------------------------------------------
# Tells the maintainer when the weekly refresh is not keeping the data current.
#
# A failed source can still leave a green run, and a red run every week says
# nothing about which data is stuck. One tracking issue holds the current
# problems instead: opened when there are any, commented on when they change,
# closed when they are gone.
# -----------------------------------------------------------------------------

STATUS_ISSUE_TITLE <- "Weekly data refresh needs attention"

#' List what is wrong with the refresh, one string per problem.
#'
#' @param stale Output of check_freshness() for the published datasets.
#' @param dataverse_failed,metro_failed,infrastructure_failed Whether each
#'   source refresh failed.
#' @param metro_blocked The METRO tables that kept their committed data, with
#'   the reasons. Empty when there are none.
#' @param job_failed Whether any earlier step of the job failed.
refresh_problems <- function(
  stale,
  dataverse_failed = FALSE,
  metro_failed = FALSE,
  metro_blocked = "",
  infrastructure_failed = FALSE,
  job_failed = FALSE
) {
  return(c(
    if (metro_failed) {
      paste0(
        "The METRO files could not be downloaded or read, so no table was updated. ",
        if (nzchar(metro_blocked)) {
          metro_blocked
        } else {
          "The run log has the reason"
        },
        "."
      )
    },
    if (nzchar(metro_blocked) && !metro_failed) {
      paste0(
        "These METRO tables could not be refreshed and keep the last committed data: ",
        metro_blocked,
        "."
      )
    },
    if (dataverse_failed) {
      "The Insper Dataverse files could not be downloaded or read, so Lines 4/5 keep the last committed data."
    },
    if (infrastructure_failed) {
      "The METRO infrastructure files could not be read, or the portal lists a new one to add to infrastructure_sources.csv. The dataset keeps the last committed data."
    },
    if (job_failed && !metro_failed) {
      "The refresh stopped after the download. The run log has the failing step."
    },
    stale
  ))
}

#' Bring the tracking issue in line with the current problems.
#'
#' Editing the body notifies nobody, so the run link is refreshed every week.
#' A comment does notify, so it is posted only when the problems change.
sync_status_issue <- function(problems, run_url, repo = github_repo()) {
  repo_args <- c("--repo", shQuote(repo))
  # Only the workflow's own issue, whatever else carries the same title. The
  # `--app` filter finds no issue the Actions bot opened; its login does.
  number <- run_gh(c(
    "issue",
    "list",
    repo_args,
    "--author",
    shQuote("github-actions[bot]"),
    "--state",
    "open",
    "--limit",
    "100",
    "--json",
    "number,title",
    "--jq",
    shQuote(sprintf(
      ".[] | select(.title == \"%s\") | .number",
      STATUS_ISSUE_TITLE
    ))
  ))
  number <- utils::head(number[grepl("^[0-9]+$", number)], 1)
  is_open <- length(number) == 1

  if (length(problems) == 0) {
    if (is_open) {
      run_gh(c(
        "issue",
        "close",
        number,
        repo_args,
        "--comment",
        shQuote("The latest refresh found no problems.")
      ))
    }
    return(invisible(NULL))
  }

  status <- paste0("- ", problems, collapse = "\n")
  body_file <- tempfile(fileext = ".md")
  on.exit(unlink(body_file), add = TRUE)
  writeLines(
    c(
      "The weekly data refresh found these problems.",
      "",
      status,
      "",
      sprintf("[Latest run](%s)", run_url),
      "",
      "`data-refresh.yaml` updates this issue and closes it when nothing is wrong."
    ),
    body_file
  )
  body_args <- c("--body-file", shQuote(body_file))

  if (!is_open) {
    run_gh(c(
      "issue",
      "create",
      repo_args,
      "--title",
      shQuote(STATUS_ISSUE_TITLE),
      "--assignee",
      shQuote(dirname(repo)),
      body_args
    ))
    return(invisible(NULL))
  }

  old_body <- run_gh(c(
    "issue",
    "view",
    number,
    repo_args,
    "--json",
    "body",
    "--jq",
    ".body"
  ))
  # Compare the listed problems, not the whole body: the run link always moves.
  # GitHub returns CRLF line ends once someone edits the issue on the web.
  old_status <- grep("^- ", sub("\r$", "", old_body), value = TRUE) |>
    paste(collapse = "\n")
  run_gh(c("issue", "edit", number, repo_args, body_args))

  if (!identical(trimws(old_status), status)) {
    writeLines(c("The problems changed:", "", status), body_file)
    run_gh(c("issue", "comment", number, repo_args, body_args))
  }
  return(invisible(NULL))
}
