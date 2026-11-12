# build_calendar_spo.R
# -----------------------------------------------------------------------------
# Builds a São Paulo holiday/business-day calendar (2012–2030).
#
# Each year starts from statutory rules: fixed-date holidays, Easter-relative
# holidays, and the optional days (ponto facultativo) the city administration
# grants every year. Dated overrides then apply the decrees that moved, removed,
# or added a date. The reference for optional days is the São Paulo city
# administration. Sources are listed in dev/calendar-41-plan.md (issue #41).
#
# Legal holidays set is_holiday and holiday_scope. Optional days set
# is_optional_holiday only; they keep their name and count as business days.
# Optional days after the last decree year are projected (is_projected).
# -----------------------------------------------------------------------------

library(dplyr, warn.conflicts = FALSE)
library(lubridate, warn.conflicts = FALSE)

# Last year with a municipal decree listing the optional days. Optional days
# after it follow the projection rules and are flagged is_projected.
.calendar_last_decree_year <- 2026L

# Servidor Público (Oct 28) optional day, on the date each year's decree
# observes it. No decree was found for 2012 or 2017.
.servidor_observed <- c(
  "2013" = "2013-10-28",
  "2014" = "2014-10-31",
  "2015" = "2015-10-30",
  "2016" = "2016-10-24",
  "2018" = "2018-10-28",
  "2019" = "2019-10-28",
  "2020" = "2020-10-30",
  "2021" = "2021-11-01",
  "2022" = "2022-10-28",
  "2023" = "2023-10-28",
  "2024" = "2024-10-28",
  "2025" = "2025-10-27",
  "2026" = "2026-10-30"
)

# Dec 24 and Dec 31 fell on weekends in these years and no decree lists them.
.no_year_end_optional <- c(2017L, 2023L)

# Dated overrides. Each row replaces whatever the yearly rules produce on that
# date; a row that is neither a holiday nor an optional day removes the date.
.calendar_overrides <- tibble::tribble(
  ~date        , ~holiday_name                                         , ~holiday_scope , ~is_holiday , ~is_optional_holiday ,
  # Lei 15.996/2014: World Cup opening.
  "2014-06-12" , "Abertura da Copa do Mundo"                           , "municipal"    , TRUE        , FALSE                ,
  # Decreto 58.255/2018.
  "2018-06-01" , "Ponto facultativo"                                   , NA             , FALSE       , TRUE                 ,
  # Decreto 59.450/2020 and Lei estadual 17.264/2020 anticipate three holidays;
  # Decreto 59.478/2020 makes two original dates optional.
  "2020-05-20" , "Corpus Christi (antecipado)"                         , "municipal"    , TRUE        , FALSE                ,
  "2020-05-21" , "Dia da Consci\u00eancia Negra (antecipado)"          , "municipal"    , TRUE        , FALSE                ,
  "2020-05-22" , "Ponto facultativo"                                   , NA             , FALSE       , TRUE                 ,
  "2020-05-25" , "Revolu\u00e7\u00e3o Constitucionalista (antecipado)" , "state"        , TRUE        , FALSE                ,
  "2020-06-11" , "Corpus Christi"                                      , NA             , FALSE       , TRUE                 ,
  "2020-07-09" , NA                                                    , NA             , FALSE       , FALSE                ,
  "2020-11-20" , "Dia da Consci\u00eancia Negra"                       , NA             , FALSE       , TRUE                 ,
  # Decreto 60.060/2021 cancels Carnival and Ash Wednesday.
  "2021-02-15" , NA                                                    , NA             , FALSE       , FALSE                ,
  "2021-02-16" , NA                                                    , NA             , FALSE       , FALSE                ,
  "2021-02-17" , NA                                                    , NA             , FALSE       , FALSE                ,
  # Decreto 60.131/2021 anticipates five holidays from 2021 and 2022.
  "2021-03-26" , "Corpus Christi (antecipado)"                         , "municipal"    , TRUE        , FALSE                ,
  "2021-03-29" , "Dia da Consci\u00eancia Negra (antecipado)"          , "municipal"    , TRUE        , FALSE                ,
  "2021-03-30" , "Anivers\u00e1rio de S\u00e3o Paulo (antecipado)"     , "municipal"    , TRUE        , FALSE                ,
  "2021-03-31" , "Corpus Christi (antecipado)"                         , "municipal"    , TRUE        , FALSE                ,
  "2021-04-01" , "Dia da Consci\u00eancia Negra (antecipado)"          , "municipal"    , TRUE        , FALSE                ,
  "2021-06-03" , NA                                                    , NA             , FALSE       , FALSE                ,
  "2021-11-20" , NA                                                    , NA             , FALSE       , FALSE                ,
  "2022-01-25" , NA                                                    , NA             , FALSE       , FALSE                ,
  # Decreto 61.006/2022 makes the original Corpus Christi date optional.
  "2022-06-16" , "Corpus Christi"                                      , NA             , FALSE       , TRUE                 ,
  "2022-11-20" , NA                                                    , NA             , FALSE       , FALSE
) |>
  mutate(date = as.Date(date))

# --- Easter (Anonymous Gregorian algorithm) -----------------------------------

