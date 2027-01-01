# Passengers Entering Metro SP Stations by Line

Monthly count of passengers entering São Paulo metro stations,
aggregated by metro line. Data covers January 2016 through 2026 for
Lines 1, 2, 3, and 15; Line 4 from January 2012; Line 5 from January
2016. July 2017 is absent for every line the METRO portal covers, and
Line 5 also lacks May 2019. Sourced from the METRO SP transparency
portal and the Insper Dataverse.

## Usage

``` r
line_entries_monthly
```

## Format

A data frame with the following columns:

- date:

  First day of the month (Date).

- year:

  Calendar year (integer).

- line_number:

  Metro line number: 1, 2, 3, 4, 5, or 15 (integer).

- line_name:

  English name of the metro line (character).

- line_name_pt:

  Portuguese name of the metro line (character).

- metric:

  Metric code (character). One of: `"total"`, `"mdu"`, `"msa"`, `"mdo"`,
  `"max"`.

- metric_name:

  Measurement type in English (character). One of: `"Total"`,
  `"Average on Business Days"`, `"Average on Saturdays"`,
  `"Average on Sundays"`, `"Daily Peak"`.

- metric_name_pt:

  Measurement type in Portuguese (character). One of: `"Total"`,
  `"Média dos Dias Úteis"`, `"Média dos Sábados"`,
  `"Média dos Domingos"`, `"Máxima Diária"`.

- value:

  Passenger count, in individual passengers (numeric).

## Source

Companhia do Metropolitano de São Paulo (METRO SP).
<https://transparencia.metrosp.com.br/dataset/demanda>

## Details

Data by source and line:

- Lines 1, 2, 3, and 15: METRO SP transparency portal, January
  2016–2026, except July 2017.

- Line 4 (Amarela/ViaQuatro): Insper Dataverse, January 2012–2026.

- Line 5 (Lilás/ViaMobilidade): METRO SP transparency portal, January
  2016–July 2018, except July 2017; both sources, August 2018; Insper
  Dataverse, September 2018–2026, except May 2019.

The Insper Dataverse feed is daily. A Line 4 or Line 5 month appears
only when the feed covers every day of it, so the latest month arrives
once it is complete. May 2019 is absent for Line 5 because the feed
misses Sunday, May 26, and a complete total would need an estimate.

ViaMobilidade took over Line 5 on August 4, 2018. That month adds up
METRO's count for August 1–3 and the Dataverse count for August 4–31.
The business day average weighs METRO's three days and the Dataverse's
twenty. The Saturday and Sunday averages and the daily peak come from
the Dataverse, which covers every weekend of the month.

METRO published January–September 2017 only as PDFs, with no
machine-readable equivalent. Those months were transcribed from the
reports and reconciled against the published totals. July 2017 has no
entrance table at all, because the file METRO published under that name
repeats the transported figures. Lines 1, 2, 3, 5, and 15 therefore
carry no value for that month; Line 4 comes from the Dataverse and is
unaffected.

Line 15 did not operate from March to May 2020: METRO reports that the
fleet was under inspection after a tire burst on one train. Those months
have a `total` of zero. The averages and the daily peak are `NA` because
there were no operating days.

Entries on the METRO lines and on Line 5 include transfers arriving from
other operators. Line 4 entries count turnstiles only. The Dataverse
feed does not label Line 5 transfers, but its counts at Santa Cruz and
Chácara Klabin include passengers arriving from Lines 1 and 2 from
September 28, 2018, when those interchanges opened.

Summing across lines therefore does not give a clean network total. A
journey between Line 5 and Line 1 or 2 counts twice in either direction.
A journey from Line 4 to a METRO line also counts twice, but the reverse
counts once. Do not sum `max`: individual lines may peak on different
days. See the Metro Demand Data article for details:
<https://viniciusoike.github.io/metrosp/articles/metro-demand-data.html>.

Metrics:

- `total`: Total passengers in the month.

- `mdu`: Average daily entries on business days (Média dos Dias Úteis).

- `msa`: Average daily entries on Saturdays (Média dos Sábados).

- `mdo`: Average daily entries on Sundays (Média dos Domingos).

- `max`: Daily maximum (Máxima Diária).

Months beyond the last published data point for each line are trimmed
during assembly; interior `NA`s (e.g. operational outages) are
preserved.

## Data vintage

This dataset is a fixed snapshot, current through July 2026. The
snapshot moves only when the column schema changes or a release
deliberately carries new data, not when new months are published
upstream.

METRO SP publishes on an irregular schedule and revises
already-published years, so the numbers here will drift from the source
over time. Freshly rebuilt data is published on every pipeline run at
<https://github.com/viniciusoike/metrosp/releases>.

The coverage described above matches the published data. The bundled
snapshot predates the rule that drops incomplete Lines 4/5 months, so it
still has partial Line 5 months: August 2018, May 2019, and April 2026
in `line_entries_monthly`, and August 2018 in
`line_transported_monthly`. It also lacks the Line 5 transported counts
after the handover, and the Line 15 totals from March to May 2020 are
`NA` in it instead of zero. Use
[`read_metro_demand`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
to read the published values.

## See also

[`line_transported_monthly`](https://viniciusoike.github.io/metrosp/reference/line_transported_monthly.md)
for transported counts,
[`station_transported_monthly`](https://viniciusoike.github.io/metrosp/reference/station_transported_monthly.md)
for station-level weekday averages.
