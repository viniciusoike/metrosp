# Metro Demand Data

This article describes the datasets shipped with `metrosp` in detail. It
covers where each number comes from, how far each line reaches in time,
and which defects survive from the sources. For column names and types
alone, see the [Data
Dictionary](https://viniciusoike.github.io/metrosp/articles/data-dictionary.html).

## Overview

The package ships four demand datasets. Two measure passengers at the
line level, and two at the station level.

| Dataset | Description | Unit | Time span | Frequency | Package name |
|----|----|----|----|----|----|
| Passenger entries by line | Passenger entries aggregated by day-type metrics. | Passengers | 2012–2026 | Monthly | `line_entries_monthly` |
| Transported passengers per line | Number of transported passengers, measured by boardings plus transfers between lines at interchange stations. | Passengers | 2012–2026 | Monthly | `line_transported_monthly` |
| Station-level transported | Average business day passengers transported per station, aggregated by month. | Passengers | 2012–2026 | Monthly | `station_transported_monthly` |
| Station-level daily | Daily passenger entries at each station. | Passengers | 2012–2026 | Daily | `station_entries_daily` |

All four datasets count **individual passengers**.
`line_transported_monthly` covers Line 4 from 2012. Both transported
datasets cover Line 5 only through July 2018.

A “passenger entry” (*entrada de passageiros*) includes a turnstile
entry. The METRO lines and Line 5 also count transfers arriving from
other operators, while Line 4 counts turnstiles only. A “transported
passenger” (*passageiro transportado*) boarded a train on that line,
whether through a turnstile or by transferring from another line. No
clean network total exists across operators.

The table simplifies in two ways. First, the time span varies by line;
each dataset section below gives the window per line. Second, the
producer changes over time: METRO ran Line 5 at first and later handed
it to ViaMobilidade.

### Data vintage

The bundled demand datasets are a fixed snapshot through July 2026;
bundled service data reaches August 2026. The snapshot moves when the
column schema changes or a release deliberately carries new data, not on
routine monthly refreshes. METRO publishes irregularly and revises past
years, so the bundled figures drift from the source over time.

[`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
reads the published data instead. Every pipeline run writes a fresh
build to the rolling `data-latest` [GitHub
release](https://github.com/viniciusoike/metrosp/releases) and to a
dated tag for that month. A later run in the same month replaces the
dated batch, so a monthly vintage is revisable rather than an exact pin;
[`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
re-checks its manifest every few hours and downloads only the assets
that changed.

``` r

# Latest published data, downloaded once and cached afterwards
entrance <- read_metro_demand("line_entries_monthly")

# A monthly batch, so an analysis can name the vintage it used
entrance_sep <- read_metro_demand("line_entries_monthly", vintage = "2026-09")

# The bundled snapshot, with no network access
entrance_bundled <- read_metro_demand("line_entries_monthly", source = "bundled")
```

Downloads use the platform-specific user cache returned by
[`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html).
[`metrosp_cache()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache.md)
shows what is on disk and
[`metrosp_cache_clear()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache_clear.md)
removes package-managed vintage directories without deleting unrelated
files; set `cache = FALSE` to keep a download only for the current
session. Columns are identical across sources, so the definitions below
hold for both.

The four demand datasets, `line_service_monthly`, and
`line_infrastructure_monthly` are published separately. Read service
data with
[`read_metro_service()`](https://viniciusoike.github.io/metrosp/reference/read_metro_service.md)
and infrastructure observations with
[`read_metro_infrastructure()`](https://viniciusoike.github.io/metrosp/reference/read_metro_infrastructure.md).
The spatial and reference datasets do not change with new months, so
read them from the package.

## Data producers

This package aggregates and harmonizes data from three different data
producers: 1) the METRO transparency website; 2) Insper’s Dataverse; and
3) São Paulo’s public geodata repository, GeoSampa.

I use the term **data producer** rather than source to emphasize the
processing this package ships: combining these datasets takes a lot of
cleaning. The `targets` package orchestrates the full pipeline, which
lives in the package’s [GitHub
repository](https://github.com/viniciusoike/metrosp/tree/main/data-raw).

| Dataset | Granularity | Producer | Time span | Line Coverage |
|----|----|----|----|----|
| `line_entries_monthly` | line $`\times`$ month $`\times`$ metric | METRO + Dataverse | 2012–2026 | All |
| `line_transported_monthly` | line $`\times`$ month $`\times`$ metric | METRO + Dataverse | 2012–2026 | Lines 1, 2, 3, 4, 5, and 15 |
| `station_transported_monthly` | station $`\times`$ month | METRO + Dataverse | 2012–2026 | Lines 1, 2, 3, 4, 5 (to Jul 2018), and 15 |
| `station_entries_daily` | station $`\times`$ day | METRO + Dataverse | 2012–2026 | All |
| `line_service_monthly` | line $`\times`$ month $`\times`$ metric | METRO | 2021–2026 | Lines 1, 2, 3, and 15 |
| `line_infrastructure_monthly` | line $`\times`$ observed month $`\times`$ metric | METRO | Oct 2017–Dec 2020, excluding Mar 2018 | Lines 1, 2, 3, and 15 |
| `rail_lines` | line (spatial) | GeoSampa | Last updated: 2026/04/10 | All |
| `rail_stations` | station (spatial) | GeoSampa | Last updated: 2026/04/10 | All |

### METRO SP transparency portal

The Companhia do Metropolitano de São Paulo (a.k.a. METRÔ) publishes
monthly demand reports at its [data transparency
portal](https://transparencia.metrosp.com.br/dataset/demanda). Reports
cover Lines 1 (Azul/Blue), 2 (Verde/Green), 3 (Vermelha/Red), 5
(Lilás/Lilac, until Jul 2018), and 15 (Prata/Silver), and are available
from January 2016 onward. Values are reported in thousands (*milhares*).

Before 2020, these monthly reports were published as monthly PDF and
`csv` files. The `csv` files start in October 2017; the first nine
months of 2017 exist only as PDFs and were transcribed by hand for this
package (see [2017 source formats](#source-formats-2017)). Each
individual file contains a table (metric) from a specific year-month.
There were three pieces of information available for each month: 1) the
average number of transported passengers in each station, on business
days (`station_transported_monthly`); 2) the number of passenger entries
per line (`line_entries_monthly`); and 3) the number of transported
passengers per line (`line_transported_monthly`).

From 2020 onwards, the monthly reports started to be published in annual
PDF and `csv` files that are updated monthly. Also, a new report was
published that contained the daily number of entrances per station
(`station_entries_daily`).

METRO publishes minimum train interval and commercial speed separately
in its [service supply
tables](https://transparencia.metrosp.com.br/dataset/oferta).
`line_service_monthly` covers Lines 1, 2, 3, and 15 from 2021; the [Data
Dictionary](https://viniciusoike.github.io/metrosp/articles/data-dictionary.html#line_service_monthly)
defines its columns and units.

METRO also publishes [line and station infrastructure
snapshots](https://transparencia.metrosp.com.br/dataset/infraestrutura-dados-de-linhas-e-esta%C3%A7%C3%B5es).
`line_infrastructure_monthly` keeps the 38 dated observations that could
be verified from October 2017 through December 2020. March 2018 is
absent because its resource contains demand data. The station metric
counts a transfer station on each line it serves; June–November 2018
lengths include 5.5 km of Line 15 in assisted operation. The [Data
Dictionary](https://viniciusoike.github.io/metrosp/articles/data-dictionary.html#line_infrastructure_monthly)
gives the full contract and source attribution.

Both the PDF and `csv` files are poorly structured, which is part of why
`metrosp` exists. The data is public but hard to use: the format,
encoding, and layout of the `csv` files shift from release to release,
so each year and report needs its own import strategy. That fragility
has produced processing errors in the past. The pipeline now runs a set
of checks on every build, but errors may still slip through — if you
find one, please open an issue on the [GitHub
repository](https://github.com/viniciusoike/metrosp/issues).

Going back to the datasets, it’s important to note that each monthly
passenger report breaks demand into five day-type metrics: total
(monthly aggregate), average on business days, average on Saturdays,
average on Sundays, and daily peak (maximum within the month). These are
aggregated by METRO.

Daily station-level data (one row per station per day) is available from
2020 onwards. It counts turnstile entries plus transfers arriving from
other operators, such as CPTM, Line 4, and Line 5. It excludes transfers
between METRO lines, such as Lines 1 and 2 at Paraíso.

Finally, METRO produces data for lines 1, 2, 3, 5, and 15. Line 5 was
initially operated by METRO SP and later passed on to ViaMobilidade (see
below).

### Insper Dataverse

Lines 4 (Amarela/Yellow, operated by ViaQuatro) and 5 (Lilás/Lilac,
operated by ViaMobilidade from August 2018) are not published on the
METRO portal. Ridership data for these lines comes from the [Insper
Dataverse](https://doi.org/10.60873/FK2/UTGQ0I), starting January 2012
(Line 4) and August 2018 (Line 5). The Dataverse feed records two
boarding types: `Bloqueio` (turnstile) and `Integracao` (transfer). Only
Line 4 has `Integracao` rows. Line 5 transfers are counted too, but the
feed labels every Line 5 boarding as `Bloqueio` (see [Line 5 ownership
change](#line5-change)). After the handover the package publishes Line 5
counts only as entries, so the transported tables cover Line 4 but not
Line 5.

The feed is daily and updates on a rolling basis, so its latest month is
often incomplete. The monthly datasets keep a Line 4 or Line 5 month
only when the feed covers every day of it; the latest month appears once
it is complete. Line 5 misses days in August 2018 and May 2019, so both
months are absent from `line_entries_monthly`. The daily rows stay in
`station_entries_daily`.

Unlike the METRO data, Dataverse counts are not rounded to the nearest
thousand. The ETL therefore multiplies METRO values by 1,000, so every
dataset reports individual passengers.

The `station_transported_monthly` dataset for Line 4 averages daily
`Bloqueio` and `Integracao` counts on business days, using the `bizdays`
package with the “Brazil/ANBIMA” calendar, which tracks days when the B3
stock exchange operates in São Paulo. That calendar closely mirrors the
city’s business-day schedule, with one caveat: since 2022 B3 closes only
for national holidays, not for municipal or state ones such as the 9th
of July. The package ships `calendar_spo`, a São Paulo calendar that
does mark those holidays, for analyses that need the finer distinction.
Line 5’s post-handover counts are published only as entries, in
`station_entries_daily`.

República appears on Lines 3 and 4 in `station_transported_monthly`, but
only on Line 3 in `station_entries_daily`. The Line 4 daily feed does
not publish the station; this is a source coverage gap, not a
station-name mismatch.

### GeoSampa

Spatial geometries for metro and commuter train (CPTM) lines and
stations come from [GeoSampa](https://geosampa.prefeitura.sp.gov.br/),
the City of São Paulo’s open geospatial platform. The data includes both
currently operating infrastructure and planned future expansions.

## Core datasets

Each section below shows the structure of one dataset and its coverage
by line. The [Data
Dictionary](https://viniciusoike.github.io/metrosp/articles/data-dictionary.html)
defines every column and type.

### `line_entries_monthly`

This table shows the number of monthly passenger entries aggregated by
metro line and day-type metrics.

``` r

dplyr::glimpse(line_entries_monthly)
#> Rows: 3,990
#> Columns: 9
#> $ date           <date> 2012-01-01, 2012-01-01, 2012-01-01, 2012-01-01, 2012-0…
#> $ year           <int> 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2…
#> $ line_number    <int> 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4…
#> $ line_name      <chr> "Yellow", "Yellow", "Yellow", "Yellow", "Yellow", "Yell…
#> $ line_name_pt   <chr> "Amarela", "Amarela", "Amarela", "Amarela", "Amarela", …
#> $ metric         <chr> "max", "mdo", "mdu", "msa", "total", "max", "mdo", "mdu…
#> $ metric_name    <chr> "Daily Peak", "Average on Sundays", "Average on Busines…
#> $ metric_name_pt <chr> "Máxima Diária", "Média dos Domingos", "Média dos Dias …
#> $ value          <dbl> 122637.00, 24663.40, 99339.64, 48876.25, 2504294.00, 13…
```

This table is organized by day-type metrics that are defined below.

#### Metrics

| Code    | English                       | Portuguese           |
|---------|-------------------------------|----------------------|
| `total` | Total passengers in the month | Total                |
| `mdu`   | Average on business days      | Média dos Dias Úteis |
| `msa`   | Average on Saturdays          | Média dos Sábados    |
| `mdo`   | Average on Sundays            | Média dos Domingos   |
| `max`   | Daily peak                    | Máxima Diária        |

Metric definitions {.table .caption-top}

#### Time coverage by line

The time coverage of this dataset varies by line. End dates below are
those of the shipped snapshot, not of the upstream source.

![Horizontal bar chart showing each metro line's data coverage window in
the line_entries_monthly dataset. Lines 1, 2, 3, and 15 run from January
2016 to July 2026; Line 5 runs from January 2016 to April 2026; Line 4
runs from January 2012 to March 2026. Each bar spans first to last
month, so the single missing month of July 2017 does not appear as a
break.](../reference/figures/timespan_line_entries_monthly.png)

Time coverage by line for the line_entries_monthly dataset

| Line | Source | From | To |
|----|----|----|----|
| 1 – Blue | METRO portal | Jan 2016 | Jul 2026 |
| 2 – Green | METRO portal | Jan 2016 | Jul 2026 |
| 3 – Red | METRO portal | Jan 2016 | Jul 2026 |
| 4 – Yellow | Dataverse | Jan 2012 | Mar 2026 |
| 5 – Lilac | METRO (Jan 2016–Jul 2018), Dataverse (Aug 2018+) | Jan 2016 | Apr 2026 |
| 15 – Silver | METRO portal | Jan 2016 | Jul 2026 |

Time coverage by line {.table .caption-top}

The Dataverse source lags METRO, so Lines 4 and 5 end earlier than the
rest. Every METRO-sourced line is missing July 2017, the one month the
portal never published an entrance table for (see [2017 source
formats](#source-formats-2017)).

### `line_transported_monthly`

This table shows the number of monthly passengers transported,
aggregated by metro line and day-type metric. It counts passengers
boarding a train on that line, whether through the turnstile gates or by
transferring from another line. METRO publishes it in thousands; the
package multiplies by 1000, so values count individual passengers like
every other dataset. Line 4 comes from the Dataverse in individual
passengers, summing turnstile entries and transfers.

``` r

dplyr::glimpse(line_transported_monthly)
#> Rows: 3,555
#> Columns: 9
#> $ date           <date> 2012-01-01, 2012-01-01, 2012-01-01, 2012-01-01, 2012-0…
#> $ year           <int> 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2…
#> $ line_number    <int> 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4…
#> $ line_name      <chr> "Yellow", "Yellow", "Yellow", "Yellow", "Yellow", "Yell…
#> $ line_name_pt   <chr> "Amarela", "Amarela", "Amarela", "Amarela", "Amarela", …
#> $ metric         <chr> "max", "mdo", "mdu", "msa", "total", "max", "mdo", "mdu…
#> $ metric_name    <chr> "Daily Peak", "Average on Sundays", "Average on Busines…
#> $ metric_name_pt <chr> "Máxima Diária", "Média dos Domingos", "Média dos Dias …
#> $ value          <dbl> 573606.0, 128101.0, 494526.9, 214406.5, 12377723.0, 665…
```

This dataset uses the same day-type metrics as `line_entries_monthly`
(see Metrics above).

#### Time coverage by line

The time coverage of this dataset varies by line. End dates below are
those of the shipped snapshot, not of the upstream source.

![Horizontal bar chart showing each metro line's data coverage window in
the line_transported_monthly dataset. Lines 1, 2, 3, and 15 run from
January 2016 to July 2026. Line 4 runs from January 2012 to March 2026.
Line 5 covers January 2016 to August 2018
only.](../reference/figures/timespan_line_transported_monthly.png)

Time coverage by line for the line_transported_monthly dataset

| Line        | Source       | From     | To       |
|-------------|--------------|----------|----------|
| 1 – Blue    | METRO portal | Jan 2016 | Jul 2026 |
| 2 – Green   | METRO portal | Jan 2016 | Jul 2026 |
| 3 – Red     | METRO portal | Jan 2016 | Jul 2026 |
| 4 – Yellow  | Dataverse    | Jan 2012 | Mar 2026 |
| 5 – Lilac   | METRO portal | Jan 2016 | Aug 2018 |
| 15 – Silver | METRO portal | Jan 2016 | Jul 2026 |

Time coverage by line {.table .caption-top}

Line 5 ends in July 2018, the month before the line passed to
ViaMobilidade. METRO’s August 2018 figures cover only the days before
the handover, so the published data drops that month; the bundled
snapshot predates the rule and still holds it. Afterward the package
publishes Line 5 counts only as entries, in `line_entries_monthly`.
Those counts already include transfers.

### `station_transported_monthly`

Monthly average weekday passengers transported per station: boardings on
that line plus transfers from the other lines. Summed over a line’s
stations it usually comes within 2% of the line’s `mdu` in
`line_transported_monthly`. Line 15 station values are rounded to the
thousand, and a few source months differ by more, notably Line 1 from
February to June 2016.

``` r

dplyr::glimpse(station_transported_monthly)
#> Rows: 9,711
#> Columns: 11
#> $ date           <date> 2012-01-01, 2012-01-01, 2012-01-01, 2012-01-01, 2012-0…
#> $ year           <int> 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2…
#> $ line_number    <int> 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4…
#> $ station_id     <chr> "butanta", "faria-lima", "luz", "consolacao-paulista", …
#> $ station_name   <chr> "Butantã", "Faria Lima", "Luz", "Paulista", "Pinheiros"…
#> $ line_name      <chr> "Yellow", "Yellow", "Yellow", "Yellow", "Yellow", "Yell…
#> $ line_name_pt   <chr> "Amarela", "Amarela", "Amarela", "Amarela", "Amarela", …
#> $ metric         <chr> "mdu", "mdu", "mdu", "mdu", "mdu", "mdu", "mdu", "mdu",…
#> $ metric_name    <chr> "Average on Business Days", "Average on Business Days",…
#> $ metric_name_pt <chr> "Média dos Dias Úteis", "Média dos Dias Úteis", "Média …
#> $ value          <dbl> 37066.82, 31989.09, 100889.32, 127844.59, 97537.45, 991…
```

Only the weekday average metric is available at the station level. For
line-level data with all five metrics, see `line_transported_monthly`.
Grouping by `station_id` gives boardings across a complex’s platforms,
not people entering it.

#### Time coverage by line

The time coverage of this dataset varies by line. End dates below are
those of the shipped snapshot, not of the upstream source.

![Horizontal bar chart showing each metro line's data coverage window in
the station_transported_monthly dataset, aggregated by line. Lines 1, 2,
3, and 15 run from January 2016 to July 2026; Line 4 runs from January
2012 to March 2026; Line 5 runs from January 2016 to July
2018.](../reference/figures/timespan_station_transported_monthly.png)

Time coverage by line for the station_transported_monthly dataset

| Line        | Source       | From     | To       |
|-------------|--------------|----------|----------|
| 1 – Blue    | METRO portal | Jan 2016 | Jul 2026 |
| 2 – Green   | METRO portal | Jan 2016 | Jul 2026 |
| 3 – Red     | METRO portal | Jan 2016 | Jul 2026 |
| 4 – Yellow  | Dataverse    | Jan 2012 | Mar 2026 |
| 5 – Lilac   | METRO portal | Jan 2016 | Jul 2018 |
| 15 – Silver | METRO portal | Jan 2016 | Jul 2026 |

Time coverage by line {.table .caption-top}

February through June 2016 carries a defect in the Line 1 values. Across
those five months the station sum runs about 14% below the transported
`mdu` in `line_transported_monthly`, and the figures are misallocated
across stations: Santa Cruz and Sé take too large a share, São Bento and
Portuguesa-Tietê too small a one. The defect comes from METRO’s
retroactive publication of 2016 and is not corrected here, so exclude
those five months from station-level baselines.

### `station_entries_daily`

Daily passenger entries at each station: turnstile entries plus
transfers arriving from other operators, excluding transfers between
METRO lines. Line 5 entries include transfers arriving from Lines 1 and
2 from September 28, 2018, while Line 4 entries count turnstiles only.
Monthly station sums usually match the line’s `total` in
`line_entries_monthly`; when they differ, the gap is a fraction of a
percent.

``` r

dplyr::glimpse(station_entries_daily)
#> Rows: 244,174
#> Columns: 9
#> $ date         <date> 2012-01-01, 2012-01-01, 2012-01-01, 2012-01-01, 2012-01-…
#> $ year         <int> 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 2012, 201…
#> $ line_number  <int> 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, …
#> $ station_id   <chr> "butanta", "faria-lima", "luz", "consolacao-paulista", "p…
#> $ station_name <chr> "Butantã", "Faria Lima", "Luz", "Paulista", "Pinheiros", …
#> $ station_code <chr> NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, N…
#> $ line_name    <chr> "Yellow", "Yellow", "Yellow", "Yellow", "Yellow", "Yellow…
#> $ line_name_pt <chr> "Amarela", "Amarela", "Amarela", "Amarela", "Amarela", "A…
#> $ value        <dbl> 7742, 4737, 695, 2277, 332, 25317, 21930, 3923, 14356, 39…
```

#### Time coverage by line

The time coverage of this dataset varies by line. End dates below are
those of the shipped snapshot, not of the upstream source.

![Horizontal bar chart showing each metro line's data coverage window in
the station_entries_daily dataset, aggregated by line. Lines 1, 2, 3,
and 15 run from January 2020 to July 2026; Line 4 from January 2012 to
March 2026; Line 5 from August 2018 to April
2026.](../reference/figures/timespan_station_entries_daily.png)

Time coverage by line for the station_entries_daily dataset

| Line        | Source       | From     | To       |
|-------------|--------------|----------|----------|
| 1 – Blue    | METRO portal | Jan 2020 | Jul 2026 |
| 2 – Green   | METRO portal | Jan 2020 | Jul 2026 |
| 3 – Red     | METRO portal | Jan 2020 | Jul 2026 |
| 4 – Yellow  | Dataverse    | Jan 2012 | Mar 2026 |
| 5 – Lilac   | Dataverse    | Aug 2018 | Apr 2026 |
| 15 – Silver | METRO portal | Jan 2020 | Jul 2026 |

Time coverage by line {.table .caption-top}

## Spatial datasets

The `rail_lines` and `rail_stations` datasets are `sf` objects in WGS 84
(EPSG:4326), sourced from [GeoSampa](#source-geosampa). Both include
currently operating and planned future infrastructure for METRO SP and
CPTM.

### rail_lines

``` r

dplyr::glimpse(rail_lines)
#> Rows: 55
#> Columns: 7
#> $ line_number  <int> 1, 2, 3, 5, 15, 4, 2, 2, 2, 15, 15, 19, 20, 22, 16, 4, 5,…
#> $ line_name    <chr> "Blue", "Green", "Red", "Lilac", "Silver", "Yellow", "Gre…
#> $ line_name_pt <chr> "Azul", "Verde", "Vermelha", "Lilás", "Prata", "Amarela",…
#> $ company_name <chr> "Metrô", "Metrô", "Metrô", "ViaMobilidade", "Metrô", "Via…
#> $ type         <chr> "metro", "metro", "metro", "metro", "metro", "metro", "me…
#> $ status       <chr> "current", "current", "current", "current", "current", "c…
#> $ geom         <GEOMETRY [°]> LINESTRING (-46.60291 -23.4..., LINESTRING (-46.…
```

### rail_stations

``` r

dplyr::glimpse(rail_stations)
#> Rows: 407
#> Columns: 10
#> $ station_id   <chr> "ana-rosa", "armenia", "carandiru", "conceicao", "jabaqua…
#> $ station_name <chr> "Ana Rosa", "Armênia", "Carandiru", "Conceição", "Jabaqua…
#> $ station_code <chr> "anr", "ppq", "cdu", "con", "jab", "lib", "jpa", "luz", "…
#> $ line_number  <int> 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, …
#> $ line_name    <chr> "Blue", "Blue", "Blue", "Blue", "Blue", "Blue", "Blue", "…
#> $ line_name_pt <chr> "Azul", "Azul", "Azul", "Azul", "Azul", "Azul", "Azul", "…
#> $ company_name <chr> "Metrô", "Metrô", "Metrô", "Metrô", "Metrô", "Metrô", "Me…
#> $ type         <chr> "metro", "metro", "metro", "metro", "metro", "metro", "me…
#> $ status       <chr> "current", "current", "current", "current", "current", "c…
#> $ geom         <POINT [°]> POINT (-46.63845 -23.58126), POINT (-46.62934 -23.5…
```

Transfer stations (e.g., Sé, Paraíso, Ana Rosa) appear once per line
they serve.

## Auxiliary datasets

Two lookup tables support the core datasets.

- **`metro_colors`** — named character vector of official hex color
  codes for the six lines with ridership data (e.g.,
  `metro_colors["Blue"]` returns `"#171796"`). Useful for consistent
  plot styling with
  [`scale_color_manual()`](https://ggplot2.tidyverse.org/reference/scale_manual.html).
- **`calendar_spo`** — daily calendar for the city of São Paulo,
  2012–2030, flagging national, state, and municipal holidays and
  business days. Join on `date` to build business-day aggregates from
  `station_entries_daily`.

Line numbers and their Portuguese/English names are already included as
columns on every passenger and station dataset, and the full network
line list (including planned and CPTM lines) is available in
`rail_lines`.

## Data notes and caveats

### Entrance vs. transported

The METRO source files define these terms as:

- **Entrada de passageiros** (*passenger entries*): passengers entering
  through the turnstile gates (*linha de bloqueios*). Entries on the
  METRO lines and on Line 5 include transfers arriving from other
  operators, while Line 4 counts turnstiles only. No clean network total
  exists across operators: a journey between Line 5 and Line 1 or 2
  counts twice in either direction, and a journey from Line 4 to a METRO
  line counts twice while the reverse counts once. The `max` metric
  cannot be summed because individual lines may peak on different days.
- **Passageiros transportados** (*passengers transported*): boardings on
  that line, whether through the turnstile gates or by transferring from
  another line at an interchange station (e.g. Sé, Paraíso, Ana Rosa,
  and Vila Prudente). It measures demand carried by each line. Summing
  lines double-counts interchange journeys and does not give a count of
  unique network passengers.

The original Portuguese footnote reads:

> Corresponde à soma das entradas pela linha de bloqueios com as
> transferências entre linhas nas estações \[…\].

### Station-level transfer counting

At interchange stations, the METRO source reports separate figures per
line. For example, at Paraíso (Lines 1 and 2):

- Line 1 figure = passengers boarding Line 1 + transfers from Line 2
- Line 2 figure = passengers boarding Line 2 + transfers from Line 1

This means station-level totals at interchange stations are **not**
double-counted within a single line, but summing across lines at the
same interchange would overcount. The affected stations and their lines
are listed below. Note that some of these stations have interchange with
the train (CPTM) network.

| Station               | Lines                |
|-----------------------|----------------------|
| Ana Rosa              | 1, 2                 |
| Luz                   | 1, 4, 10, 11 (CPTM)  |
| Paraíso               | 1, 2                 |
| Santa Cruz            | 1, 5                 |
| Sé                    | 1, 3                 |
| Chácara Klabin        | 2, 5                 |
| Consolação–Paulista   | 2, 4                 |
| Tamanduateí           | 2, 10 (CPTM)         |
| Vila Prudente         | 2, 15                |
| Brás                  | 3, 10, 11, 12 (CPTM) |
| Corinthians-Itaquera  | 3, 11 (CPTM)         |
| Palmeiras-Barra Funda | 3, 7, 8 (CPTM)       |
| República             | 3, 4                 |
| Tatuapé               | 3, 11, 12 (CPTM)     |

Interchange stations and their lines {.table .caption-top}

### Line 5 ownership change

Line 5 (Lilás) was originally operated by METRO SP. On August 4, 2018,
it was handed over to ViaMobilidade under a concession contract. This
affects the data in four ways:

1.  **Source switch**: from January 2016 through July 2018, Line 5 data
    comes from the METRO transparency portal. From August 2018 onward,
    it comes from the Insper Dataverse (ViaMobilidade/Insper
    partnership).
2.  **Transported counts end**: `line_transported_monthly` has Line 5
    data through July 2018. METRO’s August 2018 figures cover only the
    days before the handover, so that month is dropped. Afterward the
    Dataverse feed gives one Line 5 count, which the package publishes
    only as entries. `line_transported_monthly` has no Line 5 data for
    that era, and `station_transported_monthly` drops Line 5 from August
    2018 onward (station data for that era lives in
    `station_entries_daily`).
3.  **Entries skip the handover month**: the Dataverse feed starts on
    August 4, 2018, so `line_entries_monthly` has no Line 5 row for
    August 2018.
4.  **Entries include transfers**: the feed labels every Line 5 boarding
    as `Bloqueio` (turnstile), but the counts behave like boardings plus
    transfers. Chácara Klabin shows this. Before Line 5 reached the
    station in September 2018, Line 2 carried at most 8,000 passengers
    per business day there. In 2025 Line 5 alone records about 89,000
    entries per business day at the station, far more than street access
    could supply. That is also about 6% above Line 2’s entries there,
    which include arrivals from Line 5 by METRO’s definition. The source
    does not explain the label.

#### Line 15 Sunday closures

In February and March 2018, Line 15 (Prata) was closed on Sundays for
control system testing. Sunday averages (`mdo`) for these months reflect
zero or near-zero ridership, which is a testing artifact rather than
demand.

#### Line 15 closure in 2020

Line 15 (Prata) did not operate from March to May 2020. METRO marks the
three months in its 2020 demand files with the note:

> Não houve operação devido à inspeção da frota motivada pelo rompimento
> de um pneu de uma composição.

The fleet was under inspection after a tire burst on one train. The
tables treat the closure as follows.

- `line_entries_monthly` and `line_transported_monthly` have a `total`
  of zero. The averages (`mdu`, `msa`, `mdo`) and the daily peak (`max`)
  are `NA`, because there were no operating days. METRO’s own 2020
  averages for the line also leave these months out.
- `station_transported_monthly` and `station_entries_daily` have no Line
  15 rows for these months. The daily table also lacks February 29,
  2020, which METRO marks as a control system test.

The bundled snapshot still has `NA` in the six totals. The published
data read by
[`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
has the zeros.

### Rounding in station averages

The METRO source rounds station-level averages to the nearest thousand.
The sum of individual station values may not equal the line total due to
this rounding. The original note states:

> O total da linha pode ser diferente da soma das estações devido ao
> arredondamento.

### Lines 4 and 5: station codes

The `station_code` column in `station_entries_daily` and `rail_stations`
holds three-letter abbreviations for METRO-operated lines (1, 2, 3, 15).
Lines 4 and 5 have `station_code = NA` because these abbreviations are
internal to METRO SP and not used by ViaQuatro/ViaMobilidade.

### 2017 source formats

The METRO transparency portal publishes January through September 2017
only as PDFs; machine-readable CSVs begin in October 2017. The PDFs
carry no text layer, so those nine months were transcribed from the
rendered pages and reconciled against the published totals.

One defect in the source survives the transcription. July 2017 has no
entrance table: the file published under that name repeats the
transported figures, so Lines 1, 2, 3, 5, and 15 have no entrance value
that month.

If a 2017 figure looks wrong, please open an issue.

### Trailing months and NA values

Months (or days, for `station_entries_daily`) beyond the last published
data point for each line are trimmed during assembly, so the datasets do
not contain unpublished trailing `NA` rows. Interior `NA` values — for
example, the averages of Line 15 (Silver) [while it was closed in
2020](#line-15-closure-in-2020) — are preserved as-is.

## Source attribution

The datasets in this package are heavily processed and curated, so cite
the package as well as the original producers. Run `citation("metrosp")`
for the entry.
