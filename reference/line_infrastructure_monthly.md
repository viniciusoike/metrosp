# Metro SP Line Infrastructure Snapshots

Published station counts and line lengths for METRO-operated Lines 1, 2,
3, and 15. The dataset contains 38 observed months from October 2017
through December 2020; March 2018 is absent because the resource
labelled as infrastructure contains demand data. Dates denote published
observations, not values carried forward into unobserved months.

## Usage

``` r
line_infrastructure_monthly
```

## Format

A data frame with the following columns:

- date:

  First day of the observation month (Date).

- year:

  Calendar year (integer).

- line_number:

  Metro line number: 1, 2, 3, or 15 (integer).

- line_name:

  English name of the metro line (character).

- line_name_pt:

  Portuguese name of the metro line (character).

- metric:

  Metric code: `"stations"` or `"extension_km"` (character).

- metric_name:

  Metric label in English (character).

- metric_name_pt:

  Metric label in Portuguese (character).

- value:

  Reported station count for `stations`, current line length in
  kilometres for `extension_km` (numeric).

## Source

Companhia do Metropolitano de São Paulo (METRO SP).
<https://transparencia.metrosp.com.br/dataset/infraestrutura-dados-de-linhas-e-esta%C3%A7%C3%B5es>
Reused and transformed under the portal's [rules of
use](https://transparencia.metrosp.com.br/regras-de-utiliza%C3%A7%C3%A3o).
“O Metrô-SP não garante a autenticidade, qualidade, integridade e
atualidade dos dados após terem sido disponibilizados para uso
secundário”.

## Details

`stations` is the source's *Estações¹*, the number of stations reported
for each line. It does not measure service: Line 15 keeps its 10
stations in March–May 2020, when the line was closed. A transfer station
may count once on each line it serves, while the source's *Rede* total
counts it once. The line counts therefore need not sum to the network
total. `extension_km` is the source's *Extensão atual das linhas (Km)*.
From June through November 2018, the source explicitly includes 5.5 km
of Line 15 in assisted operation; this is not a strictly
commercial-operation series. The station count leaves that stretch out
until December 2018, so do not divide one metric by the other in those
months.

The source's *Rede* totals are excluded. Early files include Line 5,
which is outside this dataset's four-line scope; Line 4 and CPTM appear
only in separate integration counts. From 2021 METRO publishes one file
per year. The 2021 file is dated December 2021 and the later ones state
only a year; none is included.

## Data vintage

This dataset is a fixed snapshot of the 38 observed months. Fresh builds
are published with the demand and service datasets and read with
[`read_metro_infrastructure()`](https://viniciusoike.github.io/metrosp/reference/read_metro_infrastructure.md).

## See also

[line_service_monthly](https://viniciusoike.github.io/metrosp/reference/line_service_monthly.md)
for train service by line and
[rail_lines](https://viniciusoike.github.io/metrosp/reference/rail_lines.md)
for spatial routes, which also include planned and CPTM lines.