compute_easter <- function(year) {
  a <- year %% 19
  b <- year %/% 100
  c <- year %% 100
  d <- b %/% 4
  e <- b %% 4
  f <- (b + 8) %/% 25
  g <- (b - f + 1) %/% 3
  h <- (19 * a + b - d - g + 15) %% 30
  i <- c %/% 4
  k <- c %% 4
  l <- (32 + 2 * e + 2 * i - h - k) %% 7
  m <- (a + 11 * h + 22 * l) %/% 451
  month <- (h + l - 7 * m + 114) %/% 31
  day <- ((h + l - 7 * m + 114) %% 31) + 1
  as.Date(paste(year, month, day, sep = "-"))
}

# --- Holiday rules for a single year ------------------------------------------

holidays_for_year <- function(yr) {
  easter <- compute_easter(yr)
  on <- function(month_day) as.Date(paste0(yr, "-", month_day))

  consciencia_scope <- if (yr <= 2022) {
    "municipal"
  } else if (yr == 2023) {
    "state"
  } else {
    "national"
  }

  legal <- tibble::tibble(
    date = c(
      on(c("01-01", "04-21", "05-01", "09-07", "10-12", "11-02", "11-15")),
      on("12-25"),
      on("01-25"),
      easter - 2,
      easter + 60,
      on("07-09"),
      on("11-20")
    ),
    holiday_name = c(
      "Confraterniza\u00e7\u00e3o Universal",
      "Tiradentes",
      "Dia do Trabalho",
      "Independ\u00eancia do Brasil",
      "Nossa Senhora Aparecida",
      "Finados",
      "Proclama\u00e7\u00e3o da Rep\u00fablica",
      "Natal",
      "Anivers\u00e1rio de S\u00e3o Paulo",
      "Sexta-Feira Santa",
      "Corpus Christi",
      "Revolu\u00e7\u00e3o Constitucionalista",
      "Dia da Consci\u00eancia Negra"
    ),
    holiday_scope = c(
      rep("national", 8),
      "municipal",
      "municipal",
      "municipal",
      "state",
      consciencia_scope
    ),
    is_holiday = TRUE,
    is_optional_holiday = FALSE
  )

  servidor <- if (as.character(yr) %in% names(.servidor_observed)) {
    as.Date(.servidor_observed[[as.character(yr)]])
  } else if (yr > .calendar_last_decree_year) {
    on("10-28")
  } else {
    as.Date(NA)
  }
  year_end <- if (yr %in% .no_year_end_optional) {
    as.Date(c(NA, NA))
  } else {
    on(c("12-24", "12-31"))
  }

  optional <- tibble::tibble(
    date = c(easter - 48, easter - 47, easter - 46, servidor, year_end),
    holiday_name = c(
      "Carnaval (segunda-feira)",
      "Carnaval (ter\u00e7a-feira)",
      "Quarta-feira de Cinzas (at\u00e9 12h)",
      "Dia do Servidor P\u00fablico",
      "V\u00e9spera de Natal",
      "V\u00e9spera de Ano Novo"
    )
  ) |>
    filter(!is.na(date)) |>
    mutate(
      holiday_scope = NA_character_,
      is_holiday = FALSE,
      is_optional_holiday = TRUE
    )

  rules <- bind_rows(legal, optional)
  if (anyDuplicated(rules$date) > 0) {
    cli::cli_abort(
      "Two holiday rules fall on {.val {rules$date[duplicated(rules$date)]}}."
    )
  }

  rules |>
    rows_upsert(filter(.calendar_overrides, year(date) == yr), by = "date") |>
    filter(is_holiday | is_optional_holiday) |>
    mutate(
      is_projected = is_optional_holiday & yr > .calendar_last_decree_year
    ) |>
    arrange(date)
}

# --- Main builder -------------------------------------------------------------

build_calendar_spo <- function(
  start_date = "2012-01-01",
  end_date = "2030-12-31"
) {
  start <- as.Date(start_date)
  end <- as.Date(end_date)
  years <- seq(year(start), year(end))

  holidays <- purrr::map_dfr(years, holidays_for_year)

  tibble::tibble(date = seq(start, end, by = "day")) |>
    left_join(holidays, by = "date") |>
    mutate(
      year = as.integer(year(date)),
      # Pin Sunday = 1 so lubridate.week.start cannot shift the numbering.
      weekday = as.integer(wday(date, week_start = 7)),
      is_weekend = weekday %in% c(1L, 7L),
      is_holiday = tidyr::replace_na(is_holiday, FALSE),
      is_optional_holiday = tidyr::replace_na(is_optional_holiday, FALSE),
      is_projected = tidyr::replace_na(is_projected, FALSE),
      # Optional days count as business days.
      is_business_day = !is_weekend & !is_holiday,
      # Long weekend: a legal holiday on Mon/Tue/Thu/Fri.
      # wday: 1=Sun, 2=Mon, 3=Tue, 4=Wed, 5=Thu, 6=Fri, 7=Sat
      is_long_weekend = is_holiday & weekday %in% c(2L, 3L, 5L, 6L)
    ) |>
    select(
      date,
      year,
      weekday,
      is_weekend,
      is_holiday,
      is_business_day,
      holiday_name,
      holiday_scope,
      is_optional_holiday,
      is_long_weekend,
      is_projected
    )
}
